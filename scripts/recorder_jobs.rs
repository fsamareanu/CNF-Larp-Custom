//! Report only measured endpoints. A job can straddle a frame boundary.
use super::{Frame, Write, io, ms};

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
    write!(out, "</table>")
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, r#","worker_jobs":["#)?;
    for (i, e) in f.job_intervals.iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        write!(out, r#"{{"batch":{},"part":{},"thread":{},"kind":"{}","end_us":{},"duration_us":{}}}"#,
            e.a, e.b, e.tid, e.kind, e.at, e.c)?;
    }
    write!(out, "]")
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
