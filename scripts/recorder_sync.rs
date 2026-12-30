//! Mutex intervals and Windows scheduling observations. IDs are capture-local.
use super::{Event, Frame};
use std::{
    collections::BTreeMap,
    io::{self, Write},
};

#[derive(Default)]
pub(super) struct Evidence {
    locks: BTreeMap<(u32, u64), Row>,
    ready: BTreeMap<u64, (u64, u64, u64)>,
    errors: Vec<(u64, u64)>,
}

#[derive(Default)]
struct Row {
    count: u64,
    blocked: u64,
    wait: u64,
    peak: Option<Event>,
    hold: u64,
    held: u64,
    wake: u64,
    owner: Option<(u64, u64, u64)>,
}

pub(super) fn end(e: Event) -> u64 {
    e.at.saturating_mul(1000).saturating_add(e.a >> 32)
}

impl Evidence {
    pub(super) fn note(&mut self, e: Event) {
        match e.kind {
            "runerror" => self.errors.push((e.a, e.b)),
            "runready" => {
                let row = self.ready.entry(e.a).or_default();
                row.0 += 1;
                if row.0 == 1 || row.1 < e.b {
                    row.1 = e.b;
                    row.2 = e.at;
                }
            }
            _ => {
                let row = self.locks.entry((e.a as u32, e.tid)).or_default();
                row.count += 1;
                row.hold = row.hold.max(e.c);
                row.held = row.held.saturating_add(e.c);
                if e.kind == "lockwait" {
                    row.blocked += 1;
                    row.wait = row.wait.saturating_add(e.b);
                    if row.peak.is_none_or(|old| old.b < e.b) {
                        row.peak = Some(e);
                    }
                } else if e.kind == "lockwake" {
                    row.wake = row.wake.saturating_add(e.b);
                }
            }
        }
    }
}

/// Join across Present boundaries. A worker may be preempted between
/// unlock and waking another thread, so only credit observed overlap.
pub(super) fn join(rows: &mut [Frame], locks: &mut BTreeMap<u32, Vec<Event>>) {
    for events in locks.values_mut() {
        events.sort_unstable_by_key(|e| end(*e));
    }
    for frame in rows {
        for (&(id, tid), row) in &mut frame.sync.locks {
            let Some(wait) = row.peak else { continue };
            let Some(events) = locks.get(&id) else {
                continue;
            };
            let hi = end(wait).saturating_sub(wait.c);
            let lo = hi.saturating_sub(wait.b);
            let first = events.partition_point(|e| end(*e) <= lo);
            for &e in &events[first..] {
                let start = end(e).saturating_sub(e.c);
                if start >= hi {
                    break;
                }
                let overlap = hi.min(end(e)).saturating_sub(lo.max(start));
                if tid != e.tid && overlap > 0 && row.owner.is_none_or(|o| overlap > o.2) {
                    row.owner = Some((e.tid, e.c, overlap));
                }
            }
        }
    }
}

// Reserved mutex identifiers in the capture schema. Other IDs remain
// anonymous, and ownership always comes from observed overlapping holds.
pub(super) fn label(id: u32) -> &'static str {
    match id {
        1..=64 => "material setter",
        65 => "heap upload announcement",
        _ => "unnamed mutex",
    }
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    write!(out, r#","mutexes":["#)?;
    for (i, ((id, tid), r)) in f.sync.locks.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        let name = label(*id);
        write!(
            out,
            r#"{{"id":{id},"tid":{tid},"name":"{name}","sections":{},"contended":{},"wait_ns":{},"hold_ns":{},"peak_hold_ns":{},"condition_ns":{},"peak_wait_ns":{},"peak_end_ns":{},"owner":"#,
            r.count,
            r.blocked,
            r.wait,
            r.held,
            r.hold,
            r.wake,
            r.peak.map_or(0, |e| e.b),
            r.peak
                .map_or("null".into(), |e| end(e).saturating_sub(e.c).to_string())
        )?;
        if let Some((owner, hold, overlap)) = r.owner {
            write!(
                out,
                r#"{{"tid":{owner},"hold_ns":{hold},"overlap_ns":{overlap}}}"#
            )?;
        } else {
            write!(out, "null")?;
        }
        write!(out, "}}")?;
    }
    write!(out, r#"],"runnable":["#)?;
    for (i, (tid, (samples, us, at))) in f.sync.ready.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        write!(
            out,
            r#"{{"tid":{tid},"samples":{samples},"observed_span_us":{us},"at_us":{at}}}"#
        )?;
    }
    write!(out, r#"],"scheduler_errors":["#)?;
    for (i, (tid, status)) in f.sync.errors.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        write!(out, r#"{{"tid":{tid},"status":{status}}}"#)?;
    }
    write!(out, "]")
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> io::Result<()> {
    if !f.sync.locks.is_empty() {
        writeln!(
            out,
            "<h3>Mutex waits and ownership</h3><p>Each row belongs to the thread releasing a lock. The owner shown held that same lock during the largest part of this thread’s longest contended acquisition. The owner column reports only the largest individual overlap. Times below are in microseconds.</p><table><tr><th>Lock / thread</th><th>Contended / sections</th><th>Total / peak wait</th><th>Acquired at</th><th>Total / peak hold</th><th>Condition wait</th><th>Owner · hold / overlap</th></tr>"
        )?;
        for ((id, tid), r) in &f.sync.locks {
            let owner = r.owner.map_or_else(
                || {
                    if r.blocked == 0 {
                        "No contention"
                    } else {
                        "No overlapping hold recorded"
                    }
                    .to_string()
                },
                |(t, h, o)| format!("{t} · {:.3} / {:.3}", h as f64 / 1000., o as f64 / 1000.),
            );
            let at = r.peak.map_or("—".into(), |e| {
                format!("{:.3}", end(e).saturating_sub(e.c) as f64 / 1000.)
            });
            let name = label(*id);
            writeln!(
                out,
                "<tr><td>{name} {id} / {tid}</td><td>{} / {}</td><td>{:.3} / {:.3}</td><td>{at}</td><td>{:.3} / {:.3}</td><td>{:.3}</td><td>{owner}</td></tr>",
                r.blocked,
                r.count,
                r.wait as f64 / 1000.,
                r.peak.map_or(0, |e| e.b) as f64 / 1000.,
                r.held as f64 / 1000.,
                r.hold as f64 / 1000.,
                r.wake as f64 / 1000.
            )?;
        }
        writeln!(out, "</table>")?;
    }
    if !f.sync.ready.is_empty() {
        writeln!(
            out,
            "<h3>Ready to run</h3><p>Longest observed span without a dispatch per thread. Sampling can miss short delays. A single observation gives no duration. Exact dispatch timestamps were not measured.</p><table><tr><th>Thread</th><th>Ready samples</th><th>Observed span</th><th>Last sample of that span</th></tr>"
        )?;
        for (tid, (n, us, at)) in &f.sync.ready {
            let span = if *us == 0 {
                "Duration not measured".into()
            } else {
                format!("≥ {us} µs")
            };
            writeln!(
                out,
                "<tr><td>{tid}</td><td>{n}</td><td>{span}</td><td>{at} µs</td></tr>"
            )?;
        }
        writeln!(out, "</table>")?;
    }
    for (tid, status) in &f.sync.errors {
        writeln!(
            out,
            "<p>Thread {tid} state query failed (0x{status:08x}). Scheduler coverage is incomplete.</p>"
        )?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn upload_wait_stays_separate_from_the_material_lock_in_both_formats() {
        let mut frame = Frame::default();
        for id in [1, 64, 65, 66] {
            frame.sync.note(Event {
                kind: "lockwait",
                at: 100,
                tid: 9,
                a: (700 << 32) | id,
                b: 3000,
                c: 500,
                ..Default::default()
            });
        }
        assert_eq!(frame.sync.locks.len(), 4);
        let mut buf = Vec::new();
        json(&mut buf, &frame).unwrap();
        let text = String::from_utf8(buf).unwrap();
        assert!(text.contains(r#""id":65,"tid":9,"name":"heap upload announcement""#));
        assert_eq!(text.matches("material setter").count(), 2);
        let mut html = Vec::new();
        show(&mut html, &frame).unwrap();
        let page = String::from_utf8(html).unwrap();
        assert!(page.contains("heap upload announcement 65 / 9"));
        assert!(page.contains("unnamed mutex 66 / 9"));
    }

    #[test]
    fn owner_must_overlap_the_same_lock_and_not_be_the_waiter() {
        let wait = Event {
            kind: "lockwait",
            at: 30,
            tid: 2,
            a: 1,
            b: 12000,
            c: 3000,
            ..Default::default()
        };
        let owner = Event {
            kind: "lockfast",
            at: 23,
            tid: 5,
            a: 1,
            c: 12000,
            ..Default::default()
        };
        let mut rows = [Frame::default(), Frame::default()];
        rows[0].sync.note(owner);
        rows[1].sync.note(wait);
        rows[1].sync.note(Event {
            kind: "lockwake",
            b: 40000,
            ..wait
        });
        let mut holds = BTreeMap::from([
            (1, vec![wait, owner]),
            (
                2,
                vec![Event {
                    tid: 9,
                    a: 2,
                    at: 27,
                    ..owner
                }],
            ),
        ]);
        join(&mut rows, &mut holds);
        let r = &rows[1].sync.locks[&(1, 2)];
        assert_eq!(r.owner, Some((5, 12000, 8000)));
        assert_eq!((r.wait, r.wake), (12000, 40000));
        let mut buf = Vec::new();
        json(&mut buf, &rows[1]).unwrap();
        assert!(
            String::from_utf8(buf)
                .unwrap()
                .contains("\"overlap_ns\":8000")
        );
        let mut html = Vec::new();
        show(&mut html, &rows[1]).unwrap();
        assert!(
            String::from_utf8(html)
                .unwrap()
                .contains("5 · 12.000 / 8.000")
        );
    }
}
