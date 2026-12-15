//! CPU-side ray-tracing batches. Never add nested calls to the batch total.
use super::{Event, Frame};
use std::io::Write;

fn ms(ns: u64) -> String {
    format!("{:.3} ms", ns as f64 / 1e6)
}

pub(super) fn detail(e: Event) -> String {
    match e.kind {
        "rtprep" => format!("Prepare {} jobs · {} total", e.b, ms(e.a)),
        "rtinputs" => format!("Translate {} inputs · {}", e.b, ms(e.a)),
        "rtsize" => format!("Sizing {} · placement {}", ms(e.a), ms(e.b)),
        "rtrefresh" => format!("Refresh {} ranges · {}", e.b, ms(e.a)),
        "rtfinish" => format!(
            "{} callback · {}",
            if e.b == 1 { "Rehydrate" } else { "Build" },
            ms(e.a)
        ),
        "rtbatch" => {
            let first = if e.b == u64::MAX {
                "no build issued".into()
            } else {
                format!("{} before first call", ms(e.b))
            };
            format!("Batch {} · {first}", ms(e.a))
        }
        "rtcalls" => format!("{} calls · {} total", e.b, ms(e.a)),
        "rtpeak" => {
            let (kind, units) = if e.b >> 63 == 1 {
                ("TLAS", "instances")
            } else {
                ("BLAS", "geometries")
            };
            let flags = (e.b >> 32) & 0x7fff_ffff;
            let op = if flags & 0x20 != 0 { "update" } else { "build" };
            format!(
                "{} · {kind} {op} · {} {units} · flags 0x{flags:x}",
                ms(e.a),
                e.b as u32
            )
        }
        _ => "No value recorded for this metric".into(),
    }
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    let is_batch = |e: &&Event| matches!(e.kind, "rtbatch" | "rtcalls" | "rtpeak");
    let mut prep = f.rt.iter().filter(|e| !is_batch(e)).peekable();
    if prep.peek().is_some() {
        writeln!(
            out,
            "<h4>Ray-tracing preparation</h4><p>Translation, sizing and placement are inside preparation. Refresh and callback are separate. Wall time includes scheduling. A missing row means no sample.</p><table><tr><th>End in frame</th><th>Worker</th><th>Title list</th><th>CPU activity</th></tr>"
        )?;
        for &e in prep {
            writeln!(
                out,
                "<tr><td>+{:.3} ms</td><td>{}</td><td>{}</td><td>{}</td></tr>",
                e.at.saturating_sub(f.lo) as f64 / 1000.,
                f.object("thread", e.tid),
                f.object("list", e.c),
                detail(e)
            )?;
        }
        writeln!(out, "</table>")?;
    }
    if !f.rt.iter().any(|e| is_batch(&e)) {
        return Ok(());
    }
    writeln!(
        out,
        "<h4>Ray-tracing recording</h4><p>CPU wall time for batches lasting at least 0.1 ms. Driver calls are included in the batch. Parallel workers can overlap. These times do not measure GPU execution.</p><table><tr><th>End in frame</th><th>Worker</th><th>Title list</th><th>Recording</th><th>Driver calls</th><th>Longest call</th></tr>"
    )?;
    let mut groups = std::collections::BTreeMap::new();
    for &e in f.rt.iter().filter(is_batch) {
        let row = groups.entry((e.at, e.tid, e.c)).or_insert([None; 3]);
        row[match e.kind {
            "rtbatch" => 0,
            "rtcalls" => 1,
            _ => 2,
        }] = Some(e);
    }
    for ((at, tid, list), parts) in groups {
        let [batch, calls, peak] = parts.map(|v| {
            v.map(detail)
                .unwrap_or_else(|| "No value recorded for this metric".into())
        });
        writeln!(
            out,
            "<tr><td>+{:.3} ms</td><td>{}</td><td>{}</td><td>{batch}</td><td>{calls}</td><td>{peak}</td></tr>",
            at.saturating_sub(f.lo) as f64 / 1000.,
            f.object("thread", tid),
            f.object("list", list)
        )?;
    }
    writeln!(out, "</table>")?;
    Ok(())
}
#[test]
fn independent_batches_include_only_matching_peaks() {
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n4000,2,8,0,rtbatch,1234000,50000,321\n4000,2,8,0,rtcalls,900000,2,321\n4000,2,8,0,rtpeak,850000,{},321\n4000,2,9,0,rtbatch,300000,{},323\n50000,2,7,0,returned,0,0,0\n0,0,0,0,complete,6,0,262144\n",
        super::HEADER,
        (1u64 << 63) | (32u64 << 32) | 42,
        u64::MAX
    );
    let (rows, _, _) = super::collect(data.as_bytes()).unwrap();
    let mut out = Vec::new();
    show(&mut out, &rows[0]).unwrap();
    let page = String::from_utf8(out).unwrap();
    assert_eq!(page.matches("TLAS update · 42 instances").count(), 1);
    assert!(page.contains("0.850 ms") && page.contains("no build issued"));
    assert!(page.contains("No value recorded for this metric"));
    assert!(page.contains(&rows[0].object("list", 321)));
    assert!(page.contains(&rows[0].object("thread", 9)));
}

#[test]
fn preparation_rows_do_not_become_driver_peaks() {
    let input = format!(
        "{}\n1,1,7,0,returned,0,0,0\n4000,2,8,0,rtprep,1234000,5,321\n4000,2,8,0,rtinputs,400000,6,321\n4000,2,8,0,rtsize,200000,300000,321\n4100,2,8,0,rtrefresh,70000,3,321\n4300,2,8,0,rtfinish,20000,1,321\n50000,2,7,0,returned,0,0,0\n0,0,0,0,complete,7,0,1048576\n",
        super::HEADER
    );
    let (rows, _, _) = super::collect(input.as_bytes()).unwrap();
    let mut out = Vec::new();
    show(&mut out, &rows[0]).unwrap();
    let html = String::from_utf8(out).unwrap();
    for label in [
        "Prepare 5 jobs · 1.234 ms",
        "Translate 6 inputs",
        "placement 0.300 ms",
        "Refresh 3 ranges",
        "Rehydrate callback",
    ] {
        assert!(html.contains(label));
    }
    assert!(!html.contains("Longest call"));
    assert!(html.contains(&rows[0].object("list", 321)));
    assert!(html.contains(&rows[0].object("thread", 8)));
}
