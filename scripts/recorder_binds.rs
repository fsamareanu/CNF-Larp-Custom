//! Offline breakdown of slow binds, preserving older captures without per-call timing.
use super::{Event, Frame, ms};
use std::io::{self, Write};

#[derive(Default)]
pub(super) struct Binds {
    count: usize,
    peaks: std::collections::BTreeMap<(u64, u64), Option<Event>>,
    unknown: usize,
    unchanged: usize,
    calls: usize,
    // Keep only the longest total bind and the longest measured call per frame.
    longest: Option<Event>,
    slowest_call: Option<Event>,
}

const NAMES: [&str; 11] = [
    "Initial state and tracking",
    "Descriptor heaps",
    "Root signature",
    "Pipeline state",
    "Pipeline retention and depth bias",
    "Shader stage setup",
    "Descriptor tables and samplers",
    "Memory preparation",
    "Root constants",
    "Root views and acceleration structures",
    "Unordered access views",
];
impl Binds {
    // Thread and completion time form a pair even if lanes arrived out of order.
    // Discard ambiguous keys rather than guessing which pipeline ran.
    pub(super) fn peak(&mut self, e: Event) {
        self.peaks
            .entry((e.tid, e.at))
            .and_modify(|p| *p = None)
            .or_insert(Some(e));
    }
    fn section(&self, e: Event) -> Option<Event> {
        let p = self.peaks.get(&(e.tid, e.at)).copied().flatten()?;
        (p.b <= e.a && p.a < NAMES.len() as u64).then_some(p)
    }
}
pub(super) fn explain(f: &Frame, p: Event) -> String {
    let name = NAMES.get(p.a as usize).unwrap_or(&"Unknown section");
    format!(
        "{name} · {:.3} ms · pipeline {}",
        ms(p.b),
        f.object("pipeline", p.c)
    )
}
pub(super) fn label(f: &Frame, e: Event) -> String {
    f.binds.section(e).map_or_else(
        || "No value recorded for this metric".into(),
        |p| explain(f, p),
    )
}
impl Binds {
    pub(super) fn add(&mut self, e: Event) {
        self.count += 1;
        if self.longest.is_none_or(|v| e.a > v.a) {
            self.longest = Some(e);
        }
        match e.c {
            1 => self.unchanged += 1,
            c if c >= 2 && c - 2 <= e.a => {
                self.calls += 1;
                if self.slowest_call.is_none_or(|v| c > v.c) {
                    self.slowest_call = Some(e)
                }
            }
            _ => self.unknown += 1,
        }
    }
}
pub(super) fn show(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    let b = &f.binds;
    let Some(long) = b.longest else { return Ok(()) };
    writeln!(
        out,
        "<h3>Pipeline binding</h3><p>{} binds ≥100 µs ended in this frame. {} changed the pipeline, {} kept it and {} lack valid call timing.</p>",
        b.count, b.calls, b.unchanged, b.unknown
    )?;
    if b.unknown == b.count {
        return writeln!(
            out,
            "<p>SetPipelineState timing unavailable. Select pipelinebind on a supporting build. A slow bind alone cannot identify a driver stall.</p>"
        );
    }
    writeln!(
        out,
        "<table><tr><th>Observation</th><th>Worker</th><th>Bind</th><th>SetPipelineState</th><th>Outside call</th><th>Longest section</th><th>Wait overlap*</th></tr>"
    )?;
    for (label, e) in [
        ("Longest bind", Some(long)),
        ("Longest call", b.slowest_call),
    ] {
        let Some(e) = e else { continue };
        if label == "Longest call" && (long.tid, long.at, long.c) == (e.tid, e.at, e.c) {
            continue;
        }
        let overlap = f.audit.bind_overlap(e);
        let (call, rest) = match e.c {
            1 => ("Unchanged".into(), format!("{:.3} ms", ms(e.a))),
            c if c >= 2 && c - 2 <= e.a => (
                format!("{:.3} ms", ms(c - 2)),
                format!("{:.3} ms", ms(e.a - (c - 2))),
            ),
            _ => ("Unknown".into(), "—".into()),
        };
        let kind = if e.b == 1 { "compute" } else { "graphics" };
        let overlap = overlap.map_or_else(|| "Unverified".into(), |us| format!("{:.3} ms", ms(us)));
        writeln!(
            out,
            "<tr><td>{label} · {kind}</td><td>{}</td><td>{:.3} ms</td><td>{call}</td><td>{rest}</td><td>{}</td><td>{overlap}</td></tr>",
            f.object("thread", e.tid),
            ms(e.a),
            self::label(f, e)
        )?;
    }
    writeln!(
        out,
        "</table><p>* Largest overlap of the whole bind with a displayed wait for that worker’s candidate release. The call is part of the bind. The longest section is a single contiguous part of the bind. It can include the pipeline call. Wall time includes descheduling and does not measure GPU execution.</p>"
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn phase_for_a_bind_survives_csv_parsing_and_rendering() {
        let data = format!(
            "{}\n100,4,1,0,returned,0,0,0\n30000,5,3,0,bindpeak,8,24000,1234\n30000,5,3,0,bind,25287,1,3\n60000,5,1,0,returned,0,0,0\n0,0,0,0,complete,4,0,16384\n",
            super::super::HEADER
        );
        let (rows, _, _) = super::super::collect(data.as_bytes()).unwrap();
        let f = &rows[0];
        let mut page = vec![];
        show(&mut page, f).unwrap();
        let html = String::from_utf8(page).unwrap();
        assert!(html.contains("Root constants · 24.000 ms"));
        assert!(html.contains("frame-5.html#pipeline-1234"));
        assert!(html.contains("25.286 ms"));
    }
    #[test]
    fn phase_requires_exact_match_and_valid_duration() {
        let mut f = Frame::default();
        let e = Event {
            tid: 3,
            at: 600,
            a: 410,
            kind: "bind",
            ..Default::default()
        };
        let p = Event {
            a: 6,
            b: 322,
            c: 43,
            kind: "bindpeak",
            ..e
        };
        f.binds.peak(p);
        assert!(label(&f, e).contains("Descriptor tables and samplers · 0.322 ms"));
        for bad in [
            Event { tid: 4, ..e },
            Event { at: 601, ..e },
            Event { a: 50, ..e },
        ] {
            assert!(f.binds.section(bad).is_none());
        }
        f.binds.peak(p);
        assert!(f.binds.section(e).is_none());
    }
    #[test]
    fn old_and_invalid_binds_remain_unknown() {
        let mut f = Frame::default();
        for c in [0, 503, u64::MAX] {
            f.binds.add(Event {
                a: 500,
                c,
                ..Default::default()
            })
        }
        let mut bytes = vec![];
        show(&mut bytes, &f).unwrap();
        assert!(
            String::from_utf8(bytes)
                .unwrap()
                .contains("timing unavailable")
        );
    }
    #[test]
    fn distinguishes_unchanged_from_submicrosecond_call() {
        let mut f = Frame::default();
        for c in [1, 2, 302] {
            f.binds.add(Event {
                a: 500,
                c,
                ..Default::default()
            })
        }
        let mut bytes = vec![];
        show(&mut bytes, &f).unwrap();
        let html = String::from_utf8(bytes).unwrap();
        assert!(html.contains("2 changed"));
        assert!(html.contains("Unchanged"));
        assert!(html.contains("0.300 ms"));
        assert!(html.contains("0.200 ms"));
    }
}
