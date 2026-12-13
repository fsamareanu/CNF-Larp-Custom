//! Offline breakdown of slow binds, preserving older captures without per-call timing.
use super::{Event, Frame, ms};
use std::io::{self, Write};

#[derive(Default)]
pub(super) struct Binds {
    count: usize,
    unknown: usize,
    unchanged: usize,
    calls: usize,
    // Keep only the longest total bind and the longest measured call per frame.
    longest: Option<Event>,
    slowest_call: Option<Event>,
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
        "<table><tr><th>Observation</th><th><a href='objects.html#thread'>Worker</a></th><th><a href='objects.html#bind'>Bind</a></th><th><a href='objects.html#pipelinebind'>SetPipelineState</a></th><th><a href='objects.html#bind'>Other bind work</a></th><th><a href='objects.html#wakes'>Wait overlap*</a></th></tr>"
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
            "<tr><td>{label} · {kind}</td><td><a href='objects.html#thread'>{}</a></td><td>{:.3} ms</td><td>{call}</td><td>{rest}</td><td>{overlap}</td></tr>",
            e.tid,
            ms(e.a)
        )?;
    }
    writeln!(
        out,
        "</table><p>* Largest overlap of the whole bind with a displayed wait for that worker’s candidate release. The call is part of the bind. Wall time includes descheduling and does not measure GPU execution.</p>"
    )
}

#[cfg(test)]
mod tests {
    use super::*;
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
