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
// Counts run from one close to the next on a recording thread. A reset
// alone cannot exclude counts accumulated before capture started.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Batch {
    draws: u64,
    dispatches: u64,
    span: u64,
    overlap: u64,
}
impl Batch {
    fn text(self) -> String {
        format!(
            "Largest complete batch · Draws {} · Dispatches {} · Reset to close {:.3} ms, including {:.3} ms during this wait.",
            self.draws,
            self.dispatches,
            ms(self.span),
            ms(self.overlap)
        )
    }
}

fn largest_batch(events: &[Event], sender: Event, start: u64) -> Option<Batch> {
    let mut previous = false;
    let mut reset = None;
    let mut ambiguous = false;
    let mut best: Option<Batch> = None;
    for e in events.iter().filter(|e| e.tid == sender.tid) {
        if e.at > sender.at {
            break;
        }
        match e.kind {
            "reset" => {
                ambiguous |= reset.replace(*e).is_some();
            }
            "commands" => {
                if let Some(r) = reset.take()
                    && previous
                    && !ambiguous
                    && r.a == e.a
                    && e.at > start
                    && e.at > r.at
                    && e.b.saturating_add(e.c)
                        > best.map_or(0, |b| b.draws.saturating_add(b.dispatches))
                {
                    best = Some(Batch {
                        draws: e.b,
                        dispatches: e.c,
                        span: e.at - r.at,
                        overlap: e.at - r.at.max(start),
                    });
                }
                previous = true;
                ambiguous = false;
            }
            _ => {}
        }
    }
    best
}

// Only samples of the signaling thread inside the clipped wait, before release.
// A repeated location is evidence of where the thread was sampled, not elapsed time.
#[derive(Default)]
struct Samples {
    total: usize,
    unlocated: usize,
    quiet: Option<(u64, Event)>,
    // A driver may hide its PC while the unwind still gives a LARP caller.
    last: Option<(u64, u64, u64)>,
    peak: Option<(u64, usize)>,
}

fn sender_samples(events: &[Event], sender: Event) -> Samples {
    let mut counts = BTreeMap::new();
    let mut samples = Samples::default();
    for e in events.iter().take_while(|e| e.at <= sender.at) {
        if e.kind == "quietstate" && e.a == sender.tid {
            samples.quiet = Some((sender.at - e.at, *e));
        }
        if e.kind == "sample" && e.a == sender.tid {
            samples.last = Some((sender.at - e.at, e.b, e.c));
            // cpusample uses a zero offset for module-only observations and
            // u16::MAX for an unknown module. Neither identifies a code location.
            if e.b as u32 == 0 || e.b >> 32 >= u64::from(u16::MAX) {
                samples.unlocated += 1;
                continue;
            }
            samples.total += 1;
            *counts.entry(e.b).or_insert(0usize) += 1;
        }
    }
    if let Some((&pc, &n)) = counts.iter().max_by_key(|(_, n)| **n)
        && n >= 2 && counts.values().filter(|&&v| v == n).count() == 1
    {
        samples.peak = Some((pc, n));
    }
    samples
}

struct Link {
    samples: Samples,
    batch: Option<Batch>,
    depth: usize,
    tid: u64,
    site: Option<u64>,
    duration: u64,
    signal: Option<Event>,
    end: u64,
    handle: u64,
    work: [usize; 3],
    mutex_ns: u64,
    contentions: usize,
    status: &'static str,
}
impl Audit {
    // walk emits a depth-first list. Restrict each choice to direct children
    // of the selected wait so a later sibling cannot lend it a sender.
    fn longest_path(&self) -> Vec<usize> {
        let mut path = Vec::new();
        let mut range = 0..self.links.len();
        for depth in 0..4 {
            let Some(i) = range.clone()
                .filter(|&i| self.links[i].depth == depth)
                .max_by_key(|&i| self.links[i].duration)
            else { break };
            path.push(i);
            let end = (i + 1..range.end)
                .find(|&j| self.links[j].depth <= depth)
                .unwrap_or(range.end);
            range = i + 1..end;
        }
        path
    }

    pub(super) fn summary(&self) -> String {
        let mut text = String::new();
        if let Some(l) = self.links.iter().filter(|l| l.depth == 0).max_by_key(|l| l.duration) {
            text = format!("Thread {} waited {:.3} ms on handle {}.", l.tid, ms(l.duration), l.handle);
            if let Some(s) = l.signal {
                text.push_str(&format!(" Thread {} issued the only recorded matching {} signal {} µs before the wait ended.", s.tid, s.kind, l.end - s.at));
            } else {
                text.push_str(&format!(" {}. The sender was not identified.", l.status));
            }
        }
        for i in self.longest_path() {
            let l = &self.links[i];
            if l.depth > 0 {
                text.push_str(&format!(" Thread {} also waited on handle {} for {:.3} ms within that interval.", l.tid, l.handle, ms(l.duration)));
                if let Some(s) = l.signal {
                    text.push_str(&format!(" Thread {} issued the only matching recorded signal.", s.tid));
                } else {
                    text.push_str(&format!(" {}. The sender was not identified.", l.status));
                }
            }
            if let Some((age, state)) = l.samples.quiet {
                text.push_str(&format!(" Sender was {} {age} µs before signal.", super::state_text(state)));
            }
            if let Some((pc, count)) = l.samples.peak {
                text.push_str(&format!(" {count} of {} located sender CPU samples mapped to module {} + 0x{:X}.", l.samples.total, pc >> 32, pc as u32));
            }
            if let Some((age, pc, caller)) = l.samples.last {
                text.push_str(&format!(" Last sender sample {age} µs before signal"));
                if pc >> 32 < u64::from(u16::MAX) {
                    text.push_str(&format!(" in module {}", pc >> 32));
                    if pc as u32 != 0 {
                        text.push_str(&format!(" + 0x{:X}", pc as u32));
                    }
                } else {
                    text.push_str(" in an unknown module");
                }
                if caller != 0 {
                    text.push_str(&format!(" with LARP caller +0x{caller:X}"));
                }
                text.push('.');
            }
            if l.samples.unlocated > 0 {
                text.push_str(&format!(" Sender CPU samples without a usable offset: {}.", l.samples.unlocated));
            }
        }
        if self.truncated {
            text.push_str(" Wait records truncated.");
        }
        if let Some(l) = self.links.iter().filter(|l| l.mutex_ns > 0).max_by_key(|l| l.mutex_ns) {
            if let Some(s) = l.signal {
                text.push_str(&format!(" During thread {}’s {:.3} ms wait on handle {}, thread {} spent {:.3} ms in {} contended mutex acquisitions before signaling. These times overlap.", l.tid, ms(l.duration), l.handle, s.tid, l.mutex_ns as f64 / 1e6, l.contentions));
            }
        }
        text
    }

    pub(super) fn json(&self, out: &mut impl Write) -> io::Result<()> {
        write!(out, r#","longest_wait_indices":{:?}"#, self.longest_path())?;
        write!(out, r#","wait_chain_truncated":{},"wait_chain":["#, self.truncated)?;
        for (i,l) in self.links.iter().enumerate() {
            if i > 0 { write!(out, ",")?; }
            write!(out, r#"{{"depth":{},"tid":{},"handle":{},"end_us":{},"overlap_us":{},"signal":"#,
                l.depth,l.tid,l.handle,l.end,l.duration)?;
            if let Some(s) = l.signal {
                write!(out, r#"{{"tid":{},"at_us":{},"kind":"{}","contended":{},"mutex_wait_ns":{}}}"#,
                    s.tid,s.at,s.kind,l.contentions,l.mutex_ns)?;
            } else {
                write!(out, "null")?;
            }
            write!(out, r#","last_sender_state":"#)?;
            if let Some((age, state)) = l.samples.quiet {
                let reason = if state.b == 5 { state.c.to_string() } else { "null".into() };
                write!(out, r#"{{"before_signal_us":{age},"thread_state":{},"wait_reason":{reason}}}"#, state.b)?;
            } else {
                write!(out, "null")?;
            }
            write!(out, r#","last_sender_sample":"#)?;
            if let Some((age, pc, caller)) = l.samples.last {
                let number = |v: u64| if v == 0 { "null".to_owned() } else { v.to_string() };
                let module = pc >> 32;
                let known = module < u64::from(u16::MAX);
                write!(out, r#"{{"before_signal_us":{age},"module":{},"rva":{},"caller_rva":{}}}"#,
                    if known { module.to_string() } else { "null".to_owned() },
                    if known { number(pc & 0xffff_ffff) } else { "null".to_owned() },
                    number(caller))?;
            } else {
                write!(out, "null")?;
            }
            write!(out, r#","sender_samples":{},"unlocated_sender_samples":{},"repeated_location":"#,
                l.samples.total, l.samples.unlocated)?;
            if let Some((pc, count)) = l.samples.peak {
                write!(out, r#"{{"module":{},"rva":{},"count":{count}}}"#, pc >> 32, pc as u32)?;
            } else {
                write!(out, "null")?;
            }
            write!(out,"}}")?;
        }
        write!(out,"]")
    }

    pub(super) fn related(
        &self,
        w: &mut impl Write,
        f: &Frame,
        kind: &str,
        id: u64,
    ) -> io::Result<()> {
        for l in &self.links {
            let Some(s) = l.signal else { continue };
            let relevant = match kind {
                "thread" => l.tid == id || s.tid == id,
                "wait" => l.tid == id,
                "handle" => l.handle == id,
                "site" => l.site == Some(id) || s.b == id,
                _ => false,
            };
            if relevant {
                writeln!(
                    w,
                    "<p>Signal recorded · Thread {} waited <strong>{:.3} ms</strong> on handle {}. Thread {} began its {} signal {} µs before return.</p>",
                    f.object("thread", l.tid),
                    ms(l.duration),
                    f.object("handle", l.handle),
                    f.object("thread", s.tid),
                    s.kind,
                    l.end - s.at
                )?;
            }
        }
        Ok(())
    }
    pub(super) fn describe(&self, frame: u64, objects: &mut super::recorder_objects::Index) {
        for l in &self.links {
            let mut add =
                |kind, id, detail| objects.entry((kind, id)).or_default().push((frame, detail));
            let who = format!(
                "thread {} waited {:.3} ms on handle {}",
                l.tid,
                ms(l.duration),
                l.handle
            );
            add("thread", l.tid.to_string(), who.clone());
            add("handle", l.handle.to_string(), who.clone());
            if let Some(site) = l.site {
                add("site", format!("0x{site:x}"), who.clone());
            }
            if let Some(s) = l.signal {
                let mut send = format!(
                    "{} on thread {} for handle {}, {} µs before thread {} returned. Before release, {} recorded waits, {} slow binds and {} list closes in the overlap.",
                    s.kind,
                    s.tid,
                    s.a,
                    l.end - s.at,
                    l.tid,
                    l.work[0],
                    l.work[1],
                    l.work[2]
                );
                if let Some(batch) = l.batch {
                    send.push(' ');
                    send.push_str(&batch.text());
                }
                add("thread", s.tid.to_string(), send.clone());
                add("handle", s.a.to_string(), send.clone());
                add("site", format!("0x{:x}", s.b), send);
            }
        }
    }
    // The call itself has no start timestamp. Only attribute overlap to the containing bind.
    pub(super) fn bind_overlap(&self, e: Event) -> Option<u64> {
        self.links
            .iter()
            .filter_map(|link| {
                let s = link.signal?;
                if s.tid != e.tid {
                    return None;
                }
                let start = (link.end - link.duration).max(e.at.saturating_sub(e.a));
                Some(s.at.min(e.at).saturating_sub(start))
            })
            .max()
    }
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
            let mut work = [0; 3];
            let mut mutex_ns = 0u64;
            let mut contentions = 0;
            if let Some(sender) = signal {
                for e in slice
                    .iter()
                    .filter(|e| e.tid == sender.tid && e.at <= sender.at)
                {
                    match e.kind {
                        "lockwait" => {
                            // The event is stamped at unlock. Count only the
                            // acquisition inside this specific dependency.
                            let end = super::recorder_sync::end(*e).saturating_sub(e.c);
                            let begin = end.saturating_sub(e.b).max(start.saturating_mul(1000));
                            if end > begin {
                                mutex_ns = mutex_ns.saturating_add(end - begin);
                                contentions += 1;
                            }
                        }
                        "wait" => work[0] += 1,
                        "bind" => work[1] += 1,
                        "closed" => work[2] += 1,
                        _ => {}
                    }
                }
            }
            self.links.push(Link {
                samples: signal.map(|s| sender_samples(slice, s)).unwrap_or_default(),
                batch: signal.and_then(|s| largest_batch(&events[..to], s, start)),
                work,
                mutex_ns,
                contentions,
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
            f.object("thread", l.tid),
            f.object("thread", s.tid)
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
        "<p>Waits ≥1 ms, up to four levels deep. Indented rows overlap their parent. Each matched row has one recorded release on the same handle. Release to return includes the signal call. The precise dispatch timestamp was not measured.</p><table><tr><th>Waiter · site</th><th>Handle</th><th>Wait</th><th>Matching thread · site</th><th>Release to return</th></tr>"
    )?;
    for l in &a.links {
        let site = l
            .site
            .map(|s| f.object("site", s))
            .unwrap_or_else(|| "Site not recorded".to_string());
        write!(
            out,
            "<tr><td style='padding-left:{}em'>{}{} · {site}</td><td>{}</td><td>{:.2} ms</td>",
            l.depth * 2 + 1,
            if l.depth > 0 { "↳ " } else { "" },
            f.object("thread", l.tid),
            f.object("handle", l.handle),
            ms(l.duration)
        )?;
        if let Some(s) = l.signal {
            writeln!(
                out,
                "<td>{} · {} {}{}{}</td><td>{} µs</td></tr>",
                f.object("thread", s.tid),
                f.activity(s.kind, s.tid),
                f.object("site", s.b),
                l.batch
                    .map(|b| format!("<br>{}", b.text()))
                    .unwrap_or_default(),
                if l.contentions == 0 { String::new() } else { format!("<br>{} contended acquisitions · {:.3} ms", l.contentions, l.mutex_ns as f64 / 1e6) },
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
        let contested = Event { tid: 3, kind: "lockwait", at: 6000, a: 1, b: 2_000_000, c: 100_000, ..Default::default() };
        let other = Event { tid: 9, ..contested };
        let measured = Audit::build(&f, &[other, contested, s, w, release, top]);
        assert_eq!(measured.links[1].mutex_ns, 900_000);
        assert_eq!(measured.links[1].contentions, 1);
        assert!(measured.summary().contains("handle 7, thread 3 spent 0.900 ms"));
        let mut json = Vec::new();
        measured.json(&mut json).unwrap();
        assert!(String::from_utf8(json).unwrap().contains("\"mutex_wait_ns\":900000"));
        let a = Audit::build(&f, &[s, w, release, top]);
        assert_eq!(a.links.len(), 2);
        assert_eq!(a.links[1].duration, 17005);
        assert_eq!(a.links[1].signal.unwrap().tid, 3);
        assert_eq!(a.links[1].end - s.at, 5);
        assert_eq!(
            a.bind_overlap(Event {
                tid: 3,
                at: 22050,
                a: 550,
                ..Default::default()
            }),
            Some(500)
        );
        assert_eq!(a.bind_overlap(Event { tid: 4, ..s }), None);
        let b = Audit::build(&f, &[Event { at: 4500, ..s }, s, w, release, top]);
        assert!(b.links[1].signal.is_none());
        for e in [Event { c: 258, ..top }, Event { a: 25000, ..top }] {
            assert!(Audit::build(&f, &[release, e]).links[0].signal.is_none());
        }
    }
    #[test]
    fn sender_batch_needs_a_prior_close_and_reports_only_the_wait_overlap() {
        let end = Event {
            at: 90,
            tid: 5,
            kind: "commands",
            a: 7,
            b: 1,
            c: 900,
            ..Default::default()
        };
        let r = Event {
            at: 30,
            kind: "reset",
            ..end
        };
        let prior = Event { at: 2, ..end };
        let signal = Event {
            at: 100,
            kind: "eventset",
            ..end
        };
        assert_eq!(largest_batch(&[r, end], signal, 60), None);
        assert_eq!(largest_batch(&[prior, r, r, end], signal, 60), None);
        assert_eq!(
            largest_batch(&[prior, r, Event { a: 8, ..end }], signal, 60),
            None
        );
        assert_eq!(largest_batch(&[prior, r, end], signal, 95), None);
        assert_eq!(
            largest_batch(&[prior, r, end], Event { at: 80, ..signal }, 60),
            None
        );
        let next = Event { at: 92, ..r };
        let small = Event {
            at: 98,
            c: 2,
            ..end
        };
        assert_eq!(
            largest_batch(
                &[prior, r, Event { tid: 6, ..r }, end, next, small],
                signal,
                60
            ),
            Some(Batch {
                draws: 1,
                dispatches: 900,
                span: 60,
                overlap: 30
            })
        );
    }

    #[test]
    fn samples_are_sender_local_and_ties_are_not_claimed() {
        let sender = Event { at: 50, tid: 3, ..Default::default() };
        let sample = Event { at: 20, kind: "sample", a: 3, b: 42, ..Default::default() };
        let other = Event { b: 43, ..sample };
        let samples = sender_samples(&[sample, sample, Event { a: 5, ..sample },
            Event { at: 51, ..sample }], sender);
        assert_eq!(samples.total, 2);
        assert_eq!(samples.peak, Some((42, 2)));
        assert_eq!(sender_samples(&[sample, other, sample, other], sender).peak, None);
    }

    #[test]
    fn missing_offsets_do_not_make_a_hotspot() {
        let sender = Event { at: 25, tid: 6, ..Default::default() };
        let module = Event { at: 10, kind: "sample", a: 6, b: 80 << 32, ..Default::default() };
        let unknown = Event { b: (u64::from(u16::MAX) << 32) | 11, ..module };
        let valid = Event { b: 17, ..module };
        let samples = sender_samples(&[module, module, unknown, unknown, valid], sender);
        assert_eq!(samples.total, 1);
        assert_eq!(samples.unlocated, 4);
        assert_eq!(samples.peak, None);
    }

    #[test]
    fn last_sender_keeps_the_caller_without_inventing_a_driver_offset() {
        let signal = Event { tid: 3, at: 29999, kind: "eventset", a: 7, ..Default::default() };
        let sample = Event { tid: 5, at: 29733, kind: "sample", a: 3, b: 80 << 32, c: 123, ..Default::default() };
        let mut audit = Audit::default();
        audit.trace(1, 0, 60000, 0, &[
            sample, Event { at: 29734, a: 2, ..sample }, signal,
            Event { at: 30000, c: 456, ..sample },
            Event { tid: 1, at: 30001, kind: "wait", a: 29000, b: 7, ..Default::default() },
        ]);
        let mut json = Vec::new();
        audit.json(&mut json).unwrap();
        assert!(String::from_utf8(json).unwrap().contains(
            r#""last_sender_sample":{"before_signal_us":266,"module":80,"rva":null,"caller_rva":123}"#));
    }

    #[test]
    fn longest_path_stays_in_its_own_branch() {
        let wait = Event { tid: 1, at: 30000, kind: "wait", a: 29000, b: 7, ..Default::default() };
        let signal = Event { tid: 3, at: 29999, kind: "eventset", a: 7, ..Default::default() };
        let mut a = Audit::default();
        a.trace(1, 0, 60000, 0, &[
            Event { tid: 3, at: 25000, a: 4000, b: 8, ..wait },
            signal, wait,
            Event { tid: 4, at: 48000, a: 9000, b: 9, ..wait },
            Event { tid: 4, at: 49999, ..signal },
            Event { at: 50000, a: 12000, ..wait },
        ]);
        assert_eq!(a.longest_path(), vec![0, 1]);
        assert!(a.summary().contains("handle 8"));
        assert!(!a.summary().contains("handle 9"));
    }

    #[test]
    fn call_overlap_clips_to_frame_and_keeps_unknown_codes() {
        let ret = Event { tid: 1, at: 50000, kind: "returned", ..Default::default() };
        let call = Event { kind: "call", at: 31000, a: 30000, b: 4, ..ret };
        let f = super::super::measure(Event { at: 10000, ..ret }, ret, &[
            call, Event { tid: 2, at: 49000, a: 43000, ..call },
        ]);
        assert_eq!(f.longest_call.unwrap().a, 21000);
        assert!(super::super::lead(&f).contains("frame event poll"));
        assert_eq!(super::super::call_name(300), "call code 300");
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
