//! Physical RAM and the process's remaining commit allowance, sampled by the writer.
//! Retain the original timestamps. One reading can cover several adjacent frames.
use super::{Event, Frame};
use std::io::{self, Write};

const FRESH_US: u64 = 500_000; // Two nominal writer periods.

pub(super) fn correlate(rows: &mut [Frame]) {
    let mut latest = None;
    for f in rows {
        if let Some(e) = f.pressure.last() {
            latest = Some(*e);
        }
        f.memory = latest.filter(|e| f.hi.checked_sub(e.at).is_some_and(|age| age <= FRESH_US));
    }
}

fn samples(rows: &[Frame]) -> impl Iterator<Item = &Event> {
    rows.iter().flat_map(|f| &f.pressure)
}

pub(super) fn json(out: &mut impl Write, rows: &[Frame]) -> io::Result<()> {
    write!(out, r#""memory_samples":["#)?;
    for (i, e) in samples(rows).enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        write!(
            out,
            r#"{{"at_us":{},"available_ram_bytes":{},"commit_headroom_bytes":{},"load_percent":{}}}"#,
            e.at, e.a, e.b, e.c
        )?;
    }
    write!(out, "],")
}

fn mib(bytes: u64) -> f64 {
    bytes as f64 / 1048576.0
}

pub(super) fn detail(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    if let Some(e) = f.memory {
        writeln!(
            out,
            "<p><a href='#mem-{}'>Memory sample</a> · {:.1} ms before frame end · {:.1} MiB available RAM · {:.1} MiB commit headroom · {}% physical load</p>",
            e.at,
            (f.hi - e.at) as f64 / 1000.,
            mib(e.a),
            mib(e.b),
            e.c
        )
    } else {
        writeln!(
            out,
            "<p>No memory sample in the 500 ms ending at this frame within the selected window.</p>"
        )
    }
}

pub(super) fn overview(out: &mut impl Write, rows: &[Frame]) -> io::Result<()> {
    let Some(low) = samples(rows).min_by_key(|e| e.a) else {
        return writeln!(
            out,
            "<p>No memory samples in this window. Include the memory group in LARP_RECORDER_FEATURES to collect them.</p>"
        );
    };
    let commit = samples(rows).min_by_key(|e| e.b).unwrap();
    writeln!(
        out,
        "<details id='memory'><summary>Memory · {} samples · minimum available RAM {:.1} MiB · minimum commit headroom {:.1} MiB</summary><p>Windows samples about every 250 ms. Commit headroom is how much more the process can commit. These measurements do not establish paging or a worker decision.</p><table><tr><th>Capture time (s)</th><th>Available RAM (MiB)</th><th>Commit headroom (MiB)</th><th>Physical load</th></tr>",
        samples(rows).count(),
        mib(low.a),
        mib(commit.b)
    )?;
    for e in samples(rows) {
        writeln!(
            out,
            "<tr id='mem-{}'><td>{:.6}</td><td>{:.1}</td><td>{:.1}</td><td>{}%</td></tr>",
            e.at,
            e.at as f64 / 1e6,
            mib(e.a),
            mib(e.b),
            e.c
        )?;
    }
    writeln!(out, "</table></details>")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn memory_uses_past_samples_only_and_expires_without_inventing_zeroes() {
        let mut rows = [9, 20, 500020, 500021].map(|hi| Frame {
            hi,
            ..Default::default()
        });
        for at in [10, 20] {
            rows[1].pressure.push(Event {
                kind: "pressure",
                at,
                a: at << 20,
                b: 0,
                c: 98,
                ..Default::default()
            });
        }
        correlate(&mut rows);
        assert_eq!(
            rows.each_ref().map(|r| r.memory.map(|m| m.at)),
            [None, Some(20), Some(20), None]
        );
        let mut text = Vec::new();
        overview(&mut text, &rows).unwrap();
        detail(&mut text, &rows[2]).unwrap();
        let html = String::from_utf8(text).unwrap();
        assert!(html.contains("id='mem-20'") && html.contains("href='#mem-20'"));
        assert!(
            html.contains("20.0 MiB available RAM") && html.contains("0.0 MiB commit headroom")
        );
        let mut text = Vec::new();
        json(&mut text, &rows).unwrap();
        let data = String::from_utf8(text).unwrap();
        assert_eq!(data.matches("available_ram_bytes").count(), 2);
        assert!(data.contains(r#""available_ram_bytes":20971520,"commit_headroom_bytes":0"#));
    }
}
