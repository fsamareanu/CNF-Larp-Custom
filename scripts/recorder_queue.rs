//! Join captured FIFO tickets across Present boundaries. A worker publishes its
//! completion before emitting the finished row, so timestamps alone cannot join it.
use super::{Event, Frame, PHASES, ms};
use std::{
    collections::BTreeMap,
    io::{self, Write},
};

#[derive(Default)]
pub(super) struct Ledger {
    pub(super) coverage: super::Coverage,
    batches: BTreeMap<u64, Event>,
    finishes: BTreeMap<u64, Event>,
    phases: BTreeMap<u64, Event>,
    stage_ns: BTreeMap<u64, u64>,
    queue: BTreeMap<u64, u64>,
    lists: BTreeMap<u64, Vec<(u64, u64)>>,
}

impl Ledger {
    // submitzones switches a single active clock. Its exclusive stage totals
    // cover the whole batch, even when only the tail overlaps a drain.
    fn coverage(&self, ticket: u64, run_us: u64) -> String {
        let Some(&ns) = self.stage_ns.get(&ticket) else {
            return "No value recorded for this metric".into();
        };
        let run_ns = run_us.saturating_mul(1000);
        // Worker runtime is truncated to microseconds.
        if ns > run_ns.saturating_add(999) {
            return "Stage totals exceed runtime. Check capture integrity.".into();
        }
        format!(
            "{:.3} ms measured · {:.3} ms outside recorded stages",
            ns as f64 / 1e6,
            run_ns.saturating_sub(ns) as f64 / 1e6
        )
    }

    pub(super) fn summary(&self, out: &mut impl Write, f: &Frame, id: u64) -> io::Result<()> {
        if let Some(batch) = self.covering(id) {
            writeln!(
                out,
                "<p>Batch {}–{} · {} lists · worker {}</p>",
                batch.a - batch.b + 1,
                batch.a,
                batch.c,
                f.object("thread", batch.tid)
            )?;
            if let Some(done) = self.finishes.get(&batch.a) {
                writeln!(
                    out,
                    "<p>First ticket queued {:.3} ms · whole batch ran {:.3} ms. These are batch timings, not individual list timings.</p>",
                    ms(done.c),
                    ms(done.a)
                )?;
                writeln!(out, "<p>{}</p>", self.coverage(batch.a, done.a))?;
            }
        }
        Ok(())
    }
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
                let total = self.stage_ns.entry(e.a).or_default();
                *total = total.saturating_add(e.c);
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
            "<h3>Submission queue</h3><p>{reason} drain · {:.3} ms waiting through ticket {}. Earlier batches may account for part of the wait.</p>",
            ms(d.a),
            f.object("ticket", d.b)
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
                "<p>Earlier work during this drain · last {} overlapping batches. Estimated overlap uses the completion timestamp. Stage time covers the full batch. Time outside recorded stages can include waits, uninstrumented work or missing events.</p><table><tr><th>Last ticket</th><th>Lists</th><th>Run</th><th>Overlap</th><th>Largest stage</th><th>Full batch coverage</th></tr>",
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
                            names.push(format!(
                                "ticket {} slot {slot} · list {}",
                                f.object("ticket", *id),
                                f.object("list", *list)
                            ));
                        }
                    }
                    if !names.is_empty() {
                        lists = format!(
                            "<details><summary>{lists}</summary>Captured identities (up to 128)<br>{}</details>",
                            names.join("<br>")
                        );
                    }
                }
                writeln!(
                    out,
                    "<tr><td>{}</td><td>{lists}</td><td>{:.3} ms</td><td>{:.3} ms</td><td>{stage}</td><td>{}</td></tr>",
                    f.object("ticket", ticket),
                    ms(done.a),
                    ms(overlap),
                    self.coverage(ticket, done.a)
                )?;
            }
            writeln!(out, "</table>")?;
        }

        writeln!(
            out,
            "<p>Batch {}–{} · {} lists · worker {}.</p>",
            f.object("ticket", first),
            f.object("ticket", b.a),
            b.c,
            f.object("thread", b.tid)
        )?;
        if let Some(done) = self.finishes.get(&b.a) {
            writeln!(
                out,
                "<p>First call queued for {:.3} ms. Worker ran for {:.3} ms. These intervals can overlap the drain.</p>",
                ms(done.c),
                ms(done.a)
            )?;
            writeln!(out, "<p>{}</p>", self.coverage(b.a, done.a))?;
        }
        if let Some(stage) = self.phases.get(&b.a) {
            let name = PHASES
                .split_whitespace()
                .nth(stage.b as usize)
                .unwrap_or("Unknown");
            writeln!(
                out,
                "<p>Largest worker stage · {name} · {:.3} ms</p>",
                stage.c as f64 / 1e6
            )?;
        }
        let mut count = 0;
        let mut names = vec![];
        for (ticket, lists) in self.lists.range(first..=b.a) {
            count += lists.len();
            for &(slot, id) in lists.iter().take(12 - names.len()) {
                names.push(format!(
                    "ticket {} slot {slot} · list {}",
                    f.object("ticket", *ticket),
                    f.object("list", id)
                ));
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
                "<details><summary>{count} list links · first {} shown</summary><p>List identities are scoped to this submission.</p>",
                names.len()
            )?;
            for name in names {
                writeln!(out, "<div>{name}</div>")?;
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
            ("phase", 4, 20, 150000),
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
        assert!(html.contains("7.150 ms measured · 0.250 ms outside recorded stages"));
        assert!(html.contains("2.000 ms"));
    }
    #[test]
    fn coverage_handles_missing_data_and_truncated_runtime() {
        let mut l = Ledger::default();
        assert!(l.coverage(7, 12).contains("No value recorded"));
        l.stage_ns.insert(7, 12999);
        assert!(l.coverage(7, 12).contains("0.000 ms outside"));
        assert!(l.coverage(7, 11).contains("exceed runtime"));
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
        for s in ["#ticket-9", "#list-255", "0.350 ms", "2.100 ms"] {
            assert!(html.contains(s));
        }
    }
}
