//! Offline diagnostics. Compile with rustc --edition 2024 -O scripts/recorder_inspect.rs.
//! Input may be a capture CSV, its directory or the matching merged play.log.
mod recorder_transitions;
mod recorder_binds;
mod recorder_json;
mod recorder_memory;
mod recorder_mips;
mod recorder_jobs;
mod recorder_textures;
mod recorder_exports;
mod recorder_output;
mod recorder_evidence;
mod recorder_objects;
mod recorder_queue;
mod recorder_recycle;
mod recorder_packed;
mod recorder_sync;
mod recorder_pending;
mod recorder_submission;
mod recorder_rt;
mod recorder_wakes;
use std::{
    collections::BTreeMap,
    env,
    fs::{self, File},
    io::{self, BufRead, BufReader, BufWriter, Write},
    path::{Path, PathBuf},

};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const HEADER: &str = "us,frame,tid,cycles,kind,a,b,c";
const SLOW: u64 = 35_000;
const PHASES: &str = "Lock Plan Blocked Sweep Begin AskOnce Steps Preludes Flush Snapshots PiecesSend TextureSend SmallSend CardBefore Execute After Sync Queue Join Most Land Release Present Signal Wait FrameWait TexMips TexDrain TexDue TexLinger SmallTake SmallTiles SmallCopies SmallPaint SmallScatter SmallRest TakeOwned TakeHeap MipsTrim MipsRemake";
const GROUPS: &str = "cpu scheduler locks submission gpu recording memory descriptors shaders storage presentation wakes pipelinebind listlinks bindphases dispatchsample quiet psouse rtbuild recycle rtprep packedreads mutexes runnable indirect";
fn ms(us: u64) -> f64 {
    us as f64 / 1000.0
}

#[derive(Clone, Copy, Default)]
struct Event {
    cycles: u64,
    at: u64,
    frame: u64,
    tid: u64,
    kind: &'static str,
    a: u64,
    b: u64,
    c: u64,
}

// Never insert strings supplied by the capture into the HTML.
// One wire vocabulary for all hosts. Interpret fields only for known events.
// Keep actor names and paths out of the decoder.
const METRICS: &[&str] = &[
    "ask",
    "batch",
    "bind",
    "bindpeak",
    "bindprobe",
    "blob",
    "call",
    "cap",
    "closed",
    "commands",
    "compile",
    "dispatchprobe",
    "drain",
    "dxgi",
    "eventset",
    "execpart",
    "execute",
    "finished",
    "gpu",
    "heap",
    "heaplock",
    "host",
    "idxblockkernel",
    "idxblocks",
    "idxhead",
    "idxkernel",
    "indirect",
    "indirectsplit",
    "jobahead",
    "jobentry",
    "jobflags",
    "jobgate",
    "joborder",
    "jobpick",
    "jobpops",
    "jobqueue",
    "jobreserve",
    "jobrun",
    "landing",
    "lockfast",
    "lockwait",
    "lockwake",
    "mip",
    "mipbusy",
    "mipfresh",
    "mipissue",
    "mipjob",
    "miplock",
    "mipreg",
    "mipreuse",
    "mipsowner",
    "mirrorpeak",
    "mutex",
    "phase",
    "pick",
    "present",
    "pressure",
    "pso",
    "psodeclare",
    "psofirst",
    "psokey",
    "psomake",
    "psoprime",
    "psouse",
    "psowait",
    "publish",
    "queued",
    "quiet",
    "quietstack",
    "quietstate",
    "reach",
    "read",
    "ready",
    "recycle",
    "reflex",
    "relay",
    "request",
    "reset",
    "resolve",
    "retire",
    "returned",
    "rtbatch",
    "rtcalls",
    "rtfinish",
    "rtinputs",
    "rtpeak",
    "rtprep",
    "rtrefresh",
    "rtsize",
    "runerror",
    "runready",
    "sample",
    "semaphore",
    "set",
    "signal",
    "site",
    "sleep",
    "stack",
    "storage",
    "submitlock",
    "texalias",
    "texcommit",
    "texpiece",
    "thread",
    "ticketlist",
    "unpack",
    "view",
    "wait",
];
fn known(k: &str) -> &'static str {
    if k == "complete" {
        return "complete";
    }
    METRICS.binary_search(&k).map_or("other", |i| METRICS[i])
}

#[derive(Default)]
struct Coverage {
    timeline: recorder_transitions::Timeline,
    counts: BTreeMap<&'static str, u64>,
    extensions: BTreeMap<String, u64>,
    overflow: u64,
}
impl Coverage {
    fn note(&mut self, kind: &'static str, raw: &str) {
        if kind != "other" {
            *self.counts.entry(kind).or_default() += 1;
        } else if let Some(n) = self.extensions.get_mut(raw) {
            *n += 1;
        } else if self.extensions.len() < 128
            && raw.len() <= 64
            && raw.bytes().all(|b| b.is_ascii_lowercase())
        {
            self.extensions.insert(raw.to_owned(), 1);
        } else {
            self.overflow += 1;
        }
    }
    fn measured(&self, kind: &str, value: impl std::fmt::Display, missing: &str) -> String {
        if self.counts.contains_key(kind) { value.to_string() } else { missing.to_owned() }
    }
    fn write(&self, out: &mut impl Write) -> io::Result<()> {
        writeln!(
            out,
            "<details><summary>Capture coverage · {} of {} event types observed</summary><p>Counts cover the whole file, before time filters. Counts are not durations.</p><table><tr><th>Metric</th><th>Events</th></tr>",
            self.counts.len(),
            METRICS.len()
        )?;
        let mut absent = Vec::new();
        for &k in METRICS {
            if let Some(count) = self.counts.get(k) {
                writeln!(out, "<tr><td>{k}</td><td>{count}</td></tr>")?;
            } else {
                absent.push(k);
            }
        }
        for (name, n) in &self.extensions {
            writeln!(out, "<tr><td>{name} (unclassified)</td><td>{n}</td></tr>")?;
        }
        if self.overflow != 0 {
            writeln!(
                out,
                "<tr><td>Other unclassified events</td><td>{}</td></tr>",
                self.overflow
            )?;
        }
        writeln!(out, "</table>")?;
        if !absent.is_empty() {
            writeln!(
                out,
                "<details><summary>Not observed · {} event types</summary><p>These channels have no events. The file cannot distinguish missing host hooks, disabled probes and work that never occurred.</p><p>{}</p></details>",
                absent.len(),
                absent.join(", ")
            )?;
        }
        writeln!(out, "</details>")
    }
}
fn mirror_text(e: Event) -> String {
    let section = match e.b >> 32 {
        0 => "Enter, lock stripe and read record",
        1 => "Held or unchanged slot check",
        2 => "Inspect previous slot before clearing",
        3 => "Write null descriptor and retire old reference",
        4 => "Remove buffer tracking",
        5 => "Forget texture registry entry and return",
        6 => "Clear stale buffer tracking and return",
        7 => "Texture registry and hold checks",
        8 => "Update buffer tracking",
        9 => "Prepare deferred view",
        10 => "Create or resolve view",
        11 => "Publish descriptor metadata",
        12 => "Retain or retire resource and return",
        _ => "Unrecognized mirror section",
    };
    format!(
        "Descriptor pass {} · slot {} · {section} · {:.3} ms",
        e.a, e.b as u32, e.c as f64 / 1_000_000.0
    )
}

#[test]
fn mirror_peak_preserves_slot_and_section() {
    let e = parse("3000,21,32,0,mirrorpeak,37615,12884901895,29934000").unwrap();
    assert_eq!(e.kind, "mirrorpeak");
    assert_eq!(
        mirror_text(e),
        "Descriptor pass 37615 · slot 7 · Write null descriptor and retire old reference · 29.934 ms"
    );
    assert!(mirror_text(Event { b: u64::MAX, ..e }).contains("Unrecognized"));
}

fn quiet_state(f: &Frame, e: Event) -> Option<Event> {
    let mut hits = f.quiet_states.iter().filter(|s| (s.at, s.tid, s.a) == (e.at, e.tid, e.a));
    let one = *hits.next()?;
    hits.next().is_none().then_some(one)
}

fn state_text(s: Event) -> String {
    match s.b {
        1 => "ready".into(),
        2 => "running".into(),
        3 => "standby".into(),
        5 => format!("waiting (Windows wait reason {})", s.c),
        7 => "deferred ready".into(),
        other => format!("Windows thread state {other}"),
    }
}

fn quiet_text(f: &Frame, e: Event) -> String {
    let location = if e.b >> 32 == u16::MAX as u64 {
        "unknown module".to_owned()
    } else {
        format!("module {} + 0x{:x}", e.b >> 32, e.b as u32)
    };
    let caller = if e.c == 0 { "no recorded caller".to_owned() } else { format!("LARP offset 0x{:x}", e.c) };
    let name = f.symbols.get(&e.b).map_or(String::new(), |s| format!(" · {s}"));
    let state = quiet_state(f, e).map_or_else(|| "state unavailable".into(), state_text);
    format!("Quiet snapshot · {state} · {location}{name} · {caller}")
}

fn parse(s: &str) -> Result<Event> {
    let mut it = s.split(',');
    let mut field = || it.next().ok_or("missing CSV field");
    let at = field()?.parse()?;
    let frame = field()?.parse()?;
    let tid = field()?.parse()?;
    let cycles = field()?.parse::<u64>()?;
    let k = field()?;
    if k.is_empty() || !k.bytes().all(|x| x.is_ascii_lowercase()) {
        return Err("invalid event name".into());
    }
    let e = Event {
        cycles,
        at,
        frame,
        tid,
        kind: known(k),
        a: field()?.parse()?,
        b: field()?.parse()?,
        c: field()?.parse()?,
    };
    if it.next().is_some() {
        return Err("extra CSV field".into());
    }
    Ok(e)
}

#[derive(Default)]
struct PhaseEvidence {
    exclusive: BTreeMap<&'static str, u64>,
    cycles: Option<u64>,
    quiet: usize,
    wait_handles: Vec<u64>,
}

impl PhaseEvidence {
    fn between(start: Event, end: Event, events: &[Event], spans: &[Span]) -> Self {
        let cycles = (start.cycles != 0).then(|| end.cycles.checked_sub(start.cycles)).flatten();
        let quiet = events.iter().filter(|e| {
            e.kind == "quiet" && e.a == end.tid && start.at < e.at && e.at <= end.at
        }).count();
        let exclusive = partition(start.at, end.at, spans);
        let mut wait_handles = Vec::new();
        if exclusive.contains_key("wait") {
            // Include waits that end after the marker, but never another thread's waits.
            for e in events {
                if e.kind == "wait" && e.tid == end.tid && e.a > 0
                    && start.at < e.at && e.at.saturating_sub(e.a) < end.at
                {
                    wait_handles.push(e.b);
                }
            }
            wait_handles.sort_unstable();
            wait_handles.dedup();
        }
        Self { exclusive, cycles, quiet, wait_handles }
    }

    fn explanation(&self, frame: Option<&Frame>) -> String {
        let mut parts = Vec::new();
        for (&k, &us) in &self.exclusive {
            if k != "unknown" && us > 0 {
                if k == "wait" {
                    if let Some(f) = frame {
                        match self.wait_handles.as_slice() {
                            [] => {}
                            &[handle] => {
                                let label = format!("Single-object wait {:.3} ms · handle {handle}", ms(us));
                                parts.push(f.object_label("handle", handle, &label));
                                continue;
                            }
                            handles => {
                                let links = handles.iter().map(|&id| f.object("handle", id)).collect::<Vec<_>>();
                                parts.push(format!("Single-object waits {:.3} ms · handles {}", ms(us), links.join(", ")));
                                continue;
                            }
                        }
                    }
                }
                parts.push(format!("{} {:.3} ms", match k {
                    "call" => "Queue or frame calls",
                    "DXGI" => "DXGI marker through return",
                    "drain" => "FIFO drain",
                    "wait" => "Single-object wait",
                    "sleep" => "Imported Sleep",
                    "relay" => "Fence relay",
                    "submitlock" => "Submission lock",
                    "compile" => "Pipeline creation",
                    "blob" => "Cached pipeline creation",
                    "mip" => "Mip allocation",
                    "reflex" => "Reflex",
                    "pacing" => "Pacing",
                    "cap" => "Frame cap",
                    "bind" => "Binding",
                    _ => "Other timed activity",
                }, ms(us)));
            }
        }
        if let Some(&gap) = self.exclusive.get("unknown") {
            parts.push(format!("{:.3} ms outside timed calls", ms(gap)));
        }
        if let Some(cycles) = self.cycles {
            parts.push(format!("{cycles} thread cycles"));
        }
        if self.quiet > 0 {
            parts.push(format!("{} quiet snapshot(s) of this thread", self.quiet));
        }
        parts.join(" · ")
    }
}

// Marker intervals describe elapsed wall time. They overlap the exclusive
// title categories and cannot distinguish blocked time from running code.
#[derive(Default)]
struct Timeline {
    phases: Vec<(&'static str, u64)>,
    evidence: BTreeMap<&'static str, PhaseEvidence>,
    spacing: Option<PhaseEvidence>,
    probes: Option<u64>,
    executes: usize,
    longest_gap: Option<(usize, u64)>,
}

impl Timeline {
    fn from_events(prev: Event, ret: Event, events: &[Event], spans: &[Span]) -> Self {
        let mut line = Self::default();
        if prev.tid != ret.tid {
            return line;
        }
        let mut first = None;
        let mut last: Option<Event> = None;
        let mut longest_pair = None;
        let mut present = None;
        let mut host = None;
        let mut dxgi = None;
        for e in events.iter().filter(|e| e.tid == ret.tid) {
            match e.kind {
                "execute" if present.is_none() => {
                    first.get_or_insert(*e);
                    if let Some(previous) = last.replace(*e) {
                        let gap = e.at - previous.at;
                        if line.longest_gap.is_none_or(|(_, old)| gap > old) {
                            line.longest_gap = Some((line.executes, gap));
                            longest_pair = Some((previous, *e));
                        }
                    }
                    line.executes += 1;
                }
                "present" | "host" | "dxgi" => {
                    let marker = match e.kind {
                        "present" => &mut present,
                        "host" => &mut host,
                        _ => &mut dxgi,
                    };
                    if marker.replace(*e).is_some() {
                        return Self::default();
                    }
                }
                _ => {}
            }
        }
        let Some(p) = present else { return Self::default() };
        if host.is_some_and(|h| h.at < p.at) || dxgi.is_some_and(|d| d.at < host.unwrap_or(p).at) {
            return Self::default();
        }
        line.probes = (p.a & !15 == 0x100).then_some(p.a & 15);
        line.spacing = longest_pair.map(|(a, b)| PhaseEvidence::between(a, b, events, spans));
        let mut add = |name, a: Event, b: Event| {
            line.phases.push((name, b.at - a.at));
            line.evidence.insert(name, PhaseEvidence::between(a, b, events, spans));
        };
        if let Some(start) = first {
            add("Return to first Execute", prev, start);
            add("First Execute to Present", start, p);
        } else {
            add("Return to Present", prev, p);
        }
        match (host, dxgi) {
            (Some(h), Some(d)) => {
                add("Present to host", p, h);
                add("Host to DXGI", h, d);
            }
            (Some(h), None) => {
                add("Present to host", p, h);
                add("Host to return", h, ret);
            }
            (None, Some(d)) => add("Present to DXGI", p, d),
            (None, None) => add("Present to return", p, ret),
        }
        if let Some(d) = dxgi {
            add("DXGI marker to return", d, ret);
        }
        line
    }

    fn duration(&self, name: &str) -> Option<u64> {
        self.phases.iter().find(|x| x.0 == name).map(|x| x.1)
    }

    fn longest(&self) -> Option<(&'static str, u64)> {
        self.phases.iter().copied().max_by_key(|x| x.1)
    }

    fn table(&self, out: &mut impl Write, frame: &Frame, peer: Option<&Frame>) -> io::Result<()> {
        if self.phases.is_empty() {
            return Ok(());
        }
        writeln!(out, "<h3>Present thread timeline · elapsed ms</h3><p>These intervals include work and waits. They overlap the exclusive totals below. A dash means no matching interval.</p><table><tr><th>Markers</th><th>Frame</th><th>Peer</th><th>Change</th><th>Present thread evidence</th></tr>")?;
        for &(key, n) in &self.phases {
            write!(out, "<tr><td>{key}</td><td>{:.3}</td>", ms(n))?;
            if let Some(v) = peer.and_then(|p| p.timeline.duration(key)) {
                writeln!(out, "<td>{:.3}</td><td>{:+.3}</td>", ms(v), ms(n) - ms(v))?;
            } else {
                writeln!(out, "<td>—</td><td>—</td>")?;
            }
            writeln!(out, "<td>{}</td></tr>", self.evidence[key].explanation(Some(frame)))?;
        }
        writeln!(out, "</table>")?;
        if let Some(mask) = self.probes {
            let mut enabled = Vec::new();
            for (bit, name) in [(1, "wait"), (2, "site and release"), (4, "Sleep"), (8, "FIFO")] {
                if mask & bit != 0 {
                    enabled.push(name);
                }
            }
            let selected = if enabled.is_empty() { "none".to_owned() } else { enabled.join(", ") };
            writeln!(out, "<p>Timing probes enabled · {selected}. Wait and Sleep record calls of at least 100 µs. An enabled probe without a row indicates no qualifying call observed. Unlisted probes are disabled or unavailable.</p>")?;
        } else {
            writeln!(out, "<p>This capture has no timing probe declaration. Missing wait, release, Sleep or FIFO rows cannot rule out those operations.</p>")?;
        }
        writeln!(out, "<p>Cycles indicate thread work, without conversion to time. A quiet snapshot samples a thread without observed cycle progress. Neither identifies a blocking dependency.</p>")?;
        if let Some((i, gap)) = self.longest_gap {
            if let Some(info) = &self.spacing {
                writeln!(out, "<p>Longest Execute spacing evidence · {}</p>", info.explanation(Some(frame)))?;
            }
            writeln!(out, "<p>{} Execute markers. Longest spacing {:.3} ms between markers {i} and {}. This includes any intervening work.</p>", self.executes, ms(gap), i + 1)?;
        }
        Ok(())
    }
}

#[derive(Default)]
struct Frame {
    pressure: Vec<Event>,
    memory: Option<Event>,
    timeline: Timeline,
    targets: recorder_evidence::Targets,
    mirrors: Vec<Event>,
    packed: Vec<Event>,
    sync: recorder_sync::Evidence,
    makers: Vec<Event>,
    parts: Vec<Event>,
    relays: Vec<Event>,
    pending: Vec<recorder_pending::Wait>,
    rt: Vec<Event>,
    recycle: Vec<Event>,
    quiet: Vec<Event>,
    quiet_states: Vec<Event>,
    symbols: BTreeMap<u64, String>,
    binds: recorder_binds::Binds,
    mip_steps: recorder_mips::Steps,
    job_intervals: Vec<Event>,
    texture_calls: Vec<Event>,
    drain: Option<Event>,
    audit: recorder_wakes::Audit,
    longest_call: Option<Event>,
    id: u64,
    lo: u64,
    hi: u64,
    tid: u64,
    before: Option<u64>,
    title: BTreeMap<&'static str, u64>,
    wait: Option<Event>,
    site: Option<Event>,
    wake: Option<Event>,
    candidates: usize,
    previous_job: Option<Event>,
    chain: Chain,
    lists: u64,
    draws: u64,
    dispatches: u64,
    stages: BTreeMap<&'static str, u64>,
    jobs: Vec<Event>,
    overlap: Vec<(u64, u64, &'static str, usize)>,
    sizes: BTreeMap<u64, (usize, u64)>,
    ready: usize,
    samples: BTreeMap<(u64, u64, u64), usize>,
    peaks: BTreeMap<&'static str, (u64, u64)>,
}
impl Frame {
    fn us(&self) -> u64 {
        self.hi - self.lo
    }
    fn part(&self, k: &str) -> u64 {
        self.title.get(k).copied().unwrap_or(0)
    }
    fn distance(&self, y: &Self) -> f64 {
        [
            (self.lists, y.lists),
            (self.draws, y.draws),
            (self.dispatches, y.dispatches),
        ]
        .into_iter()
        .map(|(a, b)| a.abs_diff(b) as f64 / a.max(1) as f64)
        .sum()
    }
}
type Span = (u64, u64, &'static str);
// Attribute each slice once. A nested span takes priority over its container.
fn partition(lo: u64, hi: u64, spans: &[Span]) -> BTreeMap<&'static str, u64> {
    let mut edges = vec![lo, hi];
    for &(a, b, _) in spans {
        edges.extend([a.clamp(lo, hi), b.clamp(lo, hi)])
    }
    edges.sort_unstable();
    edges.dedup();
    let mut totals = BTreeMap::new();
    for edge in edges.windows(2) {
        let kind = spans
            .iter()
            .filter(|&&(a, b, _)| a <= edge[0] && b >= edge[1])
            .min_by_key(|&&(a, b, _)| b - a)
            .map_or("unknown", |x| x.2);
        *totals.entry(kind).or_default() += edge[1] - edge[0];
    }
    totals
}

#[derive(Default)]
struct Chain {
    matched: u64,
    blocked: u64,
    mip: u64,
    longest: u64,
    worker: u64,
    downstream: Option<Event>,
}

// A release on a matching handle is evidence for a possible handoff only.
// Re-arming a fence invalidates prior candidates. Never choose among ties.
fn candidate(events: &[Event], wait: Event, lo: u64) -> Option<Event> {
    if wait.c != 0 {
        return None;
    }
    let mut found = None;
    for &e in events.iter().rev() {
        if e.at < lo {
            break;
        }
        if e.at > wait.at || e.a != wait.b {
            continue;
        }
        if e.kind == "ask" {
            break;
        }
        if e.tid != wait.tid && matches!(e.kind, "set" | "eventset" | "semaphore" | "mutex") {
            if found.is_some() {
                return None;
            }
            found = Some(e);
        }
    }
    found
}

fn follow_waits(f: &Frame, events: &[Event]) -> Chain {
    let mut chain = Chain::default();
    let mut last = f.lo;
    for &wait in events.iter().filter(|e| e.tid == f.tid && e.kind == "wait") {
        let lo = wait.at.saturating_sub(wait.a).max(last);
        last = wait.at;
        if lo >= wait.at {
            continue;
        }
        let start = events.partition_point(|e| e.at < lo);
        let end = events.partition_point(|e| e.at <= wait.at);
        let window = &events[start..end];
        let Some(signal) = candidate(window, wait, lo) else {
            continue;
        };
        if signal.kind == "set" {
            continue;
        }
        chain.matched += wait.at - lo;
        let mut cursor = lo;
        for &e in window
            .iter()
            .filter(|e| e.tid == signal.tid && e.at <= signal.at)
        {
            let duration = match e.kind {
                "wait" => e.a,
                "mip" => e.c,
                _ => continue,
            };
            // Clip nested intervals to the title wait before its release.
            let begin = e.at.saturating_sub(duration).max(cursor);
            let overlap = e.at.saturating_sub(begin);
            cursor = e.at;
            if e.kind == "mip" {
                chain.mip += overlap;
            } else {
                chain.blocked += overlap;
                if overlap > chain.longest {
                    chain.longest = overlap;
                    chain.worker = e.tid;
                    chain.downstream = candidate(window, e, begin);
                }
            }
        }
    }
    chain
}

fn measure(prev: Event, ret: Event, events: &[Event]) -> Frame {
    let mut f = Frame {
        id: ret.frame,
        lo: prev.at,
        hi: ret.at,
        tid: ret.tid,
        ..Default::default()
    };
    let mut spans = Vec::new();
    for &e in events {
        if e.tid == ret.tid && prev.tid == ret.tid {
            match e.kind {
                "present" => f.before = Some(e.at - prev.at),
                // Marker is immediately BEFORE calling Present.
                "dxgi" => {
                    spans.push((e.at, ret.at, "DXGI"));
                    spans.push((e.at.saturating_sub(e.a), e.at, "pacing"));
                }
                "wait" | "sleep" | "call" | "cap" | "drain" | "reflex" | "relay" | "submitlock"
                | "bind" | "compile" | "blob" | "psowait" => {
                    spans.push((e.at.saturating_sub(e.a), e.at, e.kind));
                    if e.kind == "call" {
                        let us = e.a.min(e.at.saturating_sub(prev.at));
                        if us > 0 && f.longest_call.is_none_or(|c| c.a < us) {
                            f.longest_call = Some(Event { a: us, ..e });
                        }
                    }
                    if e.kind == "wait" && f.wait.is_none_or(|w| e.a > w.a) {
                        f.wait = Some(e);
                    }
                }
                "mip" => spans.push((e.at.saturating_sub(e.c), e.at, e.kind)),
                _ => {}
            }
        }
        match e.kind {
            "commands" => {
                f.draws += e.b;
                f.dispatches += e.c;
            }
            "execute" => f.lists += e.a,
            "finished" => f.jobs.push(e),
            "bind" => f.binds.add(e),
            "mipreg" | "mipissue" | "mipjob" | "mipfresh" | "mipreuse" | "mipbusy" => {
                f.mip_steps.add(e)
            }
            "mirrorpeak" => f.mirrors.push(e),
            "quiet" => f.quiet.push(e),
            "quietstate" => f.quiet_states.push(e),
            "execpart" => f.parts.push(e),
            "jobentry" | "jobgate" | "jobrun" => f.job_intervals.push(e),
            "jobahead" | "joborder" | "jobpops" | "jobreserve" | "jobflags" | "jobqueue" | "jobpick" => {
                f.job_intervals.push(e);
            }
            "texalias" | "texcommit" | "texpiece" => f.texture_calls.push(e),
            "relay" => f.relays.push(e),
            "psomake" => f.makers.push(e),
            "psowait" => f.pending.push(recorder_pending::Wait::new(e)),
            "psouse" => f.binds.uses.push(e),
            "psoprime" | "psokey" => f.binds.preparation.push(e),
            "recycle" => f.recycle.push(e),
            "lockfast" | "lockwait" | "lockwake" | "runready" | "runerror" => f.sync.note(e),
            "idxhead" | "idxblocks" | "idxkernel" | "idxblockkernel" => f.packed.push(e),
            "rtbatch" | "rtcalls" | "rtpeak" | "rtprep" | "rtinputs" | "rtsize" | "rtrefresh" | "rtfinish" => f.rt.push(e),
            "bindpeak" => f.binds.peak(e),
            "indirect" | "indirectsplit" => f.binds.indirect.push(e),
            "bindprobe" | "dispatchprobe" => f.binds.probes.push(e),
            "drain" if e.tid == f.tid && f.drain.is_none_or(|d| e.a > d.a) => f.drain = Some(e),
            "phase" => {
                let key = PHASES
                    .split_whitespace()
                    .nth(e.b.min(40) as usize)
                    .unwrap_or("unknown");
                *f.stages.entry(key).or_default() += e.c;
            }
            "mip" => {
                let x = f.sizes.entry(e.a).or_default();
                x.0 += 1;
                x.1 += e.c;
            }
            "pressure" => f.pressure.push(e),
            "ready" => f.ready += 1,
            "sample" => *f.samples.entry((e.a, e.b, e.c)).or_default() += 1,
            _ => {}
        }
        let (key, d) = match e.kind {
            "mip" => (e.kind, e.c),
            "heaplock" => ("descriptor lock wait", e.a),
            "mipsowner" => ("mip lock wait", e.a),
            "pick" => ("descriptor resolution", e.b),
            "publish" => ("publication", e.a),
            "storage" | "unpack" | "read" | "landing" | "compile" | "blob" | "bind"
            | "finished" | "relay" | "submitlock" => (e.kind, e.a),
            _ => continue,
        };
        // A measured zero still belongs to a real event and its thread.
        let peak = f.peaks.entry(key).or_insert((d, e.tid));
        if d > peak.0 {
            *peak = (d, e.tid)
        }
    }
    f.timeline = Timeline::from_events(prev, ret, events, &spans);
    f.title = partition(prev.at, ret.at, &spans);
    // Keep nested calls exclusive. The markers locate the remaining wall time
    // within presentation, but cannot tell us what blocked inside the host.
    if let Some(phase) = f.timeline.evidence.get("Host to DXGI")
        && let Some(&gap) = phase.exclusive.get("unknown")
        && events.iter().filter(|e| e.tid == ret.tid
            && matches!(e.kind, "present" | "host" | "dxgi")).all(|e| e.frame == ret.frame)
        && let Some(rest) = f.title.get_mut("unknown")
    {
        *rest -= gap;
        if *rest == 0 {
            f.title.remove("unknown");
        }
        f.title.insert("Host before DXGI", gap);
    }
    if prev.tid == ret.tid && events.iter().any(|e| e.kind == "site") {
        f.chain = follow_waits(&f, events);
    }
    if let Some(wait) = f.wait {
        let start = wait.at.saturating_sub(wait.a).max(f.lo);
        let mut groups = BTreeMap::new();
        for e in events {
            if e.at < start {
                continue;
            }
            if e.kind == "site" && e.at == wait.at && e.tid == wait.tid && e.b == wait.b {
                f.site = Some(*e);
            }
            // A timeout, failed wait or APC is never a signal match.
            if wait.c == 0 && e.at <= wait.at && e.a == wait.b {
                match e.kind {
                    "ask" => {
                        f.wake = None;
                        f.candidates = 0;
                    }
                    "set" | "eventset" | "semaphore" | "mutex" if e.tid != wait.tid => {
                        f.candidates += 1;
                        f.wake = (f.candidates == 1).then_some(*e);
                    }
                    _ => {}
                }
            }
            if e.tid == f.tid {
                continue;
            }
            let d = match e.kind {
                "mip" => e.c,
                "storage" | "unpack" | "read" | "landing" | "compile" | "blob" | "bind"
                | "finished" | "relay" => e.a,
                _ => continue,
            };
            let (sum, last, n) = groups.entry((e.tid, e.kind)).or_insert((0, 0, 0));
            let stop = e.at.min(wait.at);
            let begin = e.at.saturating_sub(d).max(start).max(*last);
            if stop <= begin {
                continue;
            }
            *sum += stop - begin;
            *last = stop;
            *n += 1;
        }
        if let Some(s) = f.wake {
            f.previous_job = events
                .iter()
                .rev()
                .find(|e| {
                    e.tid == s.tid
                        && e.at >= start
                        && e.at <= s.at
                        && matches!(
                            e.kind,
                            "mip"
                                | "finished"
                                | "unpack"
                                | "read"
                                | "landing"
                                | "compile"
                                | "blob"
                                | "bind"
                                | "relay"
                        )
                })
                .copied();
        }
        f.overlap = groups
            .into_iter()
            .filter(|(_, v)| v.0 > 0)
            .map(|((tid, k), (sum, _, n))| (sum, tid, k, n))
            .collect();
        f.overlap.sort_unstable_by(|a, b| b.0.cmp(&a.0));
    }
    if prev.tid == ret.tid {
        f.audit = recorder_wakes::Audit::counters(events);
    }
    f
}

// Keep a bounded half-second reorder window for concurrent writers.
#[derive(Default)]
struct Stream {
    prev: Option<Event>,
    last: u64,
    prior: Vec<Event>,
    current: Vec<Event>,
    rows: Vec<Frame>,
}
impl Stream {
    fn flush(&mut self, items: &mut Vec<Event>, cut: u64) -> Result<()> {
        items.sort_by_key(|e| e.at);
        let n = items.partition_point(|e| e.at <= cut);
        for e in items.drain(..n) {
            if e.at < self.last {
                return Err("event outside reorder window".into());
            }
            self.last = e.at;
            if e.kind == "returned" {
                if let Some(p) = self.prev.replace(e) {
                    let mut f = measure(p, e, &self.current);
                    // A producer can already be waiting when the parent frame starts.
                    if f.us() > SLOW && p.tid == e.tid {
                        let floor = self.rows.last().map_or(f.lo, |last| last.lo);
                        self.prior.extend_from_slice(&self.current);
                        f.audit.trace(f.tid, f.lo, f.hi, floor, &self.prior);
                    }
                    self.rows.push(f);
                    std::mem::swap(&mut self.current, &mut self.prior);
                }
                self.current.clear();
            } else if self.prev.is_some() && e.kind != "other" {
                if self.current.len() >= 1_000_000 {
                    return Err("too many events without a Present return".into());
                }
                // The Present wrapper logs completion just after the return marker.
                // Match the completed frame and keep only its overlap for ranking.
                // The next frame still owns the tail of the original event.
                if e.kind == "call" && e.b == 3
                    && let Some(last) = self.rows.last_mut()
                    && last.tid == e.tid && last.id == e.frame && last.before.is_some()
                {
                    let start = e.at.saturating_sub(e.a).max(last.lo);
                    let overlap = last.hi.saturating_sub(start);
                    if overlap > 0 && last.longest_call.is_none_or(|c| c.a < overlap) {
                        last.longest_call = Some(Event { a: overlap, ..e });
                    }
                }
                self.current.push(e);
            }
        }
        Ok(())
    }
}
fn collect(input: impl BufRead) -> Result<(Vec<Frame>, Event, recorder_queue::Ledger)> {
    let mut lifecycle = Vec::new();
    let mut lines = input.lines();
    if lines.next().transpose()?.as_deref() != Some(HEADER) {
        return Err("unexpected CSV header".into());
    }
    let mut stream = Stream::default();
    let mut holds = BTreeMap::<u32, Vec<Event>>::new();
    let mut ledger = recorder_queue::Ledger::default();
    let mut items = Vec::new();
    let (mut footer, mut count, mut max) = (None, 0, 0);
    for line in lines {
        if footer.is_some() {
            return Err("trailing data after footer".into());
        }
        let line = line?;
        let e = parse(&line).map_err(|err| format!("line {}: {err}", count + 2))?;
        if e.kind == "complete" {
            footer = Some(e);
            continue;
        }
        count += 1;
        max = max.max(e.at);
        let raw = if e.kind == "other" {
            line.split(',').nth(4).unwrap_or_default()
        } else {
            e.kind
        };
        if matches!(e.kind, "lockfast" | "lockwait" | "lockwake") {
            holds.entry(e.a as u32).or_default().push(e);
        }
        if matches!(e.kind, "psodeclare" | "psofirst") {
            lifecycle.push(e);
        }
        ledger.coverage.note(e.kind, raw);
        ledger.coverage.timeline.note(e);
        ledger.note(e);
        items.push(e);
        if count % 32768 == 0 {
            stream.flush(&mut items, max.saturating_sub(500000))?;
            if items.len() > 1_000_000 {
                return Err("reorder buffer exhausted".into());
            }
        }
    }
    let footer = footer.ok_or("missing completion row, wait until export finishes")?;
    if footer.a != count || footer.b != 0 {
        return Err(format!(
            "incomplete trace, read {count}, expected {}, dropped {}",
            footer.a, footer.b
        )
        .into());
    }
    stream.flush(&mut items, u64::MAX)?;
    if stream.rows.is_empty() {
        return Err("no complete Present intervals".into());
    }
    recorder_pending::join(&mut stream.rows, &lifecycle);
    recorder_sync::join(&mut stream.rows, &mut holds);
    Ok((stream.rows, footer, ledger))
}
fn locate(input: &Path) -> Result<PathBuf> {
    if input.is_file() && input.extension().is_some_and(|x| x == "csv") {
        return Ok(input.to_owned());
    }
    let dir = if input.is_dir() {
        input.to_owned()
    } else {
        let log = BufReader::new(File::open(input)?);
        let mut latest = None;
        for line in log.lines() {
            if let Some((_, p)) = line?.split_once("Recorder capture folder: ") {
                latest = Some(PathBuf::from(p.trim()))
            }
        }
        latest.ok_or("capture folder missing from log, pass the CSV path")?
    };
    let mut files = Vec::new();
    for entry in fs::read_dir(dir)? {
        let p = entry?.path();
        if p.is_file()
            && p.extension()
                .is_some_and(|e| e.eq_ignore_ascii_case(std::ffi::OsStr::new("csv")))
        {
            let mut header = String::new();
            BufReader::new(File::open(&p)?).read_line(&mut header)?;
            if header.trim_end() == HEADER {
                files.push(p)
            }
        }
    }
    if files.len() != 1 {
        return Err("expected one CSV, pass its path explicitly".into());
    }
    Ok(files.remove(0))
}
fn peer<'a>(x: &Frame, rows: &'a [Frame]) -> Option<&'a Frame> {
    // Return intervals are chronological. Bound the search for full JSON exports.
    let start = rows.partition_point(|r| r.hi < x.hi.saturating_sub(5_000_000));
    let end = rows.partition_point(|r| r.hi <= x.hi.saturating_add(5_000_000));
    rows[start..end].iter()
        .filter(|y| {
            y.id != x.id
                && y.us() <= 25000
                && x.hi.abs_diff(y.hi) <= 5_000_000
                && x.distance(y) <= 0.5
        })
        .min_by(|a, b| {
            x.distance(a)
                .total_cmp(&x.distance(b))
                .then(x.hi.abs_diff(a.hi).cmp(&x.hi.abs_diff(b.hi)))
        })
}
fn context(csv: &Path, dir: &Path, f: &Frame) -> Result<()> {
    let mut out = BufWriter::new(File::create_new(dir.join("context.csv"))?);
    writeln!(out, "{HEADER}")?;
    for line in BufReader::new(File::open(csv)?).lines().skip(1) {
        let line = line?;
        let e = parse(&line)?;
        if e.kind != "complete"
            && (f.lo.saturating_sub(5_000_000)..=f.hi.saturating_add(5_000_000)).contains(&e.at)
        {
            writeln!(out, "{line}")?;
        }
    }
    out.flush()?;
    Ok(())
}

fn run() -> Result<()> {
    let mut args = env::args_os().skip(1);
    let mut file = None;
    let mut output = None;
    let mut focus = None;
    let mut skip: Option<u64> = None;
    let mut end = u64::MAX;
    while let Some(arg) = args.next() {
        match arg.to_str() {
            Some("--output-dir") => {
                output = Some(PathBuf::from(args.next().ok_or("expected report directory")?));
            }
            Some("--frame") => {
                focus = Some(
                    args.next()
                        .ok_or("expected frame number")?
                        .to_string_lossy()
                        .parse::<u64>()?,
                )
            }
            Some("--skip-ms") => {
                skip = Some(args
                    .next()
                    .ok_or("expected skip time")?
                    .to_string_lossy()
                    .parse()?)
            }
            Some("--end-ms") => {
                end = args
                    .next()
                    .ok_or("expected end time")?
                    .to_string_lossy()
                    .parse()?
            }
            Some("--help" | "-h") => {
                println!(
                    "recorder-inspect [CSV|directory|play.log] [--skip-ms MS (default 3000 for DLSS and legacy, 0 otherwise)] [--end-ms 140000] [--frame ID] [--output-dir DIR] — default capture/reports or LARP_RECORDER_REPORT_DIR, writes index.html, CSV, report.json and analysis-prompt.md"
                );
                return Ok(());
            }
            _ if file.is_none() => file = Some(PathBuf::from(arg)),
            _ => return Err("unexpected argument, see --help".into()),
        }
    }
    let input = match file {
        Some(p) => p,
        None => env::current_exe()?
            .parent()
            .and_then(Path::parent)
            .and_then(Path::parent)
            .ok_or("expected bin/recorder")?
            .join("logs/play.log"),
    };
    let csv = std::path::absolute(locate(&input)?)?;
    let (mut all, footer, mut ledger) = collect(BufReader::with_capacity(1 << 20, File::open(&csv)?))?;
    ledger.coverage.timeline.read_trigger(&csv)?;
    let skip = skip.unwrap_or_else(|| ledger.coverage.timeline.default_skip_ms());
    if input.is_file() && input.extension().is_some_and(|ext| ext.eq_ignore_ascii_case("log")) {
        ledger.coverage.timeline.read_log(BufReader::new(File::open(&input)?))?;
    }
    recorder_exports::resolve(&csv, &mut all);
    let start = skip.checked_mul(1000).ok_or("skip too large")?;
    let first = all.partition_point(|f| f.lo < start);
    let tail = &mut all[first..];
    let count = tail.partition_point(|f| f.hi <= end.saturating_mul(1000));
    recorder_memory::correlate(&mut tail[..count]);
    let rows = &tail[..count];
    if rows.is_empty() {
        return Err("empty analysis window, check --skip-ms and --end-ms".into());
    }
    let selected = focus
        .map(|id| {
            rows.iter()
                .find(|f| f.id == id)
                .ok_or("frame outside window")
        })
        .transpose()?;
    let dir = recorder_output::create(&csv, output)?;
    if let Some(f) = selected {
        context(&csv, &dir, f)?;
    }
    render(&dir, rows, footer, focus, &ledger, Some(&csv))?;
    println!("Report saved in {}", dir.display());
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        eprintln!("Recorder analysis failed: {e}");
        std::process::exit(1)
    }
}
fn ranked(f: &Frame) -> Vec<(&'static str, u64)> {
    let mut v: Vec<_> = f.title.iter().map(|(&k, &n)| (k, n)).collect();
    v.sort_by_key(|x| std::cmp::Reverse(x.1));
    v
}
// Wire order of framewaits::Call. Keep future codes numeric until known.
fn call_name(code: u64) -> String {
    match code {
        0 => "ExecuteCommandLists",
        1 => "queue Signal",
        2 => "queue Wait",
        3 => "Present",
        4 => "frame event poll",
        5 => "blocking frame event wait",
        _ => return format!("call code {code}"),
    }.into()
}

fn lead(f: &Frame) -> String {
    let mut text = primary_span(f);
    if let Some(c) = f.longest_call {
        text.push_str(&format!(" Longest title call was {} ({:.3} ms inclusive inside this frame).", call_name(c.b), ms(c.a)));
    }
    if ranked(f)[0].0 != "wait" && f.audit.has_links() {
        text.push(' ');
        text.push_str(&f.audit.summary());
    }
    text
}

fn primary_span(f: &Frame) -> String {
    let (k, d) = ranked(f)[0];
    if k == "Host before DXGI" {
        return format!("{:.3} ms elapsed in host presentation before the DXGI marker outside nested calls. The inner operation was not measured.", ms(d));
    }
    if k == "wait" {
        let mut text = format!("Thread {} spent {:.2} ms waiting.", f.tid, ms(d));
        let explanation = f.audit.summary();
        if !explanation.is_empty() {
            text.push(' ');
            text.push_str(&explanation);
        } else if let Some(w) = f.wait {
            text.push_str(&format!(" Longest recorded wait on handle {} lasted {:.3} ms.", w.b, ms(w.a)));
        }
        return text;
    }
    if k == "unknown" {
        return format!("{:.3} ms on the Present thread fell outside timed calls. No call duration was recorded for that time.", ms(d));
    }
    format!("{k} occupied {:.2} ms of this frame.", ms(d))
}

fn diagnosis(f: &Frame, peer: Option<&Frame>) -> String {
    let Some(p) = peer else {
        return "No nearby comparison. The largest measured span alone cannot establish a cause."
            .into();
    };
    if f.us() <= p.us() {
        return "No slowdown relative to the nearby frame.".into();
    }
    let Some((kind, extra)) = f
        .title
        .iter()
        .map(|(&k, &n)| (k, n.saturating_sub(p.part(k))))
        .max_by_key(|&(_, extra)| extra)
    else {
        return "No timing evidence.".into();
    };
    if kind == "unknown" || extra == 0 {
        let mut text = format!("Frame {} was {:.3} ms slower than frame {}.", f.id, ms(f.us() - p.us()), p.id);
        let increase = f.timeline.phases.iter().filter_map(|&(phase, us)| {
            let other = p.timeline.duration(phase)?;
            (us > other).then(|| (phase, us - other))
        }).max_by_key(|x| x.1);
        if let Some((phase, delta)) = increase {
            text.push_str(&format!(" Largest elapsed increase · {phase} (+{:.3} ms).", ms(delta)));
        }
        if let Some((phase, _)) = increase {
            if let Some(info) = f.timeline.evidence.get(phase) {
                text.push_str(&format!(" {}.", info.explanation(None)));
            }
        } else {
            text.push_str(&format!(" {:.3} ms more outside timed calls. No matching marker interval grew.", ms(extra)));
        }
        for e in f.quiet.iter().filter(|e| e.a == f.tid) {
            if let Some(name) = f.symbols.get(&e.b) {
                text.push_str(&format!(" At +{:.3} ms this thread was sampled in {name} (RVA 0x{:x}). This sample gives no duration or wake source.", ms(e.at.saturating_sub(f.lo)), e.b as u32));
                break;
            }
        }
        return text;
    }
    let mut text = format!(
        "Frame time increased by {:.2} ms versus frame {}. The largest increase was {} (+{:.2} ms).",
        ms(f.us() - p.us()),
        p.id,
        kind,
        ms(extra)
    );
    if kind != "wait" {
        return text;
    }
    let c = &f.chain;
    if c.matched == 0 || p.chain.matched == 0 {
        text.push_str(" Insufficient signal coverage in this frame or its comparison. The difference in worker waits was not measured.");
        return text;
    }
    // Do not count missing signal coverage in the comparison as a speedup.
    let missing = p.part("wait").saturating_sub(p.chain.matched);
    let blocked = c.blocked.saturating_sub(p.chain.blocked);
    let mip = c.mip.saturating_sub(p.chain.mip);
    if blocked.max(mip).saturating_sub(missing) < extra.div_ceil(2) {
        text.push_str(" Recorded worker activity does not explain most of the extra wait.");
    } else if blocked >= mip {
        text.push_str(&format!(" Signaling threads spent {:.2} ms more waiting during the same intervals.", ms(blocked)));
    } else {
        text.push_str(&format!(
            " Mip allocation on signaling workers overlapped {:.2} ms more of the title waits.",
            ms(mip)
        ));
    }
    text
}

fn workload(f: &Frame, coverage: &Coverage) -> String {
    let mut text = String::new();
    if coverage.counts.contains_key("execute") {
        text.push_str(&format!(" · {} lists", f.lists));
    }
    if coverage.counts.contains_key("commands") {
        text.push_str(&format!(" · {} draws · {} dispatches", f.draws, f.dispatches));
    }
    text
}

fn detail(out: &mut impl Write, f: &Frame, peer: Option<&Frame>, coverage: &Coverage) -> io::Result<()> {
    writeln!(
        out,
        "<article id='f{}'><a href='#top'>↑ Overview</a><h2>Frame {} · {:.2} ms</h2><p>{}</p>",
        f.id,
        f.id,
        ms(f.us()),
        lead(f)
    )?;
    writeln!(
        out,
        "<p>At {:.3} s · Present thread {}{}</p>",
        f.hi as f64 / 1e6,
        f.object("thread", f.tid),
        workload(f, coverage)
    )?;
    recorder_memory::detail(out, f)?;
    if let Some(p) = peer {
        writeln!(
            out,
            "<p>Nearby comparison · frame {} took {:.2} ms{}.</p>",
            p.id,
            ms(p.us()),
            workload(p, coverage)
        )?;
    } else {
        writeln!(
            out,
            "<p>No comparable healthy interval within five seconds.</p>"
        )?
    }
    writeln!(
        out,
        "<h3>What slowed this frame?</h3><p>{}</p>",
        diagnosis(f, peer)
    )?;
    f.timeline.table(out, f, peer)?;
    let c = &f.chain;
    if c.matched > 0 {
        writeln!(
            out,
            "<p>Title waits with a unique candidate release covered {:.2} ms. Within them, signaling workers waited {:.2} ms and spent {:.2} ms allocating mips. These times overlap the title waits.</p>",
            ms(c.matched),
            ms(c.blocked),
            ms(c.mip)
        )?;
        if c.longest > 0 {
            write!(
                out,
                "<p>Longest nested wait · thread {} · {:.2} ms inside the title wait. ",
                f.object("thread", c.worker),
                ms(c.longest)
            )?;
            if let Some(s) = c.downstream {
                write!(
                    out,
                    "Matching upstream signal · {} on thread {} for handle {}.",
                    f.activity(s.kind, s.tid),
                    f.object("thread", s.tid),
                    f.object("handle", s.a)
                )?;
                if s.kind != "set" {
                    write!(out, " Caller {}.", f.object("site", s.b))?;
                }
            } else {
                write!(out, "No unique upstream signal observed.")?;
            }
            writeln!(out, " Handle timing alone cannot confirm a dependency.</p>")?;
        }
    }
    writeln!(
        out,
        "<div class='grid'><section><h3>Present thread · exclusive ms</h3><table><tr><th>Activity</th><th>Frame</th><th>Peer</th></tr>"
    )?;
    for (k, n) in ranked(f) {
        let refval = peer.map_or_else(|| "—".into(), |p| format!("{:.2}", ms(p.part(k))));
        writeln!(
            out,
            "<tr><td>{}</td><td>{:.2}</td><td>{refval}</td></tr>",
            if k == "unknown" { "Outside timed calls".into() } else { f.activity(k, f.tid) },
            ms(n)
        )?;
    }
    writeln!(out, "</table>")?;
    if let Some(w) = f.wait {
        writeln!(out, "</section><section><h3>Longest handle wait</h3>")?;
        writeln!(
            out,
            "<p>Thread {} · handle {} · {:.2} ms · result 0x{:X}</p>",
            f.object("thread", w.tid),
            f.object("handle", w.b),
            ms(w.a),
            w.c
        )?;
        if let Some(site) = f.site {
            let timeout = match site.c as u32 {
                u32::MAX => "infinite".to_string(),
                v => format!("{v} ms"),
            };
            writeln!(
                out,
                "<p>Wait caller {} · timeout {timeout} · alertable {}</p>",
                f.object("site", site.a),
                site.c >> 32 != 0
            )?;
        }
        if w.c != 0 {
            writeln!(
                out,
                "<p>Wait did not return WAIT_OBJECT_0. No signal attributed.</p>"
            )?;
        } else if f.candidates > 1 {
            writeln!(
                out,
                "<p>Ambiguous wake. {} signals matched this handle during the wait.</p>",
                f.candidates
            )?;
        } else if let Some(s) = f.wake {
            writeln!(
                out,
                "<p>Thread signal · {} on thread {} began {:.3} ms before return on the same handle.</p>",
                f.activity(s.kind, s.tid),
                f.object("thread", s.tid),
                ms(w.at - s.at)
            )?;
            if s.kind != "set" {
                writeln!(
                    out,
                    "<p>Signal caller {} · call duration {:.3} ms</p>",
                    f.object("site", s.b),
                    ms(s.c)
                )?;
            }
            if let Some(job) = f.previous_job {
                writeln!(
                    out,
                    "<p>Last observed completion on this thread during the wait was {} at {:.3} ms before the signal. Dependency unverified.</p>",
                    job.kind,
                    ms(s.at - job.at)
                )?;
            }
        } else {
            writeln!(
                out,
                "<p>No signal recorded on this handle during the wait. The wake source was not measured.</p>"
            )?
        }
        if let Some(&(n, t, k, _)) = f.overlap.first() {
            writeln!(
                out,
                "<p class='hint'>The longest overlap was {} on thread {} at {:.2} ms. Compare the busiest thread for each activity below. Concurrent work alone cannot establish causation.</p>",
                f.activity(k, t),
                f.object("thread", t),
                ms(n)
            )?;
            writeln!(
                out,
                "<table><tr><th>Worker / activity</th><th>Calls</th><th>Overlap ms</th></tr>"
            )?;
            let mut shown = std::collections::BTreeSet::new();
            for (us, tid, key, calls) in &f.overlap {
                if !shown.insert(key) {
                    continue;
                }
                writeln!(
                    out,
                    "<tr><td>{} / {}</td><td>{calls}</td><td>{:.2}</td></tr>",
                    f.object("thread", *tid),
                    f.activity(key, *tid),
                    ms(*us)
                )?
            }
            writeln!(out, "</table>")?;
        }
    }
    writeln!(
        out,
        "</section></div><details><summary>Submission, memory and CPU evidence</summary><div class='grid'><section>"
    )?;
    if !f.stages.is_empty() {
        writeln!(out, "<h3>FIFO stages · worker ms</h3>")?;
    }
    let mut stages: Vec<_> = f.stages.iter().collect();
    stages.sort_by_key(|x| std::cmp::Reverse(*x.1));
    for (k, n) in stages.into_iter().take(8) {
        writeln!(
            out,
            "<div>{} · {:.3}</div>",
            PHASES
                .split_whitespace()
                .position(|v| v == *k)
                .map_or_else(|| k.to_string(), |n| f.object("stage", n as u64)),
            *n as f64 / 1e6
        )?
    }
    if let Some(e) = f.jobs.iter().max_by_key(|e| e.a) {
        writeln!(
            out,
            "<p>Longest job · ticket {} on thread {} ran {:.2} ms after {:.2} ms queued.</p>",
            f.object("ticket", e.b),
            f.object("thread", e.tid),
            ms(e.a),
            ms(e.c)
        )?;
    }
    if !f.peaks.is_empty() {
        writeln!(out, "<h3>Longest observed calls</h3>")?;
    }
    for (k, (n, tid)) in &f.peaks {
        writeln!(
            out,
            "<div>{} · {:.3} ms · thread {}</div>",
            f.activity(k, *tid),
            ms(*n),
            f.object("thread", *tid)
        )?
    }
    let (mut total, mut bytes, mut time) = (0, 0u128, 0);
    for (&size, &(n, us)) in &f.sizes {
        total += n;
        bytes += size as u128 * n as u128;
        time += us
    }
    if total != 0 || f.ready != 0 {
        write!(out, "</section><section><h3>Mip allocations</h3>")?;
        if coverage.counts.contains_key("mip") {
            writeln!(
                out,
                "<p>{total} requests · {:.2} MiB · {:.2} worker ms</p>",
                bytes as f64 / 1048576.,
                ms(time)
            )?;
        }
        if coverage.counts.contains_key("ready") {
            writeln!(out, "<p>{} ready hits</p>", f.ready)?;
        }
    }
    let mut sizes: Vec<_> = f.sizes.iter().collect();
    sizes.sort_by_key(|x| std::cmp::Reverse(x.1.1));
    for (size, (n, us)) in sizes.into_iter().take(8) {
        writeln!(
            out,
            "<div>{} B × {n} · {:.2} ms</div>",
            f.object("size", *size),
            ms(*us)
        )?
    }
    if !f.quiet.is_empty() {
        writeln!(out, "<h3>Workers with unchanged cycle counts</h3><p>Snapshots after at least 12 ms without observed progress. Unchanged cycles alone do not measure scheduling delay. These observations are excluded from CPU sample counts.</p>")?;
        for e in &f.quiet {
            writeln!(out, "<div>{} · +{:.3} ms · {}</div>", f.object("thread", e.a),
                ms(e.at.saturating_sub(f.lo)), quiet_text(f, *e))?;
        }
    }
    if !f.samples.is_empty() {
        writeln!(
            out,
            "<h3>CPU samples</h3><p>Thread · module + offset · first caller · hits</p>"
        )?;
    }
    let mut samples: Vec<_> = f.samples.iter().collect();
    samples.sort_by_key(|x| std::cmp::Reverse(*x.1));
    for ((tid, loc, caller), n) in samples.into_iter().take(8) {
        writeln!(
            out,
            "<div>{} · module {} · location {} · caller {} · {n}</div>",
            f.object("thread", *tid),
            loc >> 32,
            f.object("site", *loc),
            f.object("site", *caller)
        )?
    }
    writeln!(out, "</section></div></details></article>")
}

fn render(
    dir: &Path,
    rows: &[Frame],
    foot: Event,
    focus: Option<u64>,
    ledger: &recorder_queue::Ledger,
    csv_source: Option<&Path>,
) -> Result<()> {
    recorder_objects::write_page(dir, rows)?;
    let mut out = BufWriter::new(File::create_new(dir.join("index.html"))?);
    let mut csv = BufWriter::new(File::create_new(dir.join("frames.csv"))?);
    let mut spikes = BufWriter::new(File::create_new(dir.join("spikes.csv"))?);
    let header = "frame,end_s,interval_ms,title_tid,wait_ms,drain_ms,dxgi_ms,unexplained_ms,lists,draws,dispatches,largest_span";
    writeln!(csv, "{header}")?;
    writeln!(spikes, "{header}")?;
    let first = rows[0].lo;
    let last = rows.last().unwrap().hi;
    let duration = last - first;
    if duration == 0 {
        return Err("zero time span".into());
    }
    let mut times: Vec<_> = rows.iter().map(Frame::us).collect();
    times.sort_unstable();
    let count = |n| times.len() - times.partition_point(|&v| v <= n);
    let pct = |p: usize| ms(times[(times.len() * p).div_ceil(100) - 1]);
    let worst = rows.iter().max_by_key(|f| f.us()).unwrap();
    let summary = format!(
        "{} intervals · {:.2} FPS · P95 {:.2} ms · P99 {:.2} ms · worst {:.2} ms (frame {})",
        rows.len(),
        rows.len() as f64 * 1e6 / duration as f64,
        pct(95usize),
        pct(99usize),
        ms(worst.us()),
        worst.id
    );
    let counts = format!(
        "Over 35 ms · {}     Over 40 ms · {}     Over 50 ms · {}     Over 100 ms · {}",
        count(35000),
        count(40000),
        count(50000),
        count(100000)
    );
    println!("{summary}\n{counts}\n{}", lead(worst));
    if let Some((n, t, k, _)) = worst.overlap.first() {
        println!(
            "Longest concurrent activity: {k} on {t}, {:.2} ms overlap. Concurrent work overlaps the wait.",
            ms(*n)
        )
    }
    let groups = GROUPS
        .split_whitespace()
        .enumerate()
        .filter_map(|(i, g)| (foot.c & (1 << i) != 0).then_some(g))
        .collect::<Vec<_>>()
        .join(", ");
    writeln!(
        out,
        "{}<h1>Frame pacing</h1><a href='objects.html'>What do these measurements mean?</a><p>{summary}</p><strong>{counts}</strong><p>{:.2}–{:.2} seconds from capture start · {} events · zero drops</p><p>Requested groups · {groups}</p>",
        include_str!("recorder_header.html"),
        first as f64 / 1e6,
        last as f64 / 1e6,
        foot.a
    )?;
    recorder_memory::overview(&mut out, rows)?;
    recorder_json::write(dir, rows, foot, &ledger.coverage, focus, &times)?;
    writeln!(out, "<p><a href='report.json'>Machine-readable report</a> · <a href='analysis-prompt.md'>Agent analysis prompt</a></p>")?;
    if ledger.coverage.counts.len() < METRICS.len() {
        writeln!(
            out,
            "<p>Only observed channels are shown. Omitted metrics are unavailable, not zero. See capture coverage for the full list.</p>"
        )?;
    }
    ledger.coverage.timeline.html(&mut out, rows, focus, worst.id)?;
    ledger.coverage.write(&mut out)?;
    writeln!(
        out,
        "<p>Intervals between Present returns. Select a highlighted point or a frame number. Missing groups limit attribution. Worker times overlap and must not be summed.</p>"
    )?;
    if let (Some(site), Some(signal)) = (worst.site, worst.wake) {
        if matches!(signal.kind, "semaphore" | "mutex" | "eventset") {
            writeln!(
                out,
                "<h2>Worst frame handoff on other frames</h2><p>Longest wait at {} with one candidate {} from {} on thread {}. Compare frequency and duration before inferring a cause.</p>",
                worst.object("site", site.a),
                worst.activity(signal.kind, signal.tid),
                worst.object("site", signal.b),
                worst.object("thread", signal.tid)
            )?;
            for slow in [false, true] {
                let group = rows.iter().filter(|f| (f.us() > 35000) == slow);
                let total = group.clone().count();
                let mut waits = group
                    .filter_map(|f| {
                        let s = f.wake?;
                        (f.site?.a == site.a
                            && (s.kind, s.b, s.tid) == (signal.kind, signal.b, signal.tid))
                            .then_some(f.wait?.a)
                    })
                    .collect::<Vec<_>>();
                waits.sort_unstable();
                let label = if slow { "Over 35 ms" } else { "Up to 35 ms" };
                write!(out, "<p>{label} · {} of {total} frames", waits.len())?;
                if !waits.is_empty() {
                    let n = waits.len();
                    let median = (ms(waits[(n - 1) / 2]) + ms(waits[n / 2])) / 2.0;
                    write!(out, " · median matched wait {median:.3} ms")?;
                }
                writeln!(out, "</p>")?;
            }
        }
    }
    let target = focus
        .and_then(|id| rows.iter().find(|f| f.id == id))
        .unwrap_or(worst);
    let handoff = |out: &mut BufWriter<File>, f: &Frame| {
        if !f.mirrors.is_empty() {
            writeln!(
                out,
                "<h3>Slow descriptor mirrors</h3><p>Reported after unlocking. Wall time includes scheduling and overlaps the pass.</p>"
            )?;
            for &e in &f.mirrors {
                writeln!(
                    out,
                    "<p>Thread {} · {}</p>",
                    f.object("thread", e.tid),
                    mirror_text(e)
                )?;
            }
        }
        recorder_binds::show(out, f)?;
        recorder_mips::show(out, f)?;
        recorder_jobs::show(out, f)?;
        recorder_textures::show(out, f)?;
        recorder_packed::show(out, f)?;
        recorder_sync::show(out, f)?;
        recorder_pending::show(out, f)?;
        recorder_submission::show(out, f)?;
        recorder_rt::show(out, f)?;
        recorder_recycle::show(out, f)?;
        ledger.show(out, f)?;
        recorder_wakes::show(
            out,
            f,
            peer(f, rows),
            rows[..rows.partition_point(|r| r.hi <= f.lo)]
                .iter()
                .rev()
                .take_while(|r| f.lo - r.hi <= 500000)
                .find(|r| r.us() <= 25000),
        )
    };
    if target.audit.has_links() {
        writeln!(
            out,
            "<p><a href='handoff.html'>Open worker handoff for frame {}</a></p>",
            target.id
        )?;
        let mut page = BufWriter::new(File::create_new(dir.join("handoff.html"))?);
        writeln!(
            page,
            "{}<a href='objects.html'>Object guide</a> · <a href='index.html#f{}'>← Frame report</a><p>At {:.3} s · {:.2} ms between Present returns</p>",
            include_str!("recorder_header.html"),
            target.id,
            ms(target.hi) / 1000.,
            ms(target.us())
        )?;
        handoff(&mut page, target)?;
        writeln!(page, "</main></body></html>")?;
        page.flush()?;
    }
    let height = ms(worst.us()).max(50.) * 1.1;
    let x = |f: &Frame| 50. + 1080. * (f.hi - first) as f64 / duration as f64;
    let y = |n: f64| 220. - 200. * n / height;
    writeln!(
        out,
        "<svg viewBox='0 0 1160 260' aria-label='Frame times in milliseconds'>"
    )?;
    for v in [0., 35., height] {
        writeln!(
            out,
            "<text x='3' y='{}'>{v:.0}</text><path d='M50 {}H1130' stroke='{}'/>",
            y(v) + 4.,
            y(v),
            if v == 35. { "#e19958" } else { "#345064" }
        )?;
    }
    for i in 0..=6 {
        writeln!(
            out,
            "<text x='{}' y='245' text-anchor='middle'>{:.1}s</text>",
            50 + 180 * i,
            (first as f64 + i as f64 / 6. * duration as f64) / 1e6
        )?;
    }
    write!(out, "<polyline fill='none' stroke='#5ad5ce' points='")?;
    for f in rows {
        write!(out, "{:.2},{:.2} ", x(f), y(ms(f.us())))?
    }
    writeln!(out, "'/>")?;
    let mut picks = Vec::new();
    let mut pairs = 0;
    for (i, f) in rows.iter().enumerate() {
        let line = format!(
            "{},{:.6},{:.3},{},{},{},{},{:.3},{},{},{},{}",
            f.id,
            f.hi as f64 / 1e6,
            ms(f.us()),
            f.tid,
            ledger.coverage.measured("wait", format_args!("{:.3}", ms(f.part("wait"))), ""),
            ledger.coverage.measured("drain", format_args!("{:.3}", ms(f.part("drain"))), ""),
            ledger.coverage.measured("dxgi", format_args!("{:.3}", ms(f.part("DXGI"))), ""),
            ms(f.part("unknown")),
            ledger.coverage.measured("execute", f.lists, ""),
            ledger.coverage.measured("commands", f.draws, ""),
            ledger.coverage.measured("commands", f.dispatches, ""),
            ranked(f)[0].0
        );
        writeln!(csv, "{line}")?;
        if f.us() > SLOW {
            writeln!(spikes, "{line}")?
        }
        let pair = i > 0 && rows[i - 1].us() + f.us() > 90000;
        if pair {
            pairs += 1;
        }
        if f.us() > SLOW || pair || focus == Some(f.id) || f.id == worst.id {
            picks.push(f);
            writeln!(
                out,
                "<a href='#f{}'><circle cx='{:.2}' cy='{:.2}' r='5'><title>Frame {} · {:.2} ms</title></circle></a>",
                f.id,
                x(f),
                y(ms(f.us())),
                f.id,
                ms(f.us())
            )?;
        }
    }
    writeln!(
        out,
        "</svg><p>{pairs} consecutive pairs exceeded 90 ms. The table includes slow frames, pair endings and the selected frame.</p><table><tr><th>Frame</th><th>Seconds</th><th>Total ms</th><th>Longest marker interval</th>"
    )?;
    let before = picks.iter().any(|f| f.before.is_some());
    if before {
        write!(out, "<th>Before Present ms</th>")?;
    }
    let columns = [("wait", "Wait"), ("drain", "Drain"), ("dxgi", "DXGI")];
    for (kind, label) in columns {
        if ledger.coverage.counts.contains_key(kind) {
            write!(out, "<th>{label} ms</th>")?;
        }
    }
    writeln!(out, "<th>Evidence against nearby frame</th></tr>")?;
    picks.sort_by_key(|f| std::cmp::Reverse(f.us()));
    for f in &picks {
        write!(
            out,
            "<tr><td><a href='#f{}'>{}</a></td><td>{:.3}</td><td>{:.2}</td><td>{}</td>",
            f.id,
            f.id,
            f.hi as f64 / 1e6,
            ms(f.us()),
            f.timeline.longest().map_or_else(|| "—".into(), |(key, us)| format!("{key} · {:.3} ms", ms(us)))
        )?;
        if before {
            let value = f.before.map_or_else(|| "—".into(), |us| format!("{:.3}", ms(us)));
            write!(out, "<td>{value}</td>")?;
        }
        for (kind, label) in columns {
            if ledger.coverage.counts.contains_key(kind) {
                let span = if kind == "dxgi" { label } else { kind };
                write!(out, "<td>{:.3}</td>", ms(f.part(span)))?;
            }
        }
        writeln!(out, "<td>{}</td></tr>", diagnosis(f, peer(f, rows)))?;
    }
    writeln!(out, "</table>")?;
    if before {
        writeln!(out, "<p>Before Present measures time from the previous return to the Present marker on the same thread. It overlaps other timings. A dash means the marker pair is unavailable.</p>")?;
    }
    writeln!(
        out,
        "<p>Peers are within five seconds, at most 25 ms, with a combined relative difference of at most 50% in observed list, draw and dispatch counts. Uncovered time has no recorded call duration. Nested waits and work on different threads overlap.</p>"
    )?;
    for &f in &picks {
        detail(&mut out, f, peer(f, rows), &ledger.coverage)?;
        handoff(&mut out, f)?;
    }
    recorder_evidence::write(dir, &picks, csv_source, ledger)?;
    writeln!(out, "</main></body></html>")?;
    out.flush()?;
    csv.flush()?;
    spikes.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn present_completion_across_flushes_preserves_exclusive_time() {
        let end = Event { tid: 1, frame: 7, at: 20100, kind: "returned", ..Default::default() };
        let mut items = vec![
            Event { at: 100, frame: 6, ..end },
            Event { at: 2100, kind: "present", ..end },
            Event { at: 2100, kind: "host", ..end },
            Event { at: 10000, kind: "wait", a: 3000, ..end },
            Event { at: 18100, kind: "dxgi", ..end },
            end,
        ];
        let mut stream = Stream::default();
        stream.flush(&mut items, end.at).unwrap();
        let call = Event { at: 20134, kind: "call", a: 18034, b: 3, ..end };
        items.extend([Event { tid: 2, ..call }, Event { frame: 8, ..call }]);
        stream.flush(&mut items, call.at).unwrap();
        assert!(stream.rows[0].longest_call.is_none());
        items.extend([call, Event { at: 40100, frame: 8, ..end }]);
        stream.flush(&mut items, u64::MAX).unwrap();
        let f = &stream.rows[0];
        assert_eq!(f.longest_call.unwrap().a, 18000);
        assert_eq!(f.part("Host before DXGI"), 13000);
        assert_eq!(f.part("wait"), 3000);
        assert_eq!(f.part("unknown"), 2000);
        assert_eq!(f.title.values().sum::<u64>(), f.us());
        assert_eq!(stream.rows[1].part("call"), 34);
    }

    #[test]
    fn timeline_separates_wall_time_from_exclusive_time() {
        let prev = Event { tid: 1, ..Default::default() };
        let ret = Event { at: 57000, ..prev };
        let mut events = [
            Event { at: 1, tid: 2, kind: "execute", ..prev },
            Event { at: 26000, kind: "execute", ..prev },
            Event { at: 31000, kind: "execute", ..prev },
            Event { at: 56000, kind: "present", ..prev },
            Event { at: 56100, kind: "host", ..prev },
            Event { at: 56600, kind: "dxgi", ..prev },
        ];
        let f = measure(prev, ret, &events);
        assert_eq!(f.timeline.phases.iter().map(|x| x.1).sum::<u64>(), f.us());
        assert_eq!(f.timeline.longest_gap, Some((1, 5000)));
        assert_eq!(f.timeline.longest(), Some(("First Execute to Present", 30000)));
        assert_eq!(f.part("unknown"), 56100);
        assert_eq!(f.part("Host before DXGI"), 500);
        events[1].at = 2000;
        let peer = measure(prev, ret, &events);
        assert!(diagnosis(&f, Some(&peer)).contains("No slowdown"));
        let peer = measure(prev, Event { at: 20000, ..ret }, &[
            events[1], Event { at: 19000, kind: "present", ..prev }
        ]);
        assert!(diagnosis(&f, Some(&peer)).contains("Return to first Execute (+24.000 ms)"));
        assert!(peer.timeline.duration("Present to host").is_none());
        assert!(Timeline::from_events(prev, ret, &events[..3], &[]).phases.is_empty());
        assert!(Timeline::from_events(prev, Event { tid: 2, ..ret }, &events, &[]).phases.is_empty());
        events[4].kind = "present";
        assert!(Timeline::from_events(prev, ret, &events, &[]).phases.is_empty());
    }

    #[test]
    fn evidence_clips_wait_across_markers_and_keeps_missing_probes_distinct() {
        let prev = Event { tid: 5, cycles: 100, ..Default::default() };
        let ret = Event { at: 6000, cycles: 500, ..prev };
        let mut events = [
            Event { at: 1000, tid: 7, kind: "quiet", a: 5, ..prev },
            Event { at: 2000, kind: "execute", cycles: 150, ..prev },
            Event { at: 2200, kind: "wait", a: 900, b: 2, c: 258, ..prev },
            Event { at: 2600, kind: "execute", cycles: 220, ..prev },
            Event { at: 3000, kind: "present", a: 0x101, cycles: 300, ..prev },
        ];
        let f = measure(prev, ret, &events);
        let before = &f.timeline.evidence["Return to first Execute"];
        assert_eq!(before.exclusive["wait"], 700);
        assert_eq!(before.cycles, Some(50));
        assert_eq!(before.quiet, 1);
        assert_eq!(f.timeline.probes, Some(1));
        let gap = f.timeline.spacing.as_ref().unwrap();
        assert_eq!(gap.exclusive["wait"], 200);
        assert_eq!(gap.cycles, Some(70));
        assert_eq!(gap.quiet, 0);
        let target = format!("href='frame-{}.html#handle-2'", f.id);
        for (phase, duration) in [(before, "0.700"), (gap, "0.200")] {
            let html = phase.explanation(Some(&f));
            assert!(html.contains(&target));
            assert!(html.contains(&format!("Single-object wait {duration} ms · handle 2</a>")));
            assert!(!phase.explanation(None).contains("href="));
        }
        for (name, us) in &f.timeline.phases {
            assert_eq!(f.timeline.evidence[name].exclusive.values().sum::<u64>(), *us);
        }
        events[4].a = 0x100;
        assert_eq!(measure(prev, ret, &events).timeline.probes, Some(0));
        events[4].a = 0;
        assert_eq!(measure(prev, ret, &events).timeline.probes, None);
    }

    #[test]
    fn nested_wait_is_clipped_and_ambiguous_signals_stay_unknown() {
        let prev = Event {
            tid: 1,
            ..Default::default()
        };
        let ret = Event { at: 50000, ..prev };
        let mut events = vec![
            Event {
                at: 37000,
                tid: 3,
                kind: "eventset",
                a: 9,
                ..prev
            },
            Event {
                at: 38000,
                tid: 2,
                kind: "wait",
                a: 37000,
                b: 9,
                ..prev
            },
            Event {
                at: 39000,
                tid: 2,
                kind: "mip",
                c: 1000,
                ..prev
            },
            Event {
                at: 40000,
                tid: 2,
                kind: "semaphore",
                a: 7,
                ..prev
            },
            Event {
                at: 41000,
                kind: "wait",
                a: 36000,
                b: 7,
                ..prev
            },
            Event {
                at: 41000,
                kind: "site",
                b: 7,
                ..prev
            },
        ];
        let f = measure(prev, ret, &events);
        assert_eq!(f.chain.blocked, 33000);
        assert_eq!(f.chain.mip, 1000);
        assert_eq!(f.chain.downstream.unwrap().tid, 3);
        let mut p = Frame {
            hi: 20000,
            ..Default::default()
        };
        p.title.insert("wait", 10000);
        assert!(diagnosis(&f, Some(&p)).contains("Insufficient"));
        p.chain.matched = 10000;
        assert!(diagnosis(&f, Some(&p)).contains("Signaling threads spent"));
        assert!(diagnosis(&f, None).contains("No nearby"));
        events.insert(0, events[0]);
        assert!(measure(prev, ret, &events).chain.downstream.is_none());
        events.insert(4, events[4]);
        assert_eq!(measure(prev, ret, &events).chain.matched, 0);
    }
    #[test]
    fn wake_needs_a_unique_signal_and_successful_wait() {
        let prev = Event {
            tid: 1,
            ..Default::default()
        };
        let ret = Event { at: 60000, ..prev };
        let job = Event {
            at: 43000,
            tid: 2,
            kind: "mip",
            ..prev
        };
        let signal = Event {
            at: 44000,
            tid: 2,
            kind: "semaphore",
            a: 7,
            b: 0xabc,
            ..prev
        };
        let wait = Event {
            at: 45000,
            kind: "wait",
            a: 40000,
            b: 7,
            ..prev
        };
        let site = Event {
            kind: "site",
            a: 0xdef,
            c: u32::MAX as u64,
            ..wait
        };
        let one = measure(prev, ret, &[job, signal, wait, site]);
        assert_eq!(one.site.unwrap().a, 0xdef);
        assert_eq!(one.wake.unwrap().b, 0xabc);
        assert_eq!(one.previous_job.unwrap().kind, "mip");
        let mut html = Vec::new();
        detail(&mut html, &one, None, &Coverage::default()).unwrap();
        let text = String::from_utf8(html).unwrap();
        assert!(text.contains("0xDEF") && text.contains("0xABC") && text.contains("infinite"));
        let two = measure(prev, ret, &[signal, signal, wait]);
        assert!(two.wake.is_none() && two.candidates == 2);
        for c in [258, 192, u32::MAX as u64] {
            assert!(
                measure(prev, ret, &[signal, Event { c, ..wait }])
                    .wake
                    .is_none()
            );
        }
        for other in [
            Event { a: 8, ..signal },
            Event { tid: 1, ..signal },
            Event { at: 4000, ..signal },
        ] {
            assert!(measure(prev, ret, &[other, wait]).wake.is_none());
        }
    }
    #[test]
    fn overlap_and_present() {
        let prev = Event {
            tid: 1,
            ..Default::default()
        };
        let ret = Event {
            at: 42000,
            frame: 3,
            ..prev
        };
        let f = measure(
            prev,
            ret,
            &[
                Event {
                    at: 22000,
                    tid: 2,
                    kind: "mip",
                    c: 5000,
                    ..prev
                },
                Event {
                    at: 31000,
                    tid: 3,
                    kind: "set",
                    a: 7,
                    ..prev
                },
                Event {
                    at: 32000,
                    kind: "wait",
                    a: 12000,
                    b: 7,
                    ..prev
                },
                Event {
                    at: 41500,
                    kind: "dxgi",
                    a: 30,
                    ..prev
                },
            ],
        );
        assert_eq!(f.part("DXGI"), 500);
        assert_eq!(f.part("pacing"), 30);
        assert_eq!(f.overlap[0].0, 2000);
        assert_eq!(f.wake.unwrap().tid, 3);
        assert_eq!(f.title.values().sum::<u64>(), 42000);
    }
    #[test]
    fn pressure_uses_capture_order_and_never_crosses_the_selected_window() {
        let data = format!(
            "{HEADER}\n1,1,1,0,returned,0,0,0\n100,2,1,0,returned,0,0,0\n\
             80,1,2,0,pressure,42,84,95\n200,3,1,0,returned,0,0,0\n0,0,0,0,complete,4,0,2047"
        );
        let (mut rows, _, _) = collect(data.as_bytes()).unwrap();
        recorder_memory::correlate(&mut rows);
        assert_eq!(rows[0].pressure.len(), 1);
        assert_eq!(rows[1].memory.unwrap().at, 80);
        recorder_memory::correlate(&mut rows[1..]);
        assert!(rows[1].memory.is_none());
    }

    #[test]
    fn check_footer_and_order() {
        let data = format!("{HEADER}\n100,2,1,1,returned,0,0,0\n1,1,1,0,returned,0,0,0\n");
        assert!(collect(data.as_bytes()).is_err());
        for bad in ["2,1", "1,0"] {
            assert!(collect(format!("{data}0,0,0,0,complete,{bad},0").as_bytes()).is_err());
        }
        let (rows, _, _) = collect(format!("{data}0,0,0,0,complete,2,0,2047").as_bytes()).unwrap();
        assert_eq!(rows[0].us(), 99);
    }
    #[test]
    fn zero_duration_peaks_keep_the_recorded_thread() {
        let prev = Event { tid: 7, ..Default::default() };
        let ret = Event { at: 51000, ..prev };
        let lock = Event { at: 23000, tid: 42, kind: "submitlock", ..prev };
        let f = measure(prev, ret, &[lock]);
        assert_eq!(f.peaks["submitlock"], (0, 42));
    }

    #[test]
    fn coverage_is_independent_of_host_and_distinguishes_absence() {
        assert!(METRICS.windows(2).all(|pair| pair[0] < pair[1]));
        let mut c = Coverage::default();
        for key in [
            "stack", "thread", "miplock", "gpu", "retire", "resolve", "heap", "pso", "request",
            "host", "future",
        ] {
            let e = parse(&format!("1,2,3,4,{key},0,0,0")).unwrap();
            c.note(e.kind, key);
        }
        let mut page = Vec::new();
        c.write(&mut page).unwrap();
        let page = String::from_utf8(page).unwrap();
        assert_eq!(c.counts.len(), 10);
        assert_eq!(c.measured("gpu", 0, "missing"), "0");
        assert_eq!(c.measured("relay", 0, "missing"), "missing");
        assert!(page.contains("future (unclassified)"));
        assert!(page.contains("<td>gpu</td><td>1</td>"));
        assert!(page.contains(&format!("Not observed · {} event types", METRICS.len() - 10)));
        let (seen, absent) = page.split_once("Not observed ·").unwrap();
        for &key in METRICS {
            assert_eq!(seen.contains(&format!("<td>{key}</td>")), c.counts.contains_key(key));
            let names = absent.split("</p><p>").nth(1).unwrap().split("</p>").next().unwrap();
            assert_eq!(names.split(", ").any(|name| name == key), !c.counts.contains_key(key));
        }
    }
    #[test]
    fn html_never_accepts_raw_event_names() {
        assert!(parse("1,2,3,4,<script>,0,0,0").is_err());
    }
}
#[cfg(test)]
mod link_tests {
    use super::*;
    #[test]
    fn sparse_report_shows_measured_intervals_without_inventing_zeroes() {
        let data = "us,frame,tid,cycles,kind,a,b,c\n\
                    1,1,3,0,returned,0,0,0\n2,2,3,0,execute,5,0,0\n\
                    40001,2,3,0,present,0,0,0\n40901,2,3,0,dxgi,0,0,0\n\
                    41001,2,3,0,returned,0,0,0\n0,0,0,0,complete,5,0,2097151\n";
        let (rows, foot, ledger) = collect(data.as_bytes()).unwrap();
        let root = recorder_output::reserve(&env::temp_dir(), Path::new("sparse.csv")).unwrap();
        render(&root, &rows, foot, None, &ledger, None).unwrap();
        let page = fs::read_to_string(root.join("index.html")).unwrap();
        let json = fs::read_to_string(root.join("report.json")).unwrap();
        assert!(page.contains("<th>Before Present ms</th><th>DXGI ms</th>"));
        assert!(page.contains("<td>40.000</td><td>0.100</td>"));
        assert!(page.contains("5 lists") && !page.contains("0 draws"));
        assert!(!page.contains("FIFO stages") && !page.contains("<h3>Mip allocations"));
        assert!(!page.contains("<th>Wait ms") && !page.contains("<th>Drain ms"));
        assert!(json.contains(r#""before_present_us":40000"#));
        assert!(json.contains(r#""wait_us":null,"drain_us":null,"dxgi_us":100"#));
        assert!(json.contains(r#""lists":5,"draws":null,"dispatches":null"#));
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn generated_object_links_resolve() {
        let prev = Event {
            tid: 1,
            ..Default::default()
        };
        let ret = Event {
            tid: 1,
            frame: 42,
            at: 50000,
            ..Default::default()
        };
        let events = [
            Event {
                tid: 2,
                kind: "bind",
                at: 18000,
                a: 400,
                b: 0,
                c: 250,
                ..prev
            },
            Event {
                tid: 2,
                kind: "eventset",
                at: 20000,
                a: 8,
                b: 0x125,
                ..prev
            },
            Event {
                kind: "wait",
                at: 20006,
                a: 10000,
                b: 8,
                ..prev
            },
            Event {
                kind: "site",
                at: 20006,
                a: 0x234,
                b: 8,
                ..prev
            },
            Event {
                kind: "drain",
                at: 42000,
                a: 2000,
                b: 7,
                ..prev
            },
        ];
        let mut f = measure(prev, ret, &events);
        f.audit.trace(f.tid, f.lo, f.hi, 0, &events);
        let root = recorder_output::reserve(&env::temp_dir(), Path::new("test.csv")).unwrap();
        let mut ledger = recorder_queue::Ledger::default();
        ledger.note(Event {
            kind: "batch",
            a: 7,
            b: 1,
            c: 2,
            ..ret
        });
        render(&root, &[f], Event { c: 16383, ..ret }, None, &ledger, None).unwrap();
        let pages = [
            "index.html",
            "handoff.html",
            "objects.html",
            "frame-42.html",
        ];
        for path in pages {
            let page = fs::read_to_string(root.join(path)).unwrap();
            if path != "objects.html" {
                assert!(
                    !page.contains("objects.html#"),
                    "Evidence must not route to a glossary entry"
                );
            }
            if path == "index.html" {
                assert!(page.contains("href='report.json'") && page.contains("href='analysis-prompt.md'"));
                assert!(page.contains("frame-42.html#wait-1'>wait</a>"));
                assert!(page.contains("Not observed ·") && page.contains("These channels have no events."));
            }
            for href in page
                .split("href='")
                .skip(1)
                .map(|s| s.split_once('\'').unwrap().0)
            {
                let (name, id) = href.split_once('#').unwrap_or((href, ""));
                let name = if name.is_empty() { path } else { name };
                if matches!(name, "report.json" | "analysis-prompt.md") {
                    assert!(id.is_empty());
                    let body = fs::read_to_string(root.join(name)).unwrap();
                    assert!(body.contains("larp.recorder.v1"));
                    continue;
                }
                assert!(pages.contains(&name), "{href}");
                if !id.is_empty() {
                    let target = fs::read_to_string(root.join(name)).unwrap();
                    assert!(
                        target.contains(&format!("id='{id}'"))
                            || target.contains(&format!("id=\"{id}\"")),
                        "{href}"
                    );
                }
            }
        }
        for path in pages.into_iter().chain(["frames.csv", "spikes.csv", "report.json", "analysis-prompt.md"]) {
            fs::remove_file(root.join(path)).unwrap();
        }
        fs::remove_dir(root).unwrap();
    }
}
