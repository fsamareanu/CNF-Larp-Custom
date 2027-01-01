//! Report only measured endpoints. A job can straddle a frame boundary.
use super::{Frame, Write, io, ms};

pub(super) fn queue_label(kind: &str) -> Option<&'static str> {
    Some(match kind {
        "jobqueue" => "First seen to pick (minimum queue time)",
        "jobpick" => "Pick to execution",
        "jobahead" => "Jobs ahead at first sight",
        "joborder" => "Jobs ahead after first reorder",
        "jobpops" => "Jobs selected before this one",
        "jobreserve" => "Reserved pages left at first sight",
        "jobflags" => "First queue observation",
        _ => return None,
    })
}

pub(super) fn value(kind: &str, n: u64) -> String {
    match kind {
        "jobqueue" | "jobpick" => format!("{:.3} ms", ms(n)),
        "jobflags" => format!("{} · ready {} · fixed prefix {} · in scan window {}",
            if n & 1 != 0 { "batch" } else { "worker" }, n & 2 != 0, n & 4 != 0, n & 8 != 0),
        _ => n.to_string(),
    }
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    if f.job_intervals.is_empty() {
        return Ok(());
    }
    write!(out, "<h3>Worker jobs</h3><p>Eligibility can precede queue insertion. Worker entry can precede eligibility. The two intervals ending at execution start overlap. Do not add them. Execution includes waits inside the job.</p><table><tr><th>Batch</th><th>Part</th><th>Thread</th><th>Interval</th><th>End in capture (ms)</th><th>Duration (ms)</th></tr>")?;
    for e in &f.job_intervals {
        let label = match e.kind {
            "jobgate" => "Eligible to start",
            "jobentry" => "Worker entry to start",
            "jobrun" => "Execution",
            _ => continue,
        };
        write!(out, "<tr><td>{}</td><td>{}</td><td>{}</td><td>{label}</td><td>{:.3}</td><td>{:.3}</td></tr>",
            e.a, e.b, f.object("thread", e.tid), ms(e.at), ms(e.c))?;
    }
    write!(out, "</table>")?;
    if f.job_intervals.iter().any(|e| queue_label(e.kind).is_some()) {
        write!(out, "<h3>Job queue</h3><p>First seen is a locked observation, not the insertion timestamp. The queue and pick intervals are already included in eligibility to start for initially ready jobs.</p><table><tr><th>Batch</th><th>Part</th><th>Worker</th><th>Measurement</th><th>Value</th></tr>")?;
        for e in &f.job_intervals {
            if let Some(label) = queue_label(e.kind) {
                write!(out, "<tr><td>{}</td><td>{}</td><td>{}</td><td>{label}</td><td>{}</td></tr>",
                    e.a, e.b, f.object("thread", e.tid), value(e.kind, e.c))?;
            }
        }
        write!(out, "</table>")?;
    }
    Ok(())
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, r#","worker_jobs":["#)?;
    for (i, e) in f.job_intervals.iter().filter(|e| queue_label(e.kind).is_none()).enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        write!(out, r#"{{"batch":{},"part":{},"thread":{},"kind":"{}","end_us":{},"duration_us":{}}}"#,
            e.a, e.b, e.tid, e.kind, e.at, e.c)?;
    }
    write!(out, r#"],"job_queue":["#)?;
    for (i, e) in f.job_intervals.iter().filter(|e| queue_label(e.kind).is_some()).enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        let field = match e.kind {
            "jobqueue" | "jobpick" => "duration_us",
            "jobflags" => "flags",
            _ => "count",
        };
        write!(out, r#"{{"batch":{},"part":{},"thread":{},"kind":"{}","start_us":{},"{}":{}}}"#,
            e.a, e.b, e.tid, e.kind, e.at, field, e.c)?;
    }
    write!(out, "]")
}

#[test]
fn queue_counts_are_not_durations_or_insertion_times() {
    let mut f = Frame::default();
    for (kind, c) in [("jobahead", 6), ("jobqueue", 5012), ("jobflags", 11)] {
        f.job_intervals.push(super::Event { at: 9100, tid: 88, kind, a: 2, b: 0, c, ..Default::default() });
    }
    let mut data = Vec::new();
    json(&mut data, &f).unwrap();
    let data = String::from_utf8(data).unwrap();
    assert!(data.contains(r#""worker_jobs":[],"job_queue":["#));
    assert!(data.contains(r#""count":6"#) && data.contains(r#""duration_us":5012"#));
    assert!(data.contains(r#""flags":11"#));
    let mut html = Vec::new();
    show(&mut html, &f).unwrap();
    let html = String::from_utf8(html).unwrap();
    assert!(html.contains("5.012 ms") && html.contains("batch · ready true"));
    assert!(!html.contains("0.006 ms"));
}

#[test]
fn partial_job_never_implies_a_zero_wait() {
    let mut f = Frame::default();
    let mut html = Vec::new();
    show(&mut html, &f).unwrap();
    assert!(html.is_empty());
    f.job_intervals.push(super::Event { at: 9012, tid: 77, kind: "jobrun", a: 41, b: 3, c: 1234, ..Default::default() });
    show(&mut html, &f).unwrap();
    let view = String::from_utf8(html).unwrap();
    assert!(view.contains("9.012") && view.contains("1.234"));
    assert!(!view.contains("Eligible to start"));
    let mut data = Vec::new();
    json(&mut data, &f).unwrap();
    let data = String::from_utf8(data).unwrap();
    assert!(data.contains(r#""kind":"jobrun","end_us":9012,"duration_us":1234"#));
    assert!(!data.contains("jobgate"));
}
