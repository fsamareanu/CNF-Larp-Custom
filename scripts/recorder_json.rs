//! Offline export. The schema never embeds a log line, path, HTML or raw event payload.
//! Only fixed vocabulary or validated, short lowercase event names enter JSON keys.
use super::{Coverage, Event, Frame, GROUPS, METRICS, ranked};
use std::{
    fs::File,
    io::{self, BufWriter, Write},
    path::Path,
};

const PROMPT: &str = include_str!("recorder_prompt.md");

pub(super) fn number(n: Option<u64>) -> String {
    n.map_or_else(|| "null".into(), |v| v.to_string())
}
fn measured(c: &Coverage, key: &str, n: u64) -> String {
    number(c.counts.contains_key(key).then_some(n))
}
// Escape analysis text even though it currently comes from the tool itself.
pub(super) fn string(s: &str) -> String {
    let mut out = String::from("\"");
    for ch in s.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\x00'..='\x1f' => out.push_str(&format!("\\u{:04x}", ch as u32)),
            _ => out.push(ch),
        }
    }
    out.push('"');
    out
}
fn evidence(out: &mut impl Write, info: &super::PhaseEvidence) -> io::Result<()> {
    write!(out, r#"{{"wait_handles":{:?},"thread_cycles":{},"quiet_snapshots":{},"title_us":{{"#,
        info.wait_handles, number(info.cycles), info.quiet)?;
    for (i, (name, us)) in info.exclusive.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        write!(out, "{}:{us}", string(name))?;
    }
    write!(out, "}}}}")
}
fn frame(out: &mut impl Write, f: &Frame, c: &Coverage, peer: Option<&Frame>) -> io::Result<()> {
    let (name, us) = ranked(f)[0];
    let memory = number(f.memory.map(|e| e.at));
    write!(
        out,
        r#"{{"id":{},"start_us":{},"end_us":{},"interval_us":{},"memory_sample_us":{memory},"thread":{},"before_present_us":{},"largest_span":{{"kind":{},"us":{us}}},"title_us":{{"#,
        f.id,
        f.lo,
        f.hi,
        f.us(),
        f.tid,
        number(f.before),
        string(name)
    )?;
    for (i, (key, n)) in f.title.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?
        }
        write!(out, "{}:{n}", string(key))?;
    }
    write!(out, r#"}},"peer_id":{},"elapsed_phases_us":{{"#, number(peer.map(|p| p.id)))?;
    for (i, &(key, us)) in f.timeline.phases.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        let other = peer.and_then(|p| p.timeline.duration(key));
        let delta = other.map_or_else(|| "null".into(), |v| (i128::from(us) - i128::from(v)).to_string());
        write!(out, r#"{}:{{"frame":{us},"peer":{},"delta":{delta},"evidence":"#, string(key), number(other))?;
        evidence(out, &f.timeline.evidence[key])?;
        write!(out, "}}")?;
    }
    write!(out, r#"}},"present_thread_execute_count":{},"longest_execute_spacing_us":{}"#,
        number((!f.timeline.phases.is_empty() && c.counts.contains_key("execute"))
            .then_some(f.timeline.executes as u64)), number(f.timeline.longest_gap.map(|x| x.1)))?;
    write!(out, r#","timing_probe_mask":{},"longest_execute_spacing_evidence":"#, number(f.timeline.probes))?;
    if let Some(info) = &f.timeline.spacing {
        evidence(out, info)?;
    } else {
        write!(out, "null")?;
    }
    super::recorder_packed::json(out, f)?;
    super::recorder_sync::json(out, f)?;
    write!(out, r#","longest_title_call":"#)?;
    if let Some(call) = f.longest_call {
        write!(out, r#"{{"code":{},"name":{},"overlap_us":{},"end_us":{}}}"#,
            call.b, string(&super::call_name(call.b)), call.a, call.at)?;
    } else {
        write!(out, "null")?;
    }
    f.audit.json(out)?;
    write!(out, r#","quiet_samples":["#)?;
    for (i, e) in f.quiet.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        let export = f.symbols.get(&e.b).map_or_else(|| "null".into(), |s| string(s));
        let state = super::quiet_state(f, *e);
        let status = number(state.map(|s| s.b));
        let reason = number(state.filter(|s| s.b == 5).map(|s| s.c));
        let caller = number((e.c != 0).then_some(e.c));
        write!(out, r#"{{"observed_thread":{},"offset_us":{},"module_index":{},"rva":{},"export":{export},"thread_state":{status},"wait_reason":{reason},"caller_rva":{caller}}}"#,
            e.a, e.at.saturating_sub(f.lo), e.b >> 32, e.b as u32)?;
    }
    write!(
        out,
        r#"],"wait_us":{},"drain_us":{},"dxgi_us":{},"lists":{},"draws":{},"dispatches":{},"wake_candidates":{},"wake_thread":{},"worker_overlaps":["#,
        measured(c, "wait", f.part("wait")),
        measured(c, "drain", f.part("drain")),
        measured(c, "dxgi", f.part("DXGI")),
        measured(c, "execute", f.lists),
        measured(c, "commands", f.draws),
        measured(c, "commands", f.dispatches),
        number(f.wait.map(|_| f.candidates as u64)),
        number(f.wake.map(|e| e.tid))
    )?;
    for (i, (us, tid, kind, calls)) in f.overlap.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?
        }
        write!(
            out,
            r#"{{"thread":{tid},"kind":{},"overlap_us":{us},"calls":{calls}}}"#,
            string(kind)
        )?;
    }
    write!(out, r#"],"compute_samples":"#)?;
    super::recorder_binds::samples_json(out, f)?;
    write!(out, r#","slow_first_pipeline_calls":"#)?;
    super::recorder_binds::first_calls_json(out, f)?;
    super::recorder_mips::json(out, f)?;
    super::recorder_jobs::json(out, f)?;
    super::recorder_textures::json(out, f)?;
    super::recorder_binds::indirect_json(out, f)?;
    super::recorder_binds::admissions_json(out, f)?;
    super::recorder_pending::json(out, f)?;
    super::recorder_submission::json(out, f)?;
    write!(out, r#","stage_ns":{{"#)?;
    for (i, (key, n)) in f.stages.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?
        }
        write!(out, "{}:{n}", string(key))?;
    }
    write!(
        out,
        r#"}},"mip_ready":{},"mip_allocations":["#,
        measured(c, "ready", f.ready as u64)
    )?;
    for (i, (size, (count, us))) in f.sizes.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?
        }
        write!(out, r#"{{"bytes":{size},"count":{count},"total_us":{us}}}"#)?;
    }
    write!(out, "]}}")
}
pub(super) fn write(
    dir: &Path,
    rows: &[Frame],
    foot: Event,
    c: &Coverage,
    focus: Option<u64>,
    times: &[u64],
) -> io::Result<()> {
    let mut out = BufWriter::new(File::create_new(dir.join("report.json"))?);
    let lo = rows[0].lo;
    let hi = rows.last().unwrap().hi;
    let worst = rows.iter().max_by_key(|f| f.us()).unwrap();
    let n = rows.len();
    let pct = |p: usize| times[(n * p).div_ceil(1000) - 1];
    let above = |us| n - times.partition_point(|&v| v <= us);
    let groups = GROUPS
        .split_whitespace()
        .enumerate()
        .filter_map(|(i, g)| (foot.c & (1 << i) != 0).then(|| string(g)))
        .collect::<Vec<_>>()
        .join(",");
    writeln!(
        out,
        r#"{{"schema":"larp.recorder.v1","window":{{"start_us":{lo},"end_us":{hi},"focus_frame":{}}},"capture":{{"events":{},"dropped":{},"groups":[{}],"counts":{{"#,
        number(focus),
        foot.a,
        foot.b,
        groups
    )?;
    for (i, k) in METRICS.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?
        }
        write!(out, "{}:{}", string(k), number(c.counts.get(k).copied()))?;
    }
    write!(out, r#"}},"unclassified":{{"#)?;
    for (i, (k, v)) in c.extensions.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?
        }
        write!(out, "{}:{v}", string(k))?;
    }
    writeln!(
        out,
        r#"}},"unclassified_overflow":{}}},"summary":{{"intervals":{n},"avg_fps":{:.6},"median_us":{},"p95_us":{},"p99_us":{},"p999_us":{},"worst_us":{},"worst_frame":{},"over_35_ms":{},"over_40_ms":{},"over_50_ms":{},"over_100_ms":{},"excess_over_35_us":{}}},"#,
        c.overflow,
        n as f64 * 1e6 / (hi - lo) as f64,
        pct(500),
        pct(950),
        pct(990),
        pct(999),
        worst.us(),
        worst.id,
        above(35000),
        above(40000),
        above(50000),
        above(100000),
        times.iter().map(|t| t.saturating_sub(35000)).sum::<u64>()
    )?;
    c.timeline.json(&mut out, rows)?;
    super::recorder_memory::json(&mut out, rows)?;
    writeln!(out, r#""frames":["#)?;
    for (i, f) in rows.iter().enumerate() {
        if i > 0 {
            writeln!(out, ",")?
        }
        frame(&mut out, f, c, super::peer(f, rows))?;
    }
    writeln!(out, "]}}")?;
    out.flush()?;
    let mut prompt = File::create_new(dir.join("analysis-prompt.md"))?;
    prompt.write_all(PROMPT.as_bytes())?;
    writeln!(prompt, "\nCompare elapsed_phases_us against peer_id using signed delta values. Marker intervals overlap title_us and locate elapsed time only. largest_span is a legacy exclusive category total. Its unknown value can combine several uncovered gaps. Execute spacing includes intervening work and does not measure API latency. Inside each interval evidence.title_us partitions that interval. Cycles are work indicators only. Quiet snapshots indicate sampled lack of cycle progression. timing_probe_mask bits 1/2/4/8 indicate wait, releases and sites, Sleep, FIFO. Null means undeclared. No events with an enabled probe means nothing qualifying was observed. Single-object wait and Sleep have a 100 µs minimum. quiet_samples describe individual observations. A system export is an exact RVA match for a local image with matching module name, timestamp and image size. Neither duration nor the wait dependency follows from a sample.")
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn strings_and_missing_values() {
        assert_eq!(string("a\"\\\n"), "\"a\\\"\\\\\\u000a\"");
        let mut c = Coverage::default();
        assert_eq!(measured(&c, "wait", 0), "null");
        c.note("wait", "wait");
        assert_eq!(measured(&c, "wait", 0), "0");
    }
}
