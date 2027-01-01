//! Driver calls are nested in other work. Attribute them by completion time.
use super::{Event, Frame, Write, io, ms};

fn label(kind: &str) -> &'static str {
    match kind {
        "texalias" => "Placed in alias pool",
        "texpiece" => "Placed in texture heap",
        "texcommit" => "Committed",
        _ => "Unknown",
    }
}

pub(super) fn describe(e: Event) -> String {
    format!(
        "{} · {}×{} · DXGI {} · flags 0x{:x} · {} · {:.6} ms",
        label(e.kind),
        e.b >> 32,
        e.b as u32,
        (e.c as u32) >> 1,
        e.c >> 32,
        if e.c & 1 != 0 { "created" } else { "failed" },
        e.a as f64 / 1e6
    )
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    if f.texture_calls.is_empty() {
        return Ok(());
    }
    write!(
        out,
        "<h3>Texture creation</h3><p>Driver calls ending in this interval, including retries. Calls may start earlier or overlap binds and waits. Success describes the API result only.</p><table><tr><th>End (ms)</th><th>Thread</th><th>Allocation and duration</th></tr>"
    )?;
    for &e in &f.texture_calls {
        write!(
            out,
            "<tr><td>{:.3}</td><td>{}</td><td>{}</td></tr>",
            ms(e.at),
            f.object("thread", e.tid),
            describe(e)
        )?;
    }
    write!(out, "</table>")
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, r#","texture_calls":["#)?;
    for (i, e) in f.texture_calls.iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        write!(
            out,
            r#"{{"kind":"{}","thread":{},"end_us":{},"duration_ns":{},"width":{},"height":{},"format":{},"flags":{},"success":{}}}"#,
            e.kind,
            e.tid,
            e.at,
            e.a,
            e.b >> 32,
            e.b as u32,
            (e.c as u32) >> 1,
            e.c >> 32,
            e.c & 1 != 0
        )?;
    }
    write!(out, "]")
}

#[test]
fn texture_retries_keep_their_units_and_outcomes() {
    let mut f = Frame::default();
    let mut empty = Vec::new();
    json(&mut empty, &f).unwrap();
    assert_eq!(empty, br#","texture_calls":[]"#);
    for (kind, ok) in [("texalias", 0), ("texpiece", 0), ("texcommit", 1)] {
        assert_eq!(super::known(kind), kind);
        f.texture_calls.push(Event {
            at: 7890,
            tid: 112,
            kind,
            a: 1234567,
            b: (512 << 32) | 256,
            c: (5 << 32) | (28 << 1) | ok,
            ..Default::default()
        });
    }
    let mut html = Vec::new();
    show(&mut html, &f).unwrap();
    let html = String::from_utf8(html).unwrap();
    assert!(html.contains("Committed · 512×256 · DXGI 28 · flags 0x5 · created · 1.234567 ms"));
    assert_eq!(html.matches("failed").count(), 2);
    let mut data = Vec::new();
    json(&mut data, &f).unwrap();
    let data = String::from_utf8(data).unwrap();
    assert_eq!(data.matches(r#""success":false"#).count(), 2);
    assert!(data.contains(
        r#""duration_ns":1234567,"width":512,"height":256,"format":28,"flags":5,"success":true"#
    ));
}
