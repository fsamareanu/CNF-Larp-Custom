//! Offline wake chains. Do not sum nested elapsed times.
use super::{Event, Frame, candidate, ms};
use std::{
    collections::BTreeMap,
    io::{self, Write},
};

#[derive(Default)]
pub(super) struct Audit {
    links: Vec<Link>,
    cycles: BTreeMap<u64, u64>,
    truncated: bool,
    floor: u64,
}
struct Link {
    depth: usize,
    tid: u64,
    site: Option<u64>,
    duration: u64,
    signal: Option<Event>,
    end: u64,
    handle: u64,
    status: &'static str,
}
impl Audit {
    pub(super) fn has_links(&self) -> bool {
        !self.links.is_empty()
    }
    pub(super) fn trace(&mut self, tid: u64, lo: u64, hi: u64, floor: u64, events: &[Event]) {
        self.floor = floor;
        self.walk(events, tid, lo, hi, 0);
    }
    #[cfg(test)]
    fn build(f: &Frame, events: &[Event]) -> Self {
        let mut a = Self::counters(events);
        if f.us() > 35000 {
            a.trace(f.tid, f.lo, f.hi, f.lo, events);
        }
        a
    }
    pub(super) fn counters(events: &[Event]) -> Self {
        let mut a = Self::default();
        // Per-thread cycle counters are sampled at event boundaries, not at Present.
        let mut bounds = BTreeMap::new();
        for e in events.iter().filter(|e| e.cycles != 0) {
            let x = bounds.entry(e.tid).or_insert((e.cycles, e.cycles));
            x.1 = e.cycles;
        }
        for (tid, (first, last)) in bounds {
            if last > first {
                a.cycles.insert(tid, last - first);
            }
        }
        a
    }
    fn walk(&mut self, events: &[Event], tid: u64, lo: u64, hi: u64, depth: usize) {
        // Limit fan-out and work on pathological captures. Retain chronological order.
        let from = events.partition_point(|e| e.at < lo);
        let to = events.partition_point(|e| e.at <= hi);
        let window = &events[from..to];
        for w in window
            .iter()
            .filter(|w| w.tid == tid && w.kind == "wait" && w.a >= 1000)
        {
            if self.links.len() >= 48 {
                self.truncated = true;
                return;
            }
            let start = w.at.saturating_sub(w.a).max(lo);
            if start >= w.at {
                continue;
            }
            let slice = &window[window.partition_point(|e| e.at < start)
                ..window.partition_point(|e| e.at <= w.at)];
            let site = slice
                .iter()
                .rev()
                .find(|e| e.kind == "site" && e.at == w.at && e.tid == tid && e.b == w.b)
                .map(|e| e.a);
            let (signal, status) = if w.c != 0 {
                (None, "Unsuccessful wait")
            } else if w.a > w.at - self.floor {
                (None, "Crosses boundary")
            } else if let Some(s) = candidate(
                &events[..events.partition_point(|e| e.at <= w.at)],
                *w,
                w.at - w.a,
            )
            .filter(|s| s.kind != "set" && s.at >= start)
            {
                (Some(s), "")
            } else {
                (None, "No unique release")
            };
            self.links.push(Link {
                depth,
                tid,
                site,
                duration: w.at - start,
                signal,
                end: w.at,
                handle: w.b,
                status,
            });
            if let Some(s) = signal {
                if depth < 3 && s.at > start {
                    self.walk(events, s.tid, start, s.at, depth + 1);
                }
            }
        }
    }
}
pub(super) fn show(
    out: &mut impl Write,
    f: &Frame,
    peer: Option<&Frame>,
    fallback: Option<&Frame>,
) -> io::Result<()> {
    let a = &f.audit;
    if a.links.is_empty() {
        return Ok(());
    }
    let matched: Vec<_> = a
        .links
        .iter()
        .filter_map(|l| l.signal.map(|s| (l, s)))
        .collect();
    let mut workers: Vec<_> = matched
        .iter()
        .map(|(_, s)| s.tid)
        .filter(|&id| id != f.tid)
        .collect();
    workers.sort_unstable();
    workers.dedup();
    writeln!(
        out,
        "<section id='wake-{}'><h2>Frame {} · Worker handoff</h2>",
        f.id, f.id
    )?;
    if let Some((l, s)) = matched.iter().max_by_key(|(l, _)| l.duration) {
        let gap = l.end - s.at;
        writeln!(
            out,
            "<p>Longest matched wait <strong>{:.2} ms</strong> on thread {}. Thread {} began its release <strong>{gap} µs</strong> before return.</p>",
            ms(l.duration),
            l.tid,
            s.tid
        )?;
    }
    if let Some(p) = peer.or(fallback) {
        if peer.is_none() {
            writeln!(
                out,
                "<p>No workload match. The preceding smooth frame only provides context.</p>"
            )?;
        }
        let mut sum = 0u128;
        let mut base = 0u128;
        let mut n = 0;
        for id in &workers {
            if let (Some(&x), Some(&y)) = (a.cycles.get(id), p.audit.cycles.get(id)) {
                sum += x as u128;
                base += y as u128;
                n += 1;
            }
        }
        if n > 0 && p.us() > 0 {
            writeln!(
                out,
                "<p>Observed CPU cycles on {n} of {} signaling threads · {:.1}M over {:.2} ms here vs {:.1}M over {:.2} ms in frame {}. Cycles per ms · {:.2}M vs {:.2}M. Only the span between recorded events on each common thread is covered.</p>",
                workers.len(),
                sum as f64 / 1e6,
                ms(f.us()),
                base as f64 / 1e6,
                ms(p.us()),
                p.id,
                sum as f64 / 1e6 / ms(f.us()),
                base as f64 / 1e6 / ms(p.us())
            )?;
        }
    }
    writeln!(
        out,
        "<p>Waits ≥1 ms, up to four levels deep. Indented rows overlap their parent. A single observed same-handle release suggests a dependency. The gap includes the signal call and scheduling. It cannot prove a race.</p><table><tr><th>Waiter · site</th><th>Handle</th><th>Wait</th><th>Possible sender · site</th><th>Release to return</th></tr>"
    )?;
    for l in &a.links {
        let site = l
            .site
            .map(|s| format!("0x{s:x}"))
            .unwrap_or_else(|| "unknown".to_string());
        write!(
            out,
            "<tr><td style='padding-left:{}em'>{}{} · {site}</td><td>{}</td><td>{:.2} ms</td>",
            l.depth * 2 + 1,
            if l.depth > 0 { "↳ " } else { "" },
            l.tid,
            l.handle,
            ms(l.duration)
        )?;
        if let Some(s) = l.signal {
            writeln!(
                out,
                "<td>{} · {} 0x{:x}</td><td>{} µs</td></tr>",
                s.tid,
                s.kind,
                s.b,
                l.end - s.at
            )?;
        } else {
            writeln!(out, "<td>{}</td><td>—</td></tr>", l.status)?;
        }
    }
    writeln!(out, "</table>")?;
    if a.truncated {
        writeln!(out, "<p>Showing the first 48 waits.</p>")?;
    }
    writeln!(out, "</section>")
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn crossing_wait_requires_prior_history() {
        let w = Event {
            at: 22005,
            tid: 1,
            kind: "wait",
            a: 18000,
            b: 7,
            ..Default::default()
        };
        let s = Event {
            at: 22000,
            tid: 3,
            kind: "eventset",
            a: 7,
            ..Default::default()
        };
        let mut a = Audit::default();
        a.trace(1, 5000, 30000, 100, &[s, w]);
        assert_eq!(a.links[0].duration, 17005);
        assert_eq!(a.links[0].signal.unwrap().tid, 3);
        let mut b = Audit::default();
        b.trace(1, 5000, 30000, 100, &[Event { at: 4200, ..s }, s, w]);
        assert!(b.links[0].signal.is_none());
    }
    #[test]
    fn nested_release_and_clipped_duration() {
        let f = Frame {
            tid: 1,
            lo: 100,
            hi: 55000,
            ..Default::default()
        };
        let s = Event {
            at: 22000,
            tid: 3,
            kind: "eventset",
            a: 7,
            ..Default::default()
        };
        let w = Event {
            at: 22005,
            tid: 2,
            kind: "wait",
            a: 18000,
            b: 7,
            ..Default::default()
        };
        let release = Event {
            at: 24990,
            tid: 2,
            a: 8,
            ..s
        };
        let top = Event {
            at: 25000,
            tid: 1,
            b: 8,
            a: 20000,
            ..w
        };
        let a = Audit::build(&f, &[s, w, release, top]);
        assert_eq!(a.links.len(), 2);
        assert_eq!(a.links[1].duration, 17005);
        assert_eq!(a.links[1].signal.unwrap().tid, 3);
        assert_eq!(a.links[1].end - s.at, 5);
        let b = Audit::build(&f, &[Event { at: 4500, ..s }, s, w, release, top]);
        assert!(b.links[1].signal.is_none());
        for e in [Event { c: 258, ..top }, Event { a: 25000, ..top }] {
            assert!(Audit::build(&f, &[release, e]).links[0].signal.is_none());
        }
    }
    #[test]
    fn counters_are_per_thread_and_never_wrap() {
        let e = Event {
            tid: 1,
            cycles: 30,
            ..Default::default()
        };
        let a = Audit::build(
            &Frame::default(),
            &[
                e,
                Event { tid: 2, ..e },
                Event { cycles: 20, ..e },
                Event {
                    tid: 2,
                    cycles: 90,
                    ..e
                },
            ],
        );
        assert_eq!(a.cycles, BTreeMap::from([(2, 60)]));
    }
}
