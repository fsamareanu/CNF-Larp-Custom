//! Aggregate by completing thread and stage. Adjacent markers need not be a pair.
use super::{Event, Frame};
use std::collections::BTreeMap;
use std::io::{self, Write};

#[derive(Default)]
struct Stat {
    count: u64,
    sum: u64,
    peak: u64,
}

#[derive(Default)]
pub(super) struct Steps(BTreeMap<(u64, &'static str), Stat>);

pub(super) fn path(kind: &str) -> Option<&'static str> {
    match kind {
        "mipfresh" => Some("Fresh zeroed allocation after miss"),
        "mipbusy" => Some("Fresh zeroed allocation after unavailable lock"),
        "mipreuse" => Some("Clear reused prefix"),
        _ => None,
    }
}

impl Steps {
    pub(super) fn add(&mut self, e: Event) {
        let mut push = |stage, ns| {
            let row = self.0.entry((e.tid, stage)).or_default();
            row.count += 1;
            row.sum = row.sum.saturating_add(ns);
            row.peak = row.peak.max(ns);
        };
        match e.kind {
            "mipjob" => {
                push("Job drops and setup", e.a);
                push("Job loads including reads", e.b);
                push("Job publication", e.c);
            }
            "mipreg" => {
                push("Mip lock acquisition", e.a);
                push("Buffer registration", e.b);
                push("Unlock and deferred work", e.c);
            }
            "mipissue" => {
                push("File lookup", e.a);
                push("Synchronous read call", e.b);
            }
            kind => {
                if let Some(label) = path(kind) {
                    push("Read pool lookup", e.b);
                    push(label, e.c);
                }
            }
        }
    }
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    if f.mip_steps.0.is_empty() {
        return Ok(());
    }
    write!(out, "<h3>Mip read requests</h3><p>Wall time by completion marker. Threads may overlap. Read calls exclude later storage completion. Job loads include nested requests. A completed job may span several frames. Lookup and clear or allocation are parts of the mip total. Cycles indicate work, not time spent waiting.</p><table><tr><th>Thread</th><th>Stage</th><th>Calls</th><th>Total ms</th><th>Peak ms</th></tr>")?;
    for (&(tid, stage), row) in &f.mip_steps.0 {
        write!(out, "<tr><td>{}</td><td>{stage}</td><td>{}</td><td>{:.4}</td><td>{:.4}</td></tr>",
            f.object("thread", tid), row.count, row.sum as f64 / 1e6, row.peak as f64 / 1e6)?;
    }
    write!(out, "</table>")
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, r#","mip_read_steps":["#)?;
    for (i, (&(tid, stage), row)) in f.mip_steps.0.iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        write!(out, r#"{{"thread":{tid},"stage":"{stage}","calls":{},"total_ns":{},"peak_ns":{}}}"#,
            row.count, row.sum, row.peak)?;
    }
    write!(out, "]")
}

#[test]
fn acquisition_paths_use_nanoseconds_and_do_not_duplicate_legacy_totals() {
    let mut f = Frame::default();
    for kind in ["mip", "mipfresh", "mipbusy", "mipreuse"] {
        f.mip_steps.add(Event { tid: 7, kind, a: 4096, b: 300, c: 4200, ..Event::default() });
    }
    let lookup = &f.mip_steps.0[&(7, "Read pool lookup")];
    assert_eq!((lookup.count, lookup.sum), (3, 900));
    let mut html = Vec::new();
    let mut data = Vec::new();
    show(&mut html, &f).unwrap();
    json(&mut data, &f).unwrap();
    for kind in ["mipfresh", "mipbusy", "mipreuse"] {
        let label = path(kind).unwrap();
        assert!(String::from_utf8_lossy(&html).contains(label));
        assert!(String::from_utf8_lossy(&data).contains(label));
        assert_eq!(f.mip_steps.0[&(7, label)].peak, 4200);
    }
}

#[test]
fn mip_steps_keep_threads_separate_and_do_not_invent_missing_stages() {
    let mut frame = Frame::default();
    let mut html = Vec::new();
    show(&mut html, &frame).unwrap();
    assert!(html.is_empty());
    for tid in [4, 4, 7] {
        frame.mip_steps.add(Event { tid, kind: "mipissue", a: 1, b: 123400, c: 65536, ..Event::default() });
    }
    show(&mut html, &frame).unwrap();
    let text = String::from_utf8(html).unwrap();
    assert!(text.contains("0.2468") && !text.contains("Buffer registration"));
    frame.mip_steps.add(Event { tid: 4, kind: "mipreg", a: 1, b: 2, c: 3, ..Event::default() });
    let mut data = Vec::new();
    json(&mut data, &frame).unwrap();
    let text = String::from_utf8(data).unwrap();
    assert!(text.contains(r#""calls":2,"total_ns":246800,"peak_ns":123400"#));
    assert!(text.contains(r#""stage":"Buffer registration","calls":1,"total_ns":2"#));
    assert_eq!(frame.mip_steps.0.len(), 7);
    frame.mip_steps.add(Event { tid: 4, kind: "mipjob", a: 10, b: 23, c: 45, ..Event::default() });
    assert_eq!(frame.mip_steps.0[&(4, "Job loads including reads")].sum, 23);
    assert_eq!(frame.mip_steps.0[&(4, "Job publication")].peak, 45);
    assert_eq!(frame.mip_steps.0.len(), 10);
}