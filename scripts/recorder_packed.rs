//! Aggregate worker batches without adding kernel time to the surrounding reads.
use super::{Event, Frame};
use std::{collections::BTreeMap, io::Write};

#[derive(Default)]
struct Reads {
    calls: u64,
    failed: u64,
    total: u64,
    peak: u64,
}

impl Reads {
    fn add(&mut self, e: Event) {
        self.calls = self.calls.saturating_add(e.c & 0xffff_ffff);
        self.failed = self.failed.saturating_add(e.c >> 32);
        self.total = self.total.saturating_add(e.a);
        self.peak = self.peak.max(e.b);
    }

    fn shape(&self) -> &'static str {
        if self.calls == 0
            || self.total == 0
            || self.peak == 0
            || self.peak > self.total
            || self.failed > self.calls
        {
            "inconclusive"
        } else if self.calls == 1 {
            "single call"
        } else if self.peak > self.total / 2 {
            "one call dominates"
        } else {
            "distributed across calls"
        }
    }
}

fn label(kind: &str) -> &'static str {
    match kind {
        "idxhead" => "Header reads",
        "idxblocks" => "Block reads",
        "idxkernel" => "Header kernel fallback",
        "idxblockkernel" => "Block kernel fallback",
        _ => "Unknown",
    }
}

pub(super) fn detail(e: Event) -> String {
    format!(
        "{} · {} calls · {} failures · {:.3} ms total · {:.3} ms longest",
        label(e.kind),
        e.c & 0xffff_ffff,
        e.c >> 32,
        e.a as f64 / 1e6,
        e.b as f64 / 1e6
    )
}

fn rows(f: &Frame) -> BTreeMap<(u64, &'static str), Reads> {
    let mut rows = BTreeMap::new();
    for &e in &f.packed {
        rows.entry((e.tid, e.kind))
            .or_insert_with(Reads::default)
            .add(e);
    }
    rows
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    if f.packed.is_empty() {
        return Ok(());
    }
    writeln!(
        out,
        "<h4>Packed index reads</h4><p>Worker wall time by completed batch. Kernel fallback is included in the corresponding read. Workers can overlap. A batch can start before this frame. A dominant call accounts for more than half the row total.</p><table><tr><th>Worker</th><th>Operation</th><th>Calls</th><th>Failed</th><th>Total</th><th>Longest</th><th>Distribution</th></tr>"
    )?;
    for ((tid, kind), r) in rows(f) {
        writeln!(
            out,
            "<tr><td>{}</td><td>{}</td><td>{}</td><td>{}</td><td>{:.3} ms</td><td>{:.3} ms</td><td>{}</td></tr>",
            f.object("thread", tid),
            label(kind),
            r.calls,
            r.failed,
            r.total as f64 / 1e6,
            r.peak as f64 / 1e6,
            r.shape()
        )?;
    }
    writeln!(out, "</table>")
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    write!(out, r#","packed_reads":["#)?;
    for (i, ((tid, kind), r)) in rows(f).into_iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        writeln!(
            out,
            r#"{{"thread":{tid},"kind":"{kind}","calls":{},"failed":{},"total_ns":{},"longest_ns":{},"distribution":"{}"}}"#,
            r.calls,
            r.failed,
            r.total,
            r.peak,
            r.shape()
        )?;
    }
    write!(out, "]")
}

#[test]
fn worker_totals_peaks_and_fallbacks_match_in_both_reports() {
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n4000,2,8,0,idxhead,5000000,4000000,3\n4100,2,8,0,idxhead,1000000,500000,2\n4100,2,8,0,idxkernel,4000000,4000000,4294967297\n4200,2,9,0,idxblocks,6000000,100000,60\n50000,2,7,0,returned,0,0,0\n0,0,0,0,complete,6,0,2097152\n",
        super::HEADER
    );
    let (frames, _, _) = super::collect(data.as_bytes()).unwrap();
    let f = &frames[0];
    let mut page = Vec::new();
    let mut data = Vec::new();
    show(&mut page, f).unwrap();
    json(&mut data, f).unwrap();
    let page = String::from_utf8(page).unwrap();
    let data = String::from_utf8(data).unwrap();
    for label in [
        "single call",
        "one call dominates",
        "distributed across calls",
    ] {
        assert!(page.contains(label) && data.contains(label));
    }
    assert!(page.contains(&f.object("thread", 8)));
    assert!(page.contains("5</td><td>0</td><td>6.000 ms</td><td>4.000 ms"));
    assert!(data.contains(r#""calls":5,"failed":0,"total_ns":6000000,"longest_ns":4000000"#));
    assert!(data.contains(r#""kind":"idxkernel","calls":1,"failed":1"#));
}
