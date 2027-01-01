//! Offline breakdown of slow binds, preserving older captures without per-call timing.
use super::{Event, Frame, ms};
use std::io::{self, Write};

#[derive(Default)]
pub(super) struct Binds {
    pub(super) probes: Vec<Event>,
    pub(super) indirect: Vec<Event>,
    pub(super) uses: Vec<Event>,
    pub(super) preparation: Vec<Event>,
    slow: Vec<Event>,
    count: usize,
    peaks: std::collections::BTreeMap<(u64, u64), Option<Event>>,
    unknown: usize,
    unchanged: usize,
    calls: usize,
    // Keep only the longest total bind and the longest measured call per frame.
    longest: Option<Event>,
    slowest_call: Option<Event>,
}

const NAMES: [&str; 12] = [
    "Initial state and tracking",
    "Descriptor heaps",
    "Root signature",
    "Pipeline state",
    "Pipeline retention and depth bias",
    "Shader stage setup",
    "Descriptor tables and samplers",
    "Memory preparation",
    "Root constants",
    "Root views and acceleration structures",
    "Unordered access views",
    "First-bind guard and entry overhead",
];
impl Binds {
    // Thread and completion time form a pair even if lanes arrived out of order.
    // Discard ambiguous keys rather than guessing which pipeline ran.
    pub(super) fn peak(&mut self, e: Event) {
        self.peaks
            .entry((e.tid, e.at))
            .and_modify(|p| *p = None)
            .or_insert(Some(e));
    }
    fn section(&self, e: Event) -> Option<Event> {
        let p = self.peaks.get(&(e.tid, e.at)).copied().flatten()?;
        (p.b <= e.a && p.a < NAMES.len() as u64).then_some(p)
    }
}
pub(super) fn explain(f: &Frame, p: Event) -> String {
    let name = NAMES.get(p.a as usize).unwrap_or(&"Unknown section");
    format!(
        "{name} · {:.3} ms · pipeline {}",
        ms(p.b),
        f.object("pipeline", p.c)
    )
}
pub(super) fn label(f: &Frame, e: Event) -> String {
    f.binds.section(e).map_or_else(
        || "No value recorded for this metric".into(),
        |p| explain(f, p),
    )
}
impl Binds {
    pub(super) fn add(&mut self, e: Event) {
        self.slow.push(e);
        self.count += 1;
        if self.longest.is_none_or(|v| e.a > v.a) {
            self.longest = Some(e);
        }
        match e.c {
            1 => self.unchanged += 1,
            c if c >= 2 && c - 2 <= e.a => {
                self.calls += 1;
                if self.slowest_call.is_none_or(|v| c > v.c) {
                    self.slowest_call = Some(e)
                }
            }
            _ => self.unknown += 1,
        }
    }
}
fn dominant(e: Event) -> Option<(&'static str, u64)> {
    let peak = e.b & ((1 << 56) - 1);
    let name = NAMES.get((e.b >> 56) as usize)?;
    (peak <= e.a).then_some((*name, peak))
}

pub(super) fn probe_text(f: &Frame, e: Event) -> String {
    let pipeline = f.object("pipeline", e.c);
    if matches!(e.kind, "indirect" | "indirectsplit") {
        let path = if e.kind == "indirectsplit" {
            "Split sequence"
        } else {
            "ExecuteIndirect"
        };
        return format!(
            "{path} · {} ns · command limit {} · pipeline {pipeline}",
            e.a, e.b
        );
    }
    if e.kind == "dispatchprobe" {
        return format!(
            "Dispatch recording · {} ns · X groups {} · pipeline {pipeline}",
            e.a, e.b
        );
    }
    let peak = dominant(e)
        .map(|(name, ns)| format!("{name} {ns} ns"))
        .unwrap_or_else(|| "No value recorded for this metric".to_string());
    format!(
        "Compute bind · {} ns · longest section {peak} · pipeline {pipeline}",
        e.a
    )
}

fn median(values: &mut [u64]) -> Option<u64> {
    if values.is_empty() {
        return None;
    }
    values.sort_unstable();
    let n = values.len();
    let a = values[(n - 1) / 2];
    let b = values[n / 2];
    Some(a + (b - a) / 2)
}

struct SampleRow {
    tid: u64,
    binds: usize,
    issues: usize,
    bind_ns: Option<u64>,
    issue_ns: Option<u64>,
    peak: Option<(&'static str, usize)>,
    pipeline: Option<(u64, usize)>,
}

fn samples(f: &Frame) -> Vec<SampleRow> {
    use std::collections::BTreeMap;
    let mut threads = BTreeMap::<u64, Vec<Event>>::new();
    for &e in &f.binds.probes {
        threads.entry(e.tid).or_default().push(e);
    }
    let mut rows: Vec<_> = threads.into_iter().collect();
    rows.sort_by_key(|(_, v)| std::cmp::Reverse(v.len()));
    let mut result = Vec::with_capacity(rows.len());
    for (tid, events) in rows {
        let mut phases = BTreeMap::new();
        let mut psos = BTreeMap::new();
        let (mut binds, mut issues) = (vec![], vec![]);
        for e in events {
            if e.kind == "dispatchprobe" {
                issues.push(e.a);
                continue;
            }
            binds.push(e.a);
            *psos.entry(e.c).or_insert(0usize) += 1;
            if let Some((phase, _)) = dominant(e) {
                *phases.entry(phase).or_insert(0usize) += 1;
            }
        }
        result.push(SampleRow {
            tid,
            binds: binds.len(),
            issues: issues.len(),
            bind_ns: median(&mut binds),
            issue_ns: median(&mut issues),
            peak: phases.into_iter().max_by_key(|p| p.1),
            pipeline: psos.into_iter().max_by_key(|p| p.1),
        });
    }
    result
}

pub(super) fn samples_json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, "[")?;
    for (i, row) in samples(f).into_iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        let (phase, wins) = row.peak.map_or(("null".into(), 0), |(name, wins)| {
            (super::recorder_json::string(name), wins)
        });
        let (pso, count) = row
            .pipeline
            .map_or(("null".into(), 0), |(id, n)| (id.to_string(), n));
        write!(
            out,
            r#"{{"thread":{},"bind_samples":{},"median_bind_ns":{},"dispatch_samples":{},"median_issue_ns":{},"leading_section":{phase},"wins":{wins},"pipeline":{pso},"pipeline_samples":{count}}}"#,
            row.tid,
            row.binds,
            super::recorder_json::number(row.bind_ns),
            row.issues,
            super::recorder_json::number(row.issue_ns)
        )?;
    }
    write!(out, "]")
}

// Keep CPU workers and split sequences separate. Parallel worker times overlap.
fn indirect_rows(f: &Frame) -> impl Iterator<Item = (u64, bool, usize, u128, Event)> {
    let mut rows = std::collections::BTreeMap::new();
    for &e in &f.binds.indirect {
        let (count, total, peak) = rows
            .entry((e.tid, e.kind == "indirectsplit"))
            .or_insert((0, 0, e));
        *count += 1;
        *total += u128::from(e.a);
        if e.a > peak.a {
            *peak = e;
        }
    }
    rows.into_iter()
        .map(|((tid, split), (count, total, peak))| (tid, split, count, total, peak))
}

pub(super) fn indirect_json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, r#","indirect_recording":["#)?;
    for (i, (tid, split, count, total, peak)) in indirect_rows(f).enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        write!(
            out,
            r#"{{"thread":{tid},"split":{split},"count":{count},"total_ns":{total},"peak_ns":{},"peak_pipeline":{},"peak_command_limit":{}}}"#,
            peak.a, peak.c, peak.b
        )?;
    }
    write!(out, "]")
}

fn show_indirect(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    if f.binds.indirect.is_empty() {
        return Ok(());
    }
    writeln!(
        out,
        "<h3>Indirect command recording</h3><p>CPU wall time for calls ending in this frame. Split sequences include all parts and group-base updates. Worker times may overlap. The command limit is an upper bound.</p><table><tr><th>Worker</th><th>Calls or sequences</th><th>Total (ns)</th><th>Longest</th></tr>"
    )?;
    for (tid, _, count, total, peak) in indirect_rows(f) {
        writeln!(
            out,
            "<tr><td>{}</td><td>{count}</td><td>{total}</td><td>{}</td></tr>",
            f.object("thread", tid),
            probe_text(f, peak)
        )?;
    }
    writeln!(out, "</table>")
}

fn show_samples(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    let rows = samples(f);
    if rows.is_empty() {
        return Ok(());
    }
    writeln!(
        out,
        "<h3>Compute dispatch samples · frame {}</h3><p>One in 61 calls per thread, sampled separately. Times are CPU wall time in nanoseconds, including timer overhead. The leading section won the most sampled binds. Counts cover this frame and may span multiple lists. These are samples, not frame totals.</p><table><tr><th>Worker</th><th>Binds</th><th>Median bind (ns)</th><th>Leading section · wins</th><th>Most sampled bind pipeline · count</th><th>Dispatches</th><th>Median issue (ns)</th></tr>",
        f.id
    )?;
    for row in rows {
        let peak = row
            .peak
            .map_or_else(|| "—".into(), |(n, k)| format!("{n} · {k}"));
        let pso = row.pipeline.map_or_else(
            || "—".into(),
            |(p, k)| format!("{} · {k}", f.object("pipeline", p)),
        );
        writeln!(
            out,
            "<tr><td>{}</td><td>{}</td><td>{}</td><td>{peak}</td><td>{pso}</td><td>{}</td><td>{}</td></tr>",
            f.object("thread", row.tid),
            row.binds,
            row.bind_ns.map_or_else(|| "—".into(), |n| n.to_string()),
            row.issues,
            row.issue_ns.map_or_else(|| "—".into(), |n| n.to_string())
        )?;
    }
    writeln!(out, "</table>")
}

// The admission phase has a duration, but no separate start timestamp.
// Only correlate a unique first call ending inside the enclosing bind.
fn admissions(b: &Binds) -> impl Iterator<Item = (Event, Event, Event)> + '_ {
    let mut first = std::collections::BTreeMap::<u64, Option<Event>>::new();
    for &e in &b.uses {
        if e.b == 0 && e.c != 0 && e.a > 0 && e.a <= e.at {
            first.entry(e.c).and_modify(|v| *v = None).or_insert(Some(e));
        }
    }
    b.slow.iter().filter_map(move |&bind| {
        let peak = b.section(bind)?;
        if peak.a != 11 || peak.b == 0 || bind.c < 2 || bind.c - 2 > bind.a {
            return None;
        }
        let other = (*first.get(&peak.c)?)?;
        let start = bind.at.checked_sub(bind.a)?;
        (other.tid != bind.tid && other.at > start && other.at <= bind.at - (bind.c - 2))
            .then_some((bind, peak, other))
    })
}

pub(super) fn admissions_json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, r#","first_bind_matches":["#)?;
    for (i, (bind, peak, other)) in admissions(&f.binds).enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        write!(out, r#"{{"thread":{},"pipeline":{},"bind_end_us":{},"admission_us":{},"first_thread":{},"first_call_us":{},"first_end_us":{}}}"#,
            bind.tid, peak.c, bind.at, peak.b, other.tid, other.a, other.at)?;
    }
    write!(out, "]")
}

fn show_admissions(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    let mut rows = admissions(&f.binds).peekable();
    if rows.peek().is_none() {
        return Ok(());
    }
    writeln!(out, "<h3>Concurrent first binds</h3><p>Another worker finished a first pipeline call during this bind. Admission includes guard and entry overhead. Exact mutex hold time was not measured. Durations overlap.</p><table><tr><th>Bind end from frame start (ms)</th><th>Worker</th><th>Pipeline</th><th>Admission (µs)</th><th>First worker</th><th>First call (µs)</th><th>First call ended before bind end (µs)</th></tr>")?;
    for (bind, peak, other) in rows {
        writeln!(out, "<tr><td>{:.3}</td><td>{}</td><td>{}</td><td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>",
            ms(bind.at.saturating_sub(f.lo)), f.object("thread", bind.tid),
            f.object("pipeline", peak.c), peak.b, f.object("thread", other.tid),
            other.a, bind.at - other.at)?;
    }
    writeln!(out, "</table>")
}

pub(super) fn first_calls_json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, "[")?;
    for (index, call) in f.binds.uses.iter().filter(|e| e.b == 0).enumerate() {
        if index != 0 {
            write!(out, ",")?;
        }
        let mut key = "null".to_owned();
        let mut startup = "null".to_owned();
        for p in f.binds.preparation.iter().filter(|p| same_call(call, p)) {
            match p.kind {
                "psokey" => key = format!(r#""{:016x}{:016x}""#, p.a, p.b),
                "psoprime" => startup = p.a.to_string(),
                _ => {}
            }
        }
        write!(out, r#"{{"at_us":{},"thread":{},"pipeline":{},"call_us":{},"cache_key":{key},"startup_bind_ns":{startup}}}"#,
            call.at, call.tid, call.c, call.a)?;
    }
    write!(out, "]")
}

fn same_call(e: &Event, p: &Event) -> bool {
    e.b == 0 && (p.at, p.tid, p.c) == (e.at, e.tid, e.c)
}

pub(super) fn preparation_text(e: Event) -> String {
    match e.kind {
        "psokey" => format!("Cache key {:016x}{:016x}", e.a, e.b),
        "psoprime" if e.a == 0 => "No successful startup bind recorded".into(),
        "psoprime" => format!("Startup bind {:.3} ms", e.a as f64 / 1_000_000.0),
        _ => String::new(),
    }
}

pub(super) fn use_text(f: &Frame, e: Event) -> String {
    let earlier = e.b & ((1 << 48) - 1);
    let active = e.b >> 48;
    let status = match (earlier, active) {
        (0, 0) => "First call".into(),
        (n, 0) => format!("Reuse after {n} calls"),
        (n, k) if k <= n => format!("Overlap at entry · {k} of {n} prior calls still active"),
        _ => "Invalid call count".into(),
    };
    format!(
        "{status} · {:.3} ms · pipeline {}{}",
        ms(e.a),
        f.object("pipeline", e.c),
        // PSO addresses can be reused. Match only simultaneous markers from this worker.
        f.binds.preparation.iter()
            .filter(|p| same_call(&e, p))
            .map(|p| format!(" · {}", preparation_text(*p)))
            .collect::<String>()
    )
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    if !f.binds.uses.is_empty() {
        writeln!(out, "<h3>Slow SetPipelineState calls</h3><p>Calls ≥100 µs. History starts before the capture window and belongs to each host wrapper. Shared pipeline objects can have multiple wrappers. First use does not establish driver compilation.</p>")?;
        writeln!(out, "<table><tr><th>End in frame</th><th>Worker</th><th>Use history and call time</th></tr>")?;
        for &e in &f.binds.uses {
            writeln!(out, "<tr><td>{:.3} ms</td><td>{}</td><td>{}</td></tr>",
                ms(e.at.saturating_sub(f.lo)), f.object("thread", e.tid), use_text(f, e))?;
        }
        writeln!(out, "</table>")?;
    }
    show_admissions(out, f)?;
    show_indirect(out, f)?;
    show_samples(out, f)?;
    let b = &f.binds;
    let Some(long) = b.longest else { return Ok(()) };
    writeln!(
        out,
        "<h3>Pipeline binding</h3><p>{} binds ≥100 µs ended in this frame. {} changed the pipeline, {} kept it and {} lack valid call timing.</p>",
        b.count, b.calls, b.unchanged, b.unknown
    )?;
    if b.unknown == b.count {
        return writeln!(
            out,
            "<p>SetPipelineState timing unavailable. Select pipelinebind on a supporting build. A slow bind alone cannot identify a driver stall.</p>"
        );
    }
    writeln!(
        out,
        "<table><tr><th>Observation</th><th>Worker</th><th>Bind</th><th>SetPipelineState</th><th>Outside call</th><th>Longest section</th><th>Wait overlap*</th></tr>"
    )?;
    for (label, e) in [
        ("Longest bind", Some(long)),
        ("Longest call", b.slowest_call),
    ] {
        let Some(e) = e else { continue };
        if label == "Longest call" && (long.tid, long.at, long.c) == (e.tid, e.at, e.c) {
            continue;
        }
        let overlap = f.audit.bind_overlap(e);
        let (call, rest) = match e.c {
            1 => ("Unchanged".into(), format!("{:.3} ms", ms(e.a))),
            c if c >= 2 && c - 2 <= e.a => (
                format!("{:.3} ms", ms(c - 2)),
                format!("{:.3} ms", ms(e.a - (c - 2))),
            ),
            _ => ("Unknown".into(), "—".into()),
        };
        let kind = if e.b == 1 { "compute" } else { "graphics" };
        let overlap = overlap.map_or_else(|| "Unverified".into(), |us| format!("{:.3} ms", ms(us)));
        writeln!(
            out,
            "<tr><td>{label} · {kind}</td><td>{}</td><td>{:.3} ms</td><td>{call}</td><td>{rest}</td><td>{}</td><td>{overlap}</td></tr>",
            f.object("thread", e.tid),
            ms(e.a),
            self::label(f, e)
        )?;
    }
    writeln!(
        out,
        "</table><p>* Largest overlap of the whole bind with a displayed wait for that worker’s candidate release. The call is part of the bind. The longest section is a single contiguous part of the bind. It can include the pipeline call. Wall time includes descheduling and does not measure GPU execution.</p>"
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn phase_for_a_bind_survives_csv_parsing_and_rendering() {
        let data = format!(
            "{}\n100,4,1,0,returned,0,0,0\n30000,5,3,0,bindpeak,8,24000,1234\n30000,5,3,0,bind,25287,1,3\n60000,5,1,0,returned,0,0,0\n0,0,0,0,complete,4,0,16384\n",
            super::super::HEADER
        );
        let (rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        let f = &rows[0];
        let mut page = vec![];
        show(&mut page, f).unwrap();
        let html = String::from_utf8(page).unwrap();
        assert!(html.contains("Root constants · 24.000 ms"));
        assert!(html.contains("frame-5.html#pipeline-1234"));
        assert!(html.contains("25.286 ms"));
    }
    #[test]
    fn first_call_requires_a_unique_cross_thread_match_inside_the_bind() {
        let data = format!(
            "{}\n100,4,1,0,returned,0,0,0\n3000,5,3,0,bind,500,1,12\n3000,5,3,0,bindpeak,11,403,1234\n2980,5,8,0,psouse,410,0,1234\n60000,5,1,0,returned,0,0,0\n0,0,0,0,complete,5,0,147456\n",
            super::super::HEADER
        );
        let (mut rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        let f = &mut rows[0];
        let mut html = Vec::new();
        show_admissions(&mut html, f).unwrap();
        assert!(String::from_utf8(html).unwrap().contains("frame-5.html#thread-8"));
        let mut json = Vec::new();
        admissions_json(&mut json, f).unwrap();
        assert!(String::from_utf8(json).unwrap().contains(r#""admission_us":403,"first_thread":8"#));
        let b = &mut f.binds;
        let valid = b.uses[0];
        for bad in [
            Event { tid: 3, ..valid }, Event { c: 1235, ..valid },
            Event { at: 2500, ..valid }, Event { at: 2999, ..valid },
            Event { b: 1, ..valid }, Event { b: 1 << 48, ..valid },
        ] {
            b.uses[0] = bad;
            assert_eq!(admissions(b).count(), 0);
        }
        b.uses = vec![valid, valid];
        assert_eq!(admissions(b).count(), 0);
    }

    #[test]
    fn admission_is_distinct_from_driver_time() {
        let mut binds = Binds::default();
        let mut e = Event { at: 10000, tid: 7, a: 9000, ..Default::default() };
        binds.peak(Event { a: 11, b: 8000, ..e });
        assert_eq!(NAMES[binds.section(e).unwrap().a as usize], "First-bind guard and entry overhead");
        e.at += 1;
        binds.peak(Event { a: 3, b: 8000, ..e });
        assert_eq!(NAMES[binds.section(e).unwrap().a as usize], "Pipeline state");
    }
    #[test]
    fn phase_requires_exact_match_and_valid_duration() {
        let mut f = Frame::default();
        let e = Event {
            tid: 3,
            at: 600,
            a: 410,
            kind: "bind",
            ..Default::default()
        };
        let p = Event {
            a: 6,
            b: 322,
            c: 43,
            kind: "bindpeak",
            ..e
        };
        f.binds.peak(p);
        assert!(label(&f, e).contains("Descriptor tables and samplers · 0.322 ms"));
        for bad in [
            Event { tid: 4, ..e },
            Event { at: 601, ..e },
            Event { a: 50, ..e },
        ] {
            assert!(f.binds.section(bad).is_none());
        }
        f.binds.peak(p);
        assert!(f.binds.section(e).is_none());
    }
    #[test]
    fn old_and_invalid_binds_remain_unknown() {
        let mut f = Frame::default();
        for c in [0, 503, u64::MAX] {
            f.binds.add(Event {
                a: 500,
                c,
                ..Default::default()
            })
        }
        let mut bytes = vec![];
        show(&mut bytes, &f).unwrap();
        assert!(
            String::from_utf8(bytes)
                .unwrap()
                .contains("timing unavailable")
        );
    }
    #[test]
    fn distinguishes_unchanged_from_submicrosecond_call() {
        let mut f = Frame::default();
        for c in [1, 2, 302] {
            f.binds.add(Event {
                a: 500,
                c,
                ..Default::default()
            })
        }
        let mut bytes = vec![];
        show(&mut bytes, &f).unwrap();
        let html = String::from_utf8(bytes).unwrap();
        assert!(html.contains("2 changed"));
        assert!(html.contains("Unchanged"));
        assert!(html.contains("0.300 ms"));
        assert!(html.contains("0.200 ms"));
    }
    #[test]
    fn use_history_is_independent_of_bind_sampling() {
        let data = format!(
            "{}\n1,1,7,0,returned,0,0,0\n4000,2,8,0,psouse,1234,0,321\n5000,2,7,0,psouse,802,281474976710657,321\n7000,2,7,0,psouse,700,2,321\n50000,2,7,0,returned,0,0,0\n0,0,0,0,complete,5,0,131072\n",
            super::super::HEADER
        );
        let (rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        assert_eq!(rows[0].binds.count, 0);
        let mut page = vec![];
        show(&mut page, &rows[0]).unwrap();
        let html = String::from_utf8(page).unwrap();
        assert!(html.contains("First call · 1.234 ms"));
        assert!(html.contains("Overlap at entry · 1 of 1"));
        assert!(html.contains("Reuse after 2 calls"));
        assert!(html.contains(&rows[0].object("pipeline", 321)));
    }
    #[test]
    fn issue_only_preserves_missing_bind_and_measured_zero() {
        let data = format!(
            "{}\n100,4,1,0,returned,0,0,0\n4000,5,3,0,dispatchprobe,0,7,1234\n60000,5,1,0,returned,0,0,0\n0,0,0,0,complete,3,0,32768\n",
            super::super::HEADER
        );
        let (rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        let mut json = Vec::new();
        samples_json(&mut json, &rows[0]).unwrap();
        assert_eq!(
            String::from_utf8(json).unwrap(),
            r#"[{"thread":3,"bind_samples":0,"median_bind_ns":null,"dispatch_samples":1,"median_issue_ns":0,"leading_section":null,"wins":0,"pipeline":null,"pipeline_samples":0}]"#
        );
    }

    #[test]
    fn indirect_keeps_workers_and_split_sequences_separate() {
        let data = format!(
            "{}\n100,4,1,0,returned,0,0,0\n3000,5,3,0,indirect,900,4,1234\n4000,5,3,0,indirect,200,7,1235\n4500,5,3,0,indirectsplit,3000,1,1236\n5000,5,2,0,indirect,0,1,1237\n60000,5,1,0,returned,0,0,0\n0,0,0,0,complete,6,0,16777216\n",
            super::super::HEADER
        );
        let (rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        let f = &rows[0];
        assert!(samples(f).is_empty());
        assert_eq!(indirect_rows(f).count(), 3);
        let mut page = Vec::new();
        show(&mut page, f).unwrap();
        let html = String::from_utf8(page).unwrap();
        assert!(html.contains("frame-5.html#pipeline-1234"));
        assert!(html.contains("Split sequence · 3000 ns"));
        assert!(html.contains("<td>1100</td>"));
        let mut json = Vec::new();
        indirect_json(&mut json, f).unwrap();
        let text = String::from_utf8(json).unwrap();
        assert!(text.contains(r#""thread":3,"split":false,"count":2,"total_ns":1100,"peak_ns":900,"peak_pipeline":1234,"peak_command_limit":4"#));
        assert!(text.contains(r#""thread":2,"split":false,"count":1,"total_ns":0"#));
    }

    #[test]
    fn first_call_preparation_requires_worker_time_and_identity() {
        let data = format!(
            "{}\n1,1,7,0,returned,0,0,0\n4000,2,8,0,psouse,1234,0,321\n4000,2,8,0,psoprime,234000,1,321\n4000,2,8,0,psokey,0,255,321\n4000,2,9,0,psoprime,0,1,321\n4100,2,8,0,psoprime,0,1,321\n4000,2,8,0,psoprime,0,1,322\n50000,2,7,0,returned,0,0,0\n0,0,0,0,complete,8,0,131072\n",
            super::super::HEADER
        );
        let (rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        let f = &rows[0];
        let text = use_text(f, f.binds.uses[0]);
        assert!(text.contains("Startup bind 0.234 ms"));
        assert!(text.contains("Cache key 000000000000000000000000000000ff"));
        assert!(!text.contains("No successful"));
        let mut json = Vec::new();
        first_calls_json(&mut json, f).unwrap();
        assert_eq!(
            String::from_utf8(json).unwrap(),
            r#"[{"at_us":4000,"thread":8,"pipeline":321,"call_us":1234,"cache_key":"000000000000000000000000000000ff","startup_bind_ns":234000}]"#
        );
    }

    #[test]
    fn compute_samples_are_not_slow_binds_and_link_to_evidence() {
        let packed = (6u64 << 56) | 720;
        let data = format!(
            "{}\n100,4,1,0,returned,0,0,0\n3000,5,3,0,bindprobe,900,{packed},1234\n4000,5,3,0,dispatchprobe,200,7,1234\n60000,5,1,0,returned,0,0,0\n0,0,0,0,complete,4,0,32768\n",
            super::super::HEADER
        );
        let (rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        let f = &rows[0];
        assert_eq!(f.binds.count, 0);
        let mut page = vec![];
        show(&mut page, f).unwrap();
        let html = String::from_utf8(page).unwrap();
        assert!(html.contains("Descriptor tables and samplers · 1"));
        assert!(html.contains("frame-5.html#pipeline-1234"));
        assert!(html.contains(">200</td>"));
        let mut json = Vec::new();
        samples_json(&mut json, f).unwrap();
        assert_eq!(
            String::from_utf8(json).unwrap(),
            r#"[{"thread":3,"bind_samples":1,"median_bind_ns":900,"dispatch_samples":1,"median_issue_ns":200,"leading_section":"Descriptor tables and samplers","wins":1,"pipeline":1234,"pipeline_samples":1}]"#
        );
        assert!(
            dominant(Event {
                a: 700,
                b: packed,
                ..Default::default()
            })
            .is_none()
        );
        assert_eq!(median(&mut [9, 3]), Some(6));
    }
}
