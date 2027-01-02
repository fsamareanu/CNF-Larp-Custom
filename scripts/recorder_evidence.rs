//! Offline, frame-scoped evidence. Keep reused handles and command list addresses
//! in timestamp order. Neither overlap nor a shared address proves ownership.
use super::{Event, Frame, PHASES, Result, ms, parse};
use std::{
    cell::RefCell,
    collections::BTreeSet,
    fs::File,
    io::{BufRead, BufReader, BufWriter, Write},
    path::Path,
};
type Key = (&'static str, u64);
#[derive(Default)]
pub(super) struct Targets(RefCell<BTreeSet<Key>>);

impl Frame {
    pub(super) fn activity(&self, label: &'static str, tid: u64) -> String {
        let kind = match label {
            "descriptor lock wait" => "heaplock",
            "mip lock wait" => "mipsowner",
            "descriptor resolution" => "pick",
            "publication" => "publish",
            "Host before DXGI" => "host",
            "DXGI" | "pacing" => "dxgi",
            "unknown" => return label.into(),
            other => other,
        };
        self.targets.0.borrow_mut().insert((kind, tid));
        format!("<a href='frame-{}.html#{kind}-{tid}'>{label}</a>", self.id)
    }
    pub(super) fn object(&self, kind: &'static str, id: u64) -> String {
        let label = match kind {
            "list" => format!("{id:x}"),
            "pipeline" => format!("0x{id:X}"),
            "stage" => PHASES
                .split_whitespace()
                .nth(id as usize)
                .unwrap_or("Unknown")
                .into(),
            "site" => format!("0x{id:X}"),
            _ => id.to_string(),
        };
        self.object_label(kind, id, &label)
    }

    pub(super) fn object_label(&self, kind: &'static str, id: u64, label: &str) -> String {
        self.targets.0.borrow_mut().insert((kind, id));
        format!("<a href='frame-{}.html#{kind}-{id}'>{label}</a>", self.id)
    }
}

fn matches(e: Event, (kind, id): Key) -> bool {
    match kind {
        "thread" => {
            if matches!(e.kind, "sample" | "quiet" | "quietstack" | "quietstate" | "runready" | "runerror") {
                e.a == id
            } else {
                e.tid == id
            }
        }
        "handle" => match e.kind {
            "wait" | "site" => e.b == id,
            "eventset" | "semaphore" | "mutex" | "set" => e.a == id,
            _ => false,
        },
        "site" => match e.kind {
            "site" => e.a == id,
            "eventset" | "semaphore" | "mutex" => e.b == id,
            "sample" => e.b == id || e.c == id,
            _ => false,
        },
        "list" => match e.kind {
            "closed" | "ticketlist" => e.b == id,
            "rtbatch" | "rtcalls" | "rtpeak" | "rtprep" | "rtinputs" | "rtsize" | "rtrefresh" | "rtfinish" => e.c == id,
            "reset" | "commands" => e.a == id,
            _ => false,
        },
        "ticket" => match e.kind {
            "drain" | "finished" => e.b == id,
            "ticketlist" | "queued" | "batch" | "phase" => e.a == id,
            _ => false,
        },
        _ => false,
    }
}

fn describe(f: &Frame, e: Event) -> String {
    let (a, b, c) = (e.a, e.b, e.c);
    let link = |k, n| f.object(k, n);
    match e.kind {
        "idxhead" | "idxblocks" | "idxkernel" | "idxblockkernel" => super::recorder_packed::detail(e),
        "lockwait" | "lockwake" | "lockfast" => {
            let phase = match e.kind {
                "lockwait" => "contended acquisition",
                "lockwake" => "condition sleep and reacquisition",
                _ => "uncontended acquisition",
            };
            format!(
                "Mutex {} ({}) · {phase} {b} ns · held {c} ns",
                a as u32,
                super::recorder_sync::label(a as u32)
            )
        }
        "runready" => format!("Ready sample for thread {a} · observed span {b} µs · state {c}"),
        "runerror" => format!("Thread {a} · scheduler query failed (0x{b:08x})"),
        "mirrorpeak" => super::mirror_text(e),
        "quiet" => super::quiet_text(f, e),
        "quietstate" => super::state_text(e),
        "quietstack" => {
            let offsets = [b >> 32, b & 0xffff_ffff, c].into_iter()
                .filter(|v| *v != 0).map(|v| format!("0x{v:x}")).collect::<Vec<_>>();
            if offsets.is_empty() {
                "No additional LARP callers recorded".into()
            } else {
                format!("Additional LARP callers · {}", offsets.join(" → "))
            }
        }
        "recycle" => super::recorder_recycle::detail(e),
        "psomake" => format!("Make pending pipeline {b:016x} · {:.3} ms", ms(a)),
        "psowait" => format!("First use of pending pipeline {b:016x} · {:.3} ms", ms(a)),
        "psouse" => super::recorder_binds::use_text(f, e),
        "psoprime" | "psokey" => super::recorder_binds::preparation_text(e),
        "rtbatch" | "rtcalls" | "rtpeak" | "rtprep" | "rtinputs" | "rtsize" | "rtrefresh" | "rtfinish" => format!(
            "{} · title list {}", super::recorder_rt::detail(e), link("list", c)
        ),
        "bindpeak" => super::recorder_binds::explain(f, e),
        "indirect" | "indirectsplit" | "bindprobe" | "dispatchprobe" => super::recorder_binds::probe_text(f, e),
        "bind" => {
            let action = if b == 1 { "Compute" } else { "Graphics" };
            let split = match c {
                1 => "pipeline unchanged".into(),
                n if n >= 2 && n - 2 <= a => format!(
                    "SetPipelineState {:.3} ms · outside this call {:.3} ms",
                    ms(n - 2),
                    ms(a - (n - 2))
                ),
                _ => "pipeline call timing unavailable".into(),
            };
            format!(
                "{action} bind · <strong>{:.3} ms</strong> · {split}<br>Longest section · {}",
                ms(a),
                super::recorder_binds::label(f, e)
            )
        }
        "wait" => format!(
            "Waited {:.3} ms on handle {} · result 0x{c:x}",
            ms(a),
            link("handle", b)
        ),
        "site" => format!(
            "Wait at {} on handle {}",
            link("site", a),
            link("handle", b)
        ),
        "eventset" | "semaphore" | "mutex" => format!(
            "{} signal attempt on handle {} at {} · {c} µs",
            e.kind,
            link("handle", a),
            link("site", b)
        ),
        "reset" => format!("Reset list {}", link("list", a)),
        "closed" => format!("Closed list {} in {a} µs", link("list", b)),
        "commands" => format!(
            "List {} · {b} draws · {c} dispatches counted on this thread",
            link("list", a)
        ),
        "ticketlist" => format!(
            "Submitted list {} · ticket {} · slot {c}",
            link("list", b),
            link("ticket", a)
        ),
        "batch" => format!(
            "Batch ending at ticket {} · {b} tickets · {c} lists",
            link("ticket", a)
        ),
        "queued" => format!("Queued ticket {} · {b} pending", link("ticket", a)),
        "finished" => format!(
            "Through ticket {} · {:.3} ms running · {:.3} ms queued",
            link("ticket", b),
            ms(a),
            ms(c)
        ),
        "phase" => format!(
            "Ticket {} · {} · {:.3} ms",
            link("ticket", a),
            PHASES
                .split_whitespace()
                .nth(b as usize)
                .unwrap_or("Unknown stage"),
            c as f64 / 1e6
        ),
        "drain" => format!(
            "Waited {:.3} ms through ticket {}",
            ms(a),
            link("ticket", b)
        ),
        "sample" => format!(
            "CPU sample · module {} + 0x{:x} · caller 0x{c:x}",
            b >> 32,
            b as u32
        ),
        "dxgi" => format!(
            "Pacing {:.3} ms · {:.3} ms from DXGI marker to Present return",
            ms(a),
            ms(f.hi - e.at)
        ),
        "mip" if b != 0 => format!("{a} bytes · {:.3} ms · {b} thread cycles", ms(c)),
        "mip" => format!("{a} bytes · {:.3} ms", ms(c)),
        "mipfresh" | "mipreuse" | "mipbusy" => {
            let path = super::recorder_mips::path(e.kind).unwrap();
            format!("{a} bytes · lookup {b} ns · {path} {c} ns")
        }
        "texalias" | "texcommit" | "texpiece" => super::recorder_textures::describe(e),
        "jobgate" => format!("Batch {a}, part {b}: eligible to start {c} µs"),
        "jobentry" => format!("Batch {a}, part {b}: worker entry to start {c} µs"),
        "jobrun" => format!("Batch {a}, part {b}: execution {c} µs"),
        kind if super::recorder_jobs::queue_label(kind).is_some() => {
            let label = super::recorder_jobs::queue_label(kind).unwrap();
            format!("Batch {a}, part {b}: {label} {}", super::recorder_jobs::value(kind, c))
        }
        "mipjob" => format!("Residency job: drops {a} ns · loads {b} ns · publication {c} ns"),
        "mipreg" => format!("Mip lock {a} ns · registration {b} ns · cleanup {c} ns"),
        "mipissue" => format!("File lookup {a} ns · synchronous read call {b} ns · {c} bytes"),
        "heaplock" | "mipsowner" | "publish" | "storage" | "unpack" | "read" | "landing"
        | "compile" | "blob" | "submitlock" | "sleep" | "call" | "cap" | "reflex" => {
            format!("{} · {:.3} ms", e.kind, ms(a))
        }
        "pick" => format!("Descriptor resolution · {:.3} ms", ms(b)),
        "returned" => "Present returned".into(),
        "present" => "Entered presentation".into(),
        "execpart" => format!("{} · {:.3} ms at depth {c}", super::recorder_submission::label(b), ms(a)),
        "relay" => format!("Relay wait · {} ({b}) · {:.3} ms", super::recorder_submission::reason(b), ms(a)),
        "execute" => format!("Executed {a} lists"),
        _ => format!("{} · raw fields {a}, {b}, {c}", e.kind),
    }
}

fn page(
    dir: &Path,
    f: &Frame,
    events: &mut [Event],
    ledger: &super::recorder_queue::Ledger,
) -> Result<()> {
    events.sort_by_key(|e| e.at);
    let mut w = BufWriter::new(File::create_new(dir.join(format!("frame-{}.html", f.id)))?);
    writeln!(
        w,
        "{}<div class=timeline><h1>Frame {} · {:.3} ms</h1>",
        include_str!("recorder_header.html"),
        f.id,
        ms(f.us())
    )?;
    super::recorder_jobs::show(&mut w, f)?;
    super::recorder_packed::show(&mut w, f)?;
    super::recorder_sync::show(&mut w, f)?;
    let mut seen = BTreeSet::new();
    // Follow generated links until every referenced ID has a destination.
    // Index once per frame instead of searching the event stream for each ID.
    let mut index = std::collections::BTreeMap::<Key, Vec<usize>>::new();
    for (i, &e) in events.iter().enumerate() {
        index.entry((e.kind, e.tid)).or_default().push(i);
        if matches!(e.kind, "psouse" | "psoprime" | "psokey" | "bindpeak" | "bindprobe" | "dispatchprobe" | "indirect" | "indirectsplit") {
            index.entry(("pipeline", e.c)).or_default().push(i);
        }
        if e.kind == "phase" {
            index.entry(("stage", e.b)).or_default().push(i);
        }
        if matches!(e.kind, "mip" | "mipfresh" | "mipreuse" | "mipbusy") {
            index.entry(("size", e.a)).or_default().push(i);
        }
        for kind in ["thread", "list", "ticket", "site", "handle"] {
            let mut values = [e.tid, e.a, e.b, e.c];
            values.sort_unstable();
            for &id in values
                .iter()
                .enumerate()
                .filter_map(|(i, v)| (i == 0 || values[i - 1] != *v).then_some(v))
            {
                if matches(e, (kind, id)) {
                    index.entry((kind, id)).or_default().push(i);
                }
            }
        }
    }
    loop {
        let next = { f.targets.0.borrow_mut().pop_first() };
        let Some(key @ (kind, id)) = next else { break };
        if !seen.insert(key) {
            continue;
        }
        let ids = index.get(&key).map(Vec::as_slice).unwrap_or_default();
        let label = match kind {
            "thread" => format!("Thread {id}"),
            "pipeline" => format!("Pipeline 0x{id:X} · longest sections of slow binds"),
            "list" => format!("Command list 0x{id:X}"),
            "site" => format!("Call site 0x{id:X}"),
            "ticket" => format!("Submission ticket {id}"),
            "handle" => format!("Handle {id}"),
            "stage" => format!(
                "Submission stage · {}",
                PHASES
                    .split_whitespace()
                    .nth(id as usize)
                    .unwrap_or("Unknown")
            ),
            "size" => format!("Mip allocations · {id} bytes"),
            _ => format!("{kind} · thread {id}"),
        };
        writeln!(
            w,
            "<article id='{kind}-{id}'><a href='index.html#f{}'>← Frame {}</a><h2>{label}</h2><p>Frame {} · {:.3} ms · {} matching records</p>",
            f.id,
            f.id,
            f.id,
            ms(f.us()),
            ids.len()
        )?;
        if kind == "wait" {
            if id == f.tid {
                writeln!(
                    w,
                    "<p>Present thread · <strong>{:.3} ms</strong> of exclusive wait time in this frame. Calls below show full durations and may begin before the frame.</p>",
                    ms(f.part("wait"))
                )?;
            }
            f.audit.related(&mut w, f, "wait", id)?;
        }
        if kind == "thread" {
            let rows = || ids.iter().map(|&i| events[i]);
            let closes = rows().filter(|e| e.kind == "closed").count();
            let waits = rows().filter(|e| e.kind == "wait").count();
            let role = if id == f.tid {
                "Presented this frame"
            } else if closes > 0 {
                "Recorded graphics or compute commands"
            } else if rows().any(|e| e.kind == "finished") {
                "Processed submission batches"
            } else {
                "Observed thread"
            };
            writeln!(
                w,
                "<p>{role} · List closes {closes} · Recorded waits {waits}</p>"
            )?;
            if let Some(&row) = ids
                .iter()
                .filter(|&&i| events[i].kind == "bind")
                .max_by_key(|&&i| events[i].a)
            {
                let e = events[row];
                let begin = e.at.saturating_sub(e.a);
                writeln!(
                    w,
                    "<p>Longest recorded bind · {}<br>Ended at +{:.3} ms. <a href='#event-thread-{id}-{}'>Jump to the timeline row</a></p>",
                    describe(f, e),
                    ms(e.at - f.lo),
                    row
                )?;

                let reset = rows()
                    .filter(|r| r.at <= begin && matches!(r.kind, "reset" | "closed"))
                    .last();
                let close = rows().find(|r| r.at >= e.at && matches!(r.kind, "reset" | "closed"));
                if let (Some(a), Some(b)) = (reset, close)
                    && a.kind == "reset"
                    && b.kind == "closed"
                    && a.a == b.b
                {
                    writeln!(
                        w,
                        "<p>Between reset and close of list {} on this thread (+{:.3} to +{:.3} ms). This is a timing match.</p>",
                        f.object("list", a.a),
                        ms(a.at - f.lo),
                        ms(b.at - f.lo)
                    )?;
                }
            }
        }
        if kind == "thread" || kind == "handle" || kind == "site" {
            f.audit.related(&mut w, f, kind, id)?;
        }
        if kind == "ticket" {
            ledger.summary(&mut w, f, id)?;
        }
        if ids.is_empty() {
            writeln!(
                w,
                "<p>No value recorded for this metric. No direct events in this interval. The reference may cross a frame boundary or be outside the enabled groups.</p>"
            )?;
        } else {
            writeln!(
                w,
                "<p>Times from frame start. Durations can start earlier. Signals use call entry. Shared IDs and timing alone do not prove a dependency.</p><table><tr><th>Time (ms)</th><th>Thread</th><th>Recorded activity</th></tr>"
            )?;
            for &i in ids {
                let e = events[i];
                let tid = if matches!(e.kind, "sample" | "quiet" | "quietstack" | "quietstate" | "runready" | "runerror") { e.a } else { e.tid };
                let who = if kind == "thread" {
                    tid.to_string()
                } else {
                    f.object("thread", tid)
                };
                writeln!(
                    w,
                    "<tr id='event-{kind}-{id}-{i}'><td>{:.3}</td><td>{who}</td><td style='text-align:left'>{}</td></tr>",
                    ms(e.at - f.lo),
                    describe(f, e)
                )?;
            }
            writeln!(w, "</table>")?;
        }
        writeln!(w, "</article>")?;
    }
    writeln!(w, "</div></main></body></html>")?;
    w.flush()?;
    Ok(())
}

// Only materialize requested frame windows. The CSV is in producer order.
pub(super) fn write(
    dir: &Path,
    picks: &[&Frame],
    csv: Option<&Path>,
    ledger: &super::recorder_queue::Ledger,
) -> Result<()> {
    // The overview ranks by duration. Read the selected windows in time order
    // instead, reusing the capture reader's half-second reorder bound.
    let mut order = picks.to_vec();
    order.sort_by_key(|f| f.hi);
    let mut frames = order.into_iter().peekable();
    let mut events = Vec::new();
    let mut pending = Vec::new();
    let mut latest = 0;
    let mut since_flush = 0;
    if let Some(path) = csv {
        for line in BufReader::with_capacity(1 << 20, File::open(path)?)
            .lines()
            .skip(1)
        {
            let e = parse(&line?)?;
            if matches!(e.kind, "other" | "complete") {
                continue;
            }
            latest = latest.max(e.at);
            pending.push(e);
            since_flush += 1;
            if since_flush < 32768 || latest < 500000 {
                continue;
            }
            since_flush = 0;
            pending.sort_by_key(|e| e.at);
            let end = pending.partition_point(|e| e.at <= latest - 500000);
            if end == 0 {
                continue;
            }
            for row in pending.drain(..end) {
                while let Some(&f) = frames.peek() {
                    if row.at <= f.hi {
                        if row.at > f.lo {
                            events.push(row);
                        }
                        break;
                    }
                    page(dir, f, &mut events, ledger)?;
                    events.clear();
                    frames.next();
                }
            }
        }
    }
    pending.sort_by_key(|e| e.at);
    let mut rest = pending.into_iter().peekable();
    for f in frames {
        while let Some(e) = rest.next_if(|e| e.at <= f.hi) {
            if e.at > f.lo {
                events.push(e);
            }
        }
        page(dir, f, &mut events, ledger)?;
        events.clear();
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn quiet_state_requires_an_unambiguous_thread_and_clock_match() {
        let mut f = Frame::default();
        let sample = Event { kind: "quiet", at: 101, tid: 4, a: 9, ..Default::default() };
        let state = Event { kind: "quietstate", b: 5, c: 12, ..sample };
        f.quiet_states.extend([Event { at: 100, ..state }, Event { a: 8, ..state }]);
        assert!(super::super::quiet_state(&f, sample).is_none());
        f.quiet_states.push(state);
        assert!(super::super::quiet_text(&f, sample).contains("wait reason 12"));
        f.quiet_states.push(state);
        assert!(super::super::quiet_state(&f, sample).is_none());
    }

    #[test]
    fn quiet_samples_belong_to_the_observed_thread() {
        for kind in ["quiet", "quietstack"] {
            let e = super::super::parse(&format!("19000,2,99,0,{kind},42,4294967303,0")).unwrap();
            assert_eq!(e.kind, kind);
            assert!(matches(e, ("thread", 42)));
            assert!(!matches(e, ("thread", 99)));
            if kind == "quiet" {
                let text = super::super::quiet_text(&Frame::default(), e);
                assert!(text.contains("module 1 + 0x7") && text.contains("no recorded caller"));
            }
        }
    }

    #[test]
    fn packed_totals_link_to_the_worker_on_the_frame_page() {
        let root = super::super::recorder_output::reserve(&std::env::temp_dir(), std::path::Path::new("reads.csv")).unwrap();
        let event = super::super::parse("4000,2,88,1,idxhead,4000000,2100000,3").unwrap();
        let f = Frame { id: 2, lo: 0, hi: 45000, packed: vec![event], ..Default::default() };
        page(&root, &f, &mut [event], &Default::default()).unwrap();
        let page = std::fs::read_to_string(root.join("frame-2.html")).unwrap();
        assert!(page.contains("Packed index reads") && page.contains("one call dominates"));
        assert!(page.contains("id='thread-88'") && page.contains("2.100 ms"));
        std::fs::remove_file(root.join("frame-2.html")).unwrap();
        std::fs::remove_dir(root).unwrap();
    }

    #[test]
    fn reused_list_and_worker_are_scoped_to_selected_frame() {
        let root = super::super::recorder_output::reserve(&std::env::temp_dir(), std::path::Path::new("test.csv")).unwrap();
        let csv = root.join("events.csv");
        std::fs::write(&csv,format!("{}\n41000,2,7,1,closed,3,255,0\n40500,2,7,2,bind,250,1,3\n42000,2,9,3,ticketlist,55,255,4\n1000,1,8,1,reset,255,0,0\n",super::super::HEADER)).unwrap();
        let early = Frame {
            id: 1,
            lo: 0,
            hi: 40000,
            ..Default::default()
        };
        let late = Frame {
            id: 2,
            lo: 40000,
            hi: 100000,
            ..Default::default()
        };
        early.object("list", 255);
        late.object("thread", 7);
        write(&root, &[&late, &early], Some(&csv), &Default::default()).unwrap();
        let html = std::fs::read_to_string(root.join("frame-2.html")).unwrap();
        assert!(html.contains("Compute bind") && html.contains("0.249 ms"));
        assert!(html.find("Compute bind").unwrap() < html.rfind("Closed list").unwrap());
        assert!(html.contains("id='list-255'") && html.contains("id='ticket-55'"));
        assert!(!html.contains("Reset list"));
        assert!(
            std::fs::read_to_string(root.join("frame-1.html"))
                .unwrap()
                .contains("Reset list")
        );
        for name in ["frame-1.html", "frame-2.html", "events.csv"] {
            std::fs::remove_file(root.join(name)).unwrap();
        }
        std::fs::remove_dir(root).unwrap();
    }
}
