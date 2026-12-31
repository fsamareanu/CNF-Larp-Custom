//! Title history resets and independently logged control changes.
//! Associate by time in a present interval, never by the size of a hitch.
use super::{Event, Frame};
use std::io::{self, BufRead, Write};

#[derive(Default)]
pub(super) struct Timeline {
    samples: Vec<Event>,
    controls: Vec<(u64, &'static str)>,
    anchored: bool,
}

struct Mark<'a> {
    at: u64,
    kind: &'static str,
    frame: &'a Frame,
}

// UTC logger timestamps. Only the clock difference within a single run is
// needed. A capture crossing midnight wraps once.
fn clock(line: &str) -> Option<u64> {
    let stamp = line
        .split_whitespace()
        .next()?
        .split_once('T')?
        .1
        .strip_suffix('Z')?;
    let (time, fraction) = stamp.split_once('.')?;
    let mut fields = time.split(':');
    let h: u64 = fields.next()?.parse().ok()?;
    let m: u64 = fields.next()?.parse().ok()?;
    let s: u64 = fields.next()?.parse().ok()?;
    if h >= 24
        || m >= 60
        || s >= 60
        || fields.next().is_some()
        || !(1..=9).contains(&fraction.len())
        || !fraction.bytes().all(|c| c.is_ascii_digit())
    {
        return None;
    }
    let us = format!("{fraction:0<6}").get(..6)?.parse::<u64>().ok()?;
    Some(((h * 60 + m) * 60 + s) * 1_000_000 + us)
}

impl Timeline {
    pub(super) fn note(&mut self, e: Event) {
        if e.kind == "view" {
            self.samples.push(e);
        }
    }

    pub(super) fn read_log(&mut self, log: impl BufRead) -> io::Result<()> {
        let mut origin = None;
        for line in log.lines() {
            let line = line?;
            let Some(now) = clock(&line) else { continue };
            if line.contains("DLSS: feature made") {
                if origin.is_some() {
                    // Multiple origins make alignment ambiguous. Keep recorder events only.
                    self.controls.clear();
                    return Ok(());
                }
                origin = Some(now);
                continue;
            }
            let Some(start) = origin else { continue };
            let kind = if line.contains("cinematic camera changed cinematic=false") {
                "Director to gameplay"
            } else if line.contains("cinematic camera changed cinematic=true") {
                "Director to cinematic"
            } else if line.contains("vehicle controls: seat changed") {
                "Seat change (context)"
            } else if line.contains("pause / shop menu state changed") {
                "Menu change (context)"
            } else if line.contains("loading: the title's loading screen is gone") {
                "Loading screen ended"
            } else {
                continue;
            };
            self.controls
                .push(((now + 86_400_000_000 - start) % 86_400_000_000, kind));
        }
        self.anchored = origin.is_some();
        Ok(())
    }

    fn marks<'a>(&self, rows: &'a [Frame]) -> Vec<Mark<'a>> {
        let resets = self
            .samples
            .iter()
            .filter(|e| e.a == 1)
            .map(|e| (e.at, "Title history reset"));
        let mut marks = Vec::new();
        for (at, kind) in resets.chain(self.controls.iter().copied()) {
            let i = rows.partition_point(|row| row.hi < at);
            if let Some(frame) = rows.get(i).filter(|row| row.lo < at) {
                marks.push(Mark { at, kind, frame });
            }
        }
        marks.sort_by_key(|m| m.at);
        marks
    }

    fn count(&self, rows: &[Frame]) -> usize {
        self.samples
            .iter()
            .filter(|e| rows[0].lo < e.at && e.at <= rows[rows.len() - 1].hi)
            .count()
    }

    pub(super) fn html(
        &self,
        out: &mut impl Write,
        rows: &[Frame],
        focus: Option<u64>,
        worst: u64,
    ) -> io::Result<()> {
        let marks = self.marks(rows);
        let n = self.count(rows);
        writeln!(out, "<h2>Transitions and camera history</h2>")?;
        if n == 0 {
            writeln!(
                out,
                "<p>Title resets were not measured in this interval.</p>"
            )?;
        } else {
            let resets = marks
                .iter()
                .filter(|m| m.kind == "Title history reset")
                .count();
            writeln!(
                out,
                "<p>{resets} title reset requests across {n} upscaler dispatches. A reset can accompany a camera cut. It does not prove a visible cut or explain a slow frame.</p>"
            )?;
        }
        if self.anchored {
            writeln!(
                out,
                "<p>Control events use log time relative to DLSS creation. Their frame alignment is approximate. Seat and menu changes are context only.</p>"
            )?;
        } else {
            writeln!(
                out,
                "<p>Director and control events unavailable. Use the matching play.log with one DLSS creation as input.</p>"
            )?;
        }
        if marks.is_empty() {
            return Ok(());
        }
        writeln!(
            out,
            "<details><summary>{} markers in the selected interval · no frames excluded</summary><table><tr><th>Time (s)</th><th>Event</th><th>Present frame</th><th>Interval (ms)</th></tr>",
            marks.len()
        )?;
        for m in marks {
            let id = m.frame.id;
            let link = if m.frame.us() > super::SLOW || Some(id) == focus || id == worst {
                format!("<a href='#f{id}'>{id}</a>")
            } else {
                id.to_string()
            };
            writeln!(
                out,
                "<tr><td>{:.6}</td><td>{}</td><td>{link}</td><td>{:.3}</td></tr>",
                m.at as f64 / 1e6,
                m.kind,
                super::ms(m.frame.us())
            )?;
        }
        writeln!(out, "</table></details>")
    }

    pub(super) fn json(&self, out: &mut impl Write, rows: &[Frame]) -> io::Result<()> {
        write!(
            out,
            r#""transitions":{{"dispatch_samples":{},"log_aligned":{},"markers":["#,
            self.count(rows),
            self.anchored
        )?;
        for (i, m) in self.marks(rows).iter().enumerate() {
            if i != 0 {
                write!(out, ",")?;
            }
            write!(
                out,
                r#"{{"at_us":{},"kind":"{}","frame":{},"interval_us":{}}}"#,
                m.at,
                m.kind,
                m.frame.id,
                m.frame.us()
            )?;
        }
        writeln!(out, "]}},")
    }
}

#[test]
fn log_markers_cross_midnight_and_reject_ambiguous_origins() {
    let mut t = Timeline::default();
    let log = "2026-01-01T23:59:59.900Z DLSS: feature made\n2026-01-02T00:00:00.01Z cinematic camera changed cinematic=false\n";
    t.read_log(log.as_bytes()).unwrap();
    assert_eq!(t.controls, [(110000, "Director to gameplay")]);
    let mut ambiguous = Timeline::default();
    ambiguous.read_log(log.repeat(2).as_bytes()).unwrap();
    assert!(ambiguous.controls.is_empty() && !ambiguous.anchored);
}
