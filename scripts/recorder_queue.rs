//! Join captured FIFO tickets across Present boundaries. A worker publishes its
//! completion before emitting the finished row, so timestamps alone cannot join it.
use super::{Event, Frame, PHASES, ms};
use std::{
    collections::BTreeMap,
    io::{self, Write},
};

#[derive(Default)]
pub(super) struct Ledger {
    batches: BTreeMap<u64, Event>,
    finishes: BTreeMap<u64, Event>,
    phases: BTreeMap<u64, Event>,
    queue: BTreeMap<u64, u64>,
    lists: BTreeMap<u64, Vec<(u64, u64)>>,
}

impl Ledger {
    pub(super) fn note(&mut self, e: Event) {
        match e.kind {
            "batch" => {
                self.batches.insert(e.a, e);
            }
            "finished" => {
                self.finishes.insert(e.b, e);
            }
            "queued" => {
                self.queue.insert(e.a, e.b);
            }
            "phase" => {
                if self.phases.get(&e.a).is_none_or(|old| old.c < e.c) {
                    self.phases.insert(e.a, e);
                }
            }
            "ticketlist" => {
                self.lists.entry(e.a).or_default().push((e.c, e.b));
            }
            _ => {}
        }
    }
    fn covering(&self, ticket: u64) -> Option<&Event> {
        let (_, batch) = self.batches.range(ticket..).next()?;
        (ticket > 0 && batch.b > 0 && batch.b <= batch.a && batch.a - ticket < batch.b)
            .then_some(batch)
    }
    pub(super) fn show(&self, out: &mut impl Write, f: &Frame) -> io::Result<()> {
        let Some(d) = f.drain else { return Ok(()) };
        let reason = match d.c {
            0 => "Present",
            1 => "Fence",
            2 => "Release",
            _ => "Other",
        };
        writeln!(
            out,
            "<h3>Submission queue</h3><p><a href='objects.html#drain'>{reason} drain</a> · {:.3} ms waiting through <a href='objects.html#ticket'>ticket {}</a>. Earlier batches may account for part of the wait.</p>",
            ms(d.a),
            d.b
        )?;
        let Some(b) = self.covering(d.b) else {
            return writeln!(
                out,
                "<p>Completion batch unavailable. The target may lie outside the window.</p>"
            );
        };
        let first = b.a - b.b + 1;
        // Finished is emitted just after publication. Use the measured run span as
        // an estimate, clip it to the drain and keep the FIFO order, including merged work.
        let lo = d.at.saturating_sub(d.a);
        let mut preceding = vec![];
        for (&ticket, done) in self.finishes.range(..first).rev() {
            if done.at <= lo {
                break;
            }
            let overlap = done
                .at
                .min(d.at)
                .saturating_sub(done.at.saturating_sub(done.a).max(lo));
            if overlap == 0 {
                continue;
            }
            preceding.push((ticket, done, overlap));
            if preceding.len() == 32 {
                break;
            }
        }
        if !preceding.is_empty() {
            writeln!(
                out,
                "<p>Earlier work during this drain · last {} overlapping batches. Estimated overlap uses the completion timestamp. Stage time covers the full batch.</p><table><tr><th><a href='objects.html#ticket'>Last ticket</a></th><th><a href='objects.html#list'>Lists</a></th><th>Run</th><th>Overlap</th><th><a href='objects.html#stage'>Largest stage</a></th></tr>",
                preceding.len()
            )?;
            for (ticket, done, overlap) in preceding.into_iter().rev() {
                let stage = self
                    .phases
                    .get(&ticket)
                    .map(|p| {
                        format!(
                            "{} · {:.3} ms",
                            PHASES
                                .split_whitespace()
                                .nth(p.b as usize)
                                .unwrap_or("Unknown"),
                            p.c as f64 / 1e6
                        )
                    })
                    .unwrap_or_else(|| "Unmeasured".into());
                let mut lists = "Unknown".to_string();
                if let Some(batch) = self.covering(ticket).filter(|batch| batch.a == ticket) {
                    lists = batch.c.to_string();
                    let mut names = vec![];
                    for (id, v) in self.lists.range(ticket - batch.b + 1..=ticket) {
                        for (slot, list) in v.iter().take(128 - names.len()) {
                            names.push(format!("ticket {id} slot {slot} · list {list:x}"));
                        }
                    }
                    if !names.is_empty() {
                        lists = format!(
                            "<details><summary>{lists}</summary><a href='objects.html#list'>Captured identities (up to 128)</a><br>{}</details>",
                            names.join("<br>")
                        );
                    }
                }
                writeln!(
                    out,
                    "<tr><td><a href='objects.html#ticket'>{ticket}</a></td><td>{lists}</td><td>{:.3} ms</td><td>{:.3} ms</td><td><a href='objects.html#stage'>{stage}</a></td></tr>",
                    ms(done.a),
                    ms(overlap)
                )?;
            }
            writeln!(out, "</table>")?;
        }

        writeln!(
            out,
            "<p>Batch {}–{} · {} lists · <a href='objects.html#thread'>worker {}</a>.</p>",
            first, b.a, b.c, b.tid
        )?;
        if let Some(done) = self.finishes.get(&b.a) {
            writeln!(
                out,
                "<p>First call queued for {:.3} ms. Worker ran for {:.3} ms. These intervals can overlap the drain.</p>",
                ms(done.c),
                ms(done.a)
            )?;
        }
        if let Some(stage) = self.phases.get(&b.a) {
            let name = PHASES
                .split_whitespace()
                .nth(stage.b as usize)
                .unwrap_or("Unknown");
            writeln!(
                out,
                "<p>Largest worker stage · <a href='objects.html#stage'>{name}</a> · {:.3} ms</p>",
                stage.c as f64 / 1e6
            )?;
        }
        let mut count = 0;
        let mut names = vec![];
        for (ticket, lists) in self.lists.range(first..=b.a) {
            count += lists.len();
            for &(slot, id) in lists.iter().take(12 - names.len()) {
                names.push(format!("ticket {ticket} slot {slot} · list {id:x}"));
            }
        }
        if let Some(n) = self.queue.get(&d.b) {
            writeln!(
                out,
                "<p>Pending calls when the target entered the queue · {n}</p>"
            )?;
        }
        if count > 0 {
            writeln!(
                out,
                "<details><summary>{count} list links · first {} shown</summary><p><a href='objects.html#list'>List identities</a> are scoped to this submission.</p>",
                names.len()
            )?;
            for name in names {
                writeln!(out, "<div><a href='objects.html#list'>{name}</a></div>")?;
            }
            writeln!(out, "</details>")?;
        } else if b.c != 0 {
            writeln!(
                out,
                "<p>List identities absent. Enable listlinks on a supporting build.</p>"
            )?;
        }
        Ok(())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn earlier_batch_is_clipped_to_the_drain() {
        let mut l = Ledger::default();
        for (kind, a, b, c) in [
            ("batch", 5, 1, 0),
            ("batch", 4, 1, 32),
            ("finished", 7400, 4, 900),
            ("phase", 4, 19, 7000000),
        ] {
            l.note(Event {
                kind,
                a,
                b,
                c,
                at: 9000,
                ..Default::default()
            });
        }
        let mut bytes = Vec::new();
        l.show(
            &mut bytes,
            &Frame {
                drain: Some(Event {
                    at: 10000,
                    a: 3000,
                    b: 5,
                    ..Default::default()
                }),
                ..Default::default()
            },
        )
        .unwrap();
        let html = String::from_utf8(bytes).unwrap();
        assert!(html.contains("Most · 7.000 ms"));
        assert!(html.contains("2.000 ms"));
    }
    #[test]
    fn merged_batch_has_an_exact_lower_bound() {
        let mut l = Ledger::default();
        l.note(Event {
            kind: "batch",
            a: 74,
            b: 3,
            ..Default::default()
        });
        assert!(l.covering(71).is_none());
        assert!(l.covering(72).is_some());
        assert!(l.covering(74).is_some());
        assert!(l.covering(75).is_none());
    }
    #[test]
    fn join_crosses_frame_and_uses_ticket_not_timestamp() {
        let mut l = Ledger::default();
        let d = Event {
            kind: "drain",
            b: 9,
            at: 1200,
            ..Default::default()
        };
        for (kind, a, b, c) in [
            ("batch", 10, 2, 1),
            ("finished", 2100, 10, 600),
            ("phase", 10, 10, 350000),
            ("ticketlist", 9, 255, 0),
        ] {
            l.note(Event {
                kind,
                a,
                b,
                c,
                at: 1300,
                ..Default::default()
            });
        }
        let mut bytes = vec![];
        l.show(
            &mut bytes,
            &Frame {
                drain: Some(d),
                ..Default::default()
            },
        )
        .unwrap();
        let html = String::from_utf8(bytes).unwrap();
        for s in ["ticket 9 slot 0 · list ff", "0.350 ms", "2.100 ms"] {
            assert!(html.contains(s));
        }
    }
}
