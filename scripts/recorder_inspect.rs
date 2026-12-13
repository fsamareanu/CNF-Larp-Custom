//! Offline diagnostics. Compile with rustc --edition 2024 -O scripts/recorder_inspect.rs.
//! Input may be a capture CSV, its directory or the matching merged play.log.
use std::{
    collections::BTreeMap,
    env,
    fs::{self, File},
    io::{self, BufRead, BufReader, BufWriter, Write},
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const HEADER: &str = "us,frame,tid,cycles,kind,a,b,c";
const SLOW: u64 = 35_000;
const PHASES: &str = "Lock Plan Blocked Sweep Begin AskOnce Steps Preludes Flush Snapshots PiecesSend TextureSend SmallSend CardBefore Execute After Sync Queue Join Most Land Release Present Signal Wait FrameWait TexMips TexDrain TexDue TexLinger SmallTake SmallTiles SmallCopies SmallPaint SmallScatter SmallRest TakeOwned TakeHeap MipsTrim MipsRemake";
const GROUPS: &str = "cpu scheduler locks submission gpu recording memory descriptors shaders storage presentation wakes";
fn ms(us: u64) -> f64 {
    us as f64 / 1000.0
}

#[derive(Clone, Copy, Default)]
struct Event {
    at: u64,
    frame: u64,
    tid: u64,
    kind: &'static str,
    a: u64,
    b: u64,
    c: u64,
}

// Never insert strings supplied by the capture into the HTML.
fn known(k: &str) -> &'static str {
    match k {
        "returned" => "returned",
        "present" => "present",
        "dxgi" => "dxgi",
        "reflex" => "reflex",
        "cap" => "cap",
        "wait" => "wait",
        "site" => "site",
        "eventset" => "eventset",
        "semaphore" => "semaphore",
        "mutex" => "mutex",
        "call" => "call",
        "sleep" => "sleep",
        "drain" => "drain",
        "relay" => "relay",
        "finished" => "finished",
        "phase" => "phase",
        "execute" => "execute",
        "mip" => "mip",
        "ready" => "ready",
        "mipsowner" => "mipsowner",
        "heaplock" => "heaplock",
        "pick" => "pick",
        "publish" => "publish",
        "submitlock" => "submitlock",
        "bind" => "bind",
        "storage" => "storage",
        "read" => "read",
        "unpack" => "unpack",
        "landing" => "landing",
        "compile" => "compile",
        "blob" => "blob",
        "sample" => "sample",
        "commands" => "commands",
        "pressure" => "pressure",
        "signal" => "signal",
        "reach" => "reach",
        "set" => "set",
        "ask" => "ask",
        "complete" => "complete",
        _ => "other",
    }
}
fn parse(s: &str) -> Result<Event> {
    let mut it = s.split(',');
    let mut field = || it.next().ok_or("missing CSV field");
    let at = field()?.parse()?;
    let frame = field()?.parse()?;
    let tid = field()?.parse()?;
    let _cycles = field()?.parse::<u64>()?;
    let k = field()?;
    if k.is_empty() || !k.bytes().all(|x| x.is_ascii_lowercase()) {
        return Err("invalid event name".into());
    }
    let e = Event {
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
struct Frame {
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
                | "bind" | "compile" | "blob" => {
                    spans.push((e.at.saturating_sub(e.a), e.at, e.kind));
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
        let peak = f.peaks.entry(key).or_default();
        if d > peak.0 {
            *peak = (d, e.tid)
        }
    }
    f.title = partition(prev.at, ret.at, &spans);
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
    f
}

// Keep a bounded half-second reorder window for concurrent writers.
#[derive(Default)]
struct Stream {
    prev: Option<Event>,
    last: u64,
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
                    self.rows.push(measure(p, e, &self.current));
                }
                self.current.clear();
            } else if self.prev.is_some() && e.kind != "other" {
                if self.current.len() >= 1_000_000 {
                    return Err("too many events without a Present return".into());
                }
                self.current.push(e);
            }
        }
        Ok(())
    }
}
fn collect(input: impl BufRead) -> Result<(Vec<Frame>, Event)> {
    let mut lines = input.lines();
    if lines.next().transpose()?.as_deref() != Some(HEADER) {
        return Err("unexpected CSV header".into());
    }
    let mut stream = Stream::default();
    let mut items = Vec::new();
    let (mut footer, mut count, mut max) = (None, 0, 0);
    for line in lines {
        if footer.is_some() {
            return Err("trailing data after footer".into());
        }
        let e = parse(&line?).map_err(|err| format!("line {}: {err}", count + 2))?;
        if e.kind == "complete" {
            footer = Some(e);
            continue;
        }
        count += 1;
        max = max.max(e.at);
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
    Ok((stream.rows, footer))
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
fn fresh(dir: &Path) -> io::Result<PathBuf> {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    for i in 0..1024 {
        let p = dir.join(format!("analysis-{stamp}-{i:03}"));
        match fs::create_dir(&p) {
            Ok(()) => return Ok(p),
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(e),
        }
    }
    Err(io::Error::from(io::ErrorKind::AlreadyExists))
}
fn peer<'a>(x: &Frame, rows: &'a [Frame]) -> Option<&'a Frame> {
    rows.iter()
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
    let mut focus = None;
    let mut skip = 3000u64;
    let mut end = u64::MAX;
    while let Some(arg) = args.next() {
        match arg.to_str() {
            Some("--frame") => {
                focus = Some(
                    args.next()
                        .ok_or("expected frame number")?
                        .to_string_lossy()
                        .parse::<u64>()?,
                )
            }
            Some("--skip-ms") => {
                skip = args
                    .next()
                    .ok_or("expected skip time")?
                    .to_string_lossy()
                    .parse()?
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
                    "recorder-inspect [CSV|directory|play.log] [--skip-ms 3000] [--end-ms 140000] [--frame ID]"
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
    let (all, footer) = collect(BufReader::with_capacity(1 << 20, File::open(&csv)?))?;
    let start = skip.checked_mul(1000).ok_or("skip too large")?;
    let rows = &all[all.partition_point(|f| f.lo < start)..];
    let rows = &rows[..rows.partition_point(|f| f.hi <= end.saturating_mul(1000))];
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
    let dir = fresh(csv.parent().ok_or("missing parent")?)?;
    if let Some(f) = selected {
        context(&csv, &dir, f)?;
    }
    render(&dir, rows, footer, focus)?;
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
fn lead(f: &Frame) -> String {
    let (k, d) = ranked(f)[0];
    let tip = match k {
        "wait" => {
            "Check the handle and overlapping workers. A matching signal is needed to establish the dependency."
        }
        "drain" => "Check FIFO job runtime and queue delay. Compare stages with the nearby frame.",
        "DXGI" => "Check presentation backpressure and GPU queue progress.",
        "unknown" => {
            "No measured title span covers this gap. Check CPU samples and which groups were enabled."
        }
        "pacing" | "cap" | "reflex" => {
            "Check the pacing policy and synchronization before Present."
        }
        _ => "Compare with the nearby frame and inspect the corresponding call.",
    };
    format!("{k} occupied {:.2} ms of the interval. {tip}", ms(d))
}
fn detail(out: &mut impl Write, f: &Frame, peer: Option<&Frame>) -> io::Result<()> {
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
        "<p>At {:.3} s · Present thread {} · {} lists · {} draws · {} dispatches</p>",
        f.hi as f64 / 1e6,
        f.tid,
        f.lists,
        f.draws,
        f.dispatches
    )?;
    if let Some(p) = peer {
        writeln!(
            out,
            "<p>Nearby comparison · frame {} took {:.2} ms with {} lists, {} draws and {} dispatches.</p>",
            p.id,
            ms(p.us()),
            p.lists,
            p.draws,
            p.dispatches
        )?;
    } else {
        writeln!(
            out,
            "<p>No comparable healthy interval within five seconds.</p>"
        )?
    }
    writeln!(
        out,
        "<div class='grid'><section><h3>Present thread · exclusive ms</h3><table><tr><th>Activity</th><th>Frame</th><th>Peer</th></tr>"
    )?;
    for (k, n) in ranked(f) {
        let refval = peer.map_or_else(|| "—".into(), |p| format!("{:.2}", ms(p.part(k))));
        writeln!(
            out,
            "<tr><td>{k}</td><td>{:.2}</td><td>{refval}</td></tr>",
            ms(n)
        )?;
    }
    writeln!(
        out,
        "</table></section><section><h3>Longest handle wait</h3>"
    )?;
    if let Some(w) = f.wait {
        writeln!(
            out,
            "<p>Thread {} · handle {} · {:.2} ms · result 0x{:X}</p>",
            w.tid,
            w.b,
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
                "<p>Wait caller +0x{:X} · timeout {timeout} · alertable {}</p>",
                site.a,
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
                "<p>Candidate {} on thread {} began {:.3} ms before return. Handle match only.</p>",
                s.kind,
                s.tid,
                ms(w.at - s.at)
            )?;
            if s.kind != "set" {
                writeln!(
                    out,
                    "<p>Signal caller +0x{:X} · call duration {:.3} ms</p>",
                    s.b,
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
                "<p>No matching signal observed. Wake source unknown.</p>"
            )?
        }
        if let Some(&(n, t, k, _)) = f.overlap.first() {
            writeln!(
                out,
                "<p class='hint'>The longest overlap was {k} on thread {t} at {:.2} ms. Compare the busiest thread for each activity below. Concurrent work alone cannot establish causation.</p>",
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
                    "<tr><td>{tid} / {key}</td><td>{calls}</td><td>{:.2}</td></tr>",
                    ms(*us)
                )?
            }
            writeln!(out, "</table>")?;
        }
    } else {
        writeln!(out, "<p>No handle wait observed.</p>")?
    }
    writeln!(
        out,
        "</section></div><details><summary>Submission, memory and CPU evidence</summary><div class='grid'><section><h3>FIFO stages · worker ms</h3>"
    )?;
    let mut stages: Vec<_> = f.stages.iter().collect();
    stages.sort_by_key(|x| std::cmp::Reverse(*x.1));
    for (k, n) in stages.into_iter().take(8) {
        writeln!(out, "<div>{k} · {:.3}</div>", *n as f64 / 1e6)?
    }
    if let Some(e) = f.jobs.iter().max_by_key(|e| e.a) {
        writeln!(
            out,
            "<p>Longest job · ticket {} on thread {} ran {:.2} ms after {:.2} ms queued.</p>",
            e.b,
            e.tid,
            ms(e.a),
            ms(e.c)
        )?;
    }
    writeln!(out, "<h3>Longest observed calls</h3>")?;
    for (k, (n, tid)) in &f.peaks {
        writeln!(out, "<div>{k} · {:.3} ms · thread {tid}</div>", ms(*n))?
    }
    let (mut total, mut bytes, mut time) = (0, 0u128, 0);
    for (&size, &(n, us)) in &f.sizes {
        total += n;
        bytes += size as u128 * n as u128;
        time += us
    }
    writeln!(
        out,
        "</section><section><h3>Mip allocations</h3><p>{total} requests · {:.2} MiB · {:.2} worker ms · {} ready hits</p>",
        bytes as f64 / 1048576.,
        ms(time),
        f.ready
    )?;
    let mut sizes: Vec<_> = f.sizes.iter().collect();
    sizes.sort_by_key(|x| std::cmp::Reverse(x.1.1));
    for (size, (n, us)) in sizes.into_iter().take(8) {
        writeln!(out, "<div>{size} B × {n} · {:.2} ms</div>", ms(*us))?
    }
    writeln!(
        out,
        "<h3>CPU samples</h3><p>Thread · module + offset · first caller · hits</p>"
    )?;
    let mut samples: Vec<_> = f.samples.iter().collect();
    samples.sort_by_key(|x| std::cmp::Reverse(*x.1));
    for ((tid, loc, caller), n) in samples.into_iter().take(8) {
        writeln!(
            out,
            "<div>{tid} · {}+0x{:x} · 0x{caller:x} · {n}</div>",
            loc >> 32,
            *loc as u32
        )?
    }
    writeln!(out, "</section></div></details></article>")
}

fn render(dir: &Path, rows: &[Frame], foot: Event, focus: Option<u64>) -> Result<()> {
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
            "Longest concurrent activity: {k} on {t}, {:.2} ms overlap. Verify wake dependency.",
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
        "{}<h1>Frame pacing</h1><p>{summary}</p><strong>{counts}</strong><p>{:.2}–{:.2} seconds from capture start · {} events · zero drops</p><p>Groups · {groups}</p>",
        include_str!("recorder_header.html"),
        first as f64 / 1e6,
        last as f64 / 1e6,
        foot.a
    )?;
    writeln!(
        out,
        "<p>Intervals between Present returns. Select a highlighted point or a frame number. Missing groups limit attribution. Worker times overlap and must not be summed.</p>"
    )?;
    if let (Some(site), Some(signal)) = (worst.site, worst.wake) {
        if matches!(signal.kind, "semaphore" | "mutex" | "eventset") {
            writeln!(
                out,
                "<h2>Worst frame handoff on other frames</h2><p>Longest wait at +0x{:X} with one candidate {} from +0x{:X} on thread {}. Compare frequency and duration before inferring a cause.</p>",
                site.a, signal.kind, signal.b, signal.tid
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
            "{},{:.6},{:.3},{},{:.3},{:.3},{:.3},{:.3},{},{},{},{}",
            f.id,
            f.hi as f64 / 1e6,
            ms(f.us()),
            f.tid,
            ms(f.part("wait")),
            ms(f.part("drain")),
            ms(f.part("DXGI")),
            ms(f.part("unknown")),
            f.lists,
            f.draws,
            f.dispatches,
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
        "</svg><p>{pairs} consecutive pairs exceeded 90 ms. The table includes slow frames, pair endings and the selected frame.</p><table><tr><th>Frame</th><th>Seconds</th><th>Total ms</th><th>Largest span</th><th>Wait ms</th><th>Drain ms</th><th>DXGI ms</th></tr>"
    )?;
    picks.sort_by_key(|f| std::cmp::Reverse(f.us()));
    for f in &picks {
        writeln!(
            out,
            "<tr><td><a href='#f{}'>{}</a></td><td>{:.3}</td><td>{:.2}</td><td>{}</td><td>{:.2}</td><td>{:.2}</td><td>{:.2}</td></tr>",
            f.id,
            f.id,
            f.hi as f64 / 1e6,
            ms(f.us()),
            ranked(f)[0].0,
            ms(f.part("wait")),
            ms(f.part("drain")),
            ms(f.part("DXGI"))
        )?;
    }
    writeln!(
        out,
        "</table><p>Peers are within five seconds, at most 25 ms, with a combined relative difference of at most 50% in list, draw and dispatch counts. Zero counters may mean the group was disabled. Unknown time includes unmeasured work or descheduling.</p>"
    )?;
    for f in picks {
        detail(&mut out, f, peer(f, rows))?
    }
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
        detail(&mut html, &one, None).unwrap();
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
    fn check_footer_and_order() {
        let data = format!("{HEADER}\n100,2,1,1,returned,0,0,0\n1,1,1,0,returned,0,0,0\n");
        assert!(collect(data.as_bytes()).is_err());
        for bad in ["2,1", "1,0"] {
            assert!(collect(format!("{data}0,0,0,0,complete,{bad},0").as_bytes()).is_err());
        }
        let (rows, _) = collect(format!("{data}0,0,0,0,complete,2,0,2047").as_bytes()).unwrap();
        assert_eq!(rows[0].us(), 99);
    }
    #[test]
    fn html_never_accepts_raw_event_names() {
        assert!(parse("1,2,3,4,<script>,0,0,0").is_err());
    }
}
