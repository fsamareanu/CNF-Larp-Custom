//! Title history resets and independently logged control changes.
//! Associate by time in a present interval, never by the size of a hitch.
use super::{Event, Frame};
use std::io::{self, BufRead, Write};

#[derive(Debug)]
struct Trigger {
    mode: String,
    end_us: u64,
    interval_us: u64,
    truncated: bool,
}

impl Trigger {
    fn parse(text: &str) -> Option<Self> {
        let mut parts = text.split_whitespace();
        let mode = parts.next()?;
        if !matches!(mode, "manual" | "gameplay" | "present" | "dlss" | "hitch") {
            return None;
        }
        let end_us = parts.next()?.parse().ok()?;
        let interval_us = parts.next()?.parse().ok()?;
        let truncated = parts.next()?.parse().ok()?;
        if parts.next().is_some() || interval_us > end_us || (mode == "hitch") != (interval_us != 0)
        {
            return None;
        }
        Some(Self {
            mode: mode.to_string(),
            end_us,
            interval_us,
            truncated,
        })
    }
}

#[derive(Default)]
pub(super) struct Timeline {
    trigger: Option<Trigger>,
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

    pub(super) fn read_trigger(&mut self, csv: &std::path::Path) -> io::Result<()> {
        match std::fs::read_to_string(csv.with_file_name("trigger.txt")) {
            Ok(text) => {
                self.trigger = Some(Trigger::parse(&text).ok_or_else(|| {
                    io::Error::new(io::ErrorKind::InvalidData, "invalid recorder trigger.txt")
                })?);
                Ok(())
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(e),
        }
    }

    pub(super) fn default_skip_ms(&self) -> u64 {
        if self.trigger.as_ref().is_some_and(|t| t.mode != "dlss") {
            0
        } else {
            3000
        }
    }

    pub(super) fn read_log(&mut self, log: impl BufRead) -> io::Result<()> {
        const DAY: u64 = 86_400_000_000;
        let mut origins = Vec::new();
        let mut legacy = Vec::new();
        let mut controls = Vec::new();
        for line in log.lines() {
            let line = line?;
            let Some(now) = clock(&line) else { continue };
            if let Some((_, tail)) = line.split_once("Recorder clock: ") {
                let Some((mode, elapsed)) = tail.split_once(" elapsed_us=") else {
                    return Ok(());
                };
                if self.trigger.as_ref().is_some_and(|t| t.mode != mode) {
                    return Ok(());
                }
                let Ok(us) = elapsed.trim().parse::<i64>() else {
                    return Ok(());
                };
                origins
                    .push((now as i64 - us.rem_euclid(DAY as i64)).rem_euclid(DAY as i64) as u64);
                continue;
            }
            if line.contains("DLSS: feature made") {
                legacy.push(now);
                continue;
            }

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
            controls.push((now, kind));
        }
        let start = match (origins.as_slice(), legacy.as_slice()) {
            ([start], _) => *start,
            ([], [start]) if self.trigger.is_none() => *start,
            _ => return Ok(()),
        };
        self.controls = controls
            .into_iter()
            .map(|(now, kind)| ((now + DAY - start) % DAY, kind))
            .filter(|(at, _)| *at < DAY / 2)
            .collect();
        self.anchored = true;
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
        if let Some(t) = &self.trigger {
            writeln!(
                out,
                "<h2>Capture trigger</h2><p>Mode <strong>{}</strong></p>",
                t.mode
            )?;
            if t.mode == "hitch" {
                write!(
                    out,
                    "<p>Present interval {:.3} ms ending at {:.6} s from arming. ",
                    super::ms(t.interval_us),
                    t.end_us as f64 / 1e6
                )?;
                match rows
                    .iter()
                    .find(|f| f.hi == t.end_us && f.us() == t.interval_us)
                {
                    Some(f) if f.us() > super::SLOW || Some(f.id) == focus || f.id == worst => {
                        write!(out, "<a href='#f{}'>Frame {}</a>", f.id, f.id)?
                    }
                    Some(f) => write!(out, "Frame {}", f.id)?,
                    None => write!(out, "No matching complete interval in this selection.")?,
                }
                writeln!(out, "</p>")?;
                if t.truncated {
                    writeln!(
                        out,
                        "<p>History reached capacity while armed. Earlier events may be missing.</p>"
                    )?;
                }
            }
        }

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
                "<p>Control events use log time relative to the recorder clock or legacy DLSS origin. Their frame alignment is approximate. Seat and menu changes are context only.</p>"
            )?;
        } else {
            writeln!(
                out,
                "<p>Director and control events unavailable. Use the matching play.log with an unambiguous recorder clock as input.</p>"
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
        if let Some(t) = &self.trigger {
            let matched = rows
                .iter()
                .find(|f| f.hi == t.end_us && f.us() == t.interval_us);
            let frame = matched.map_or_else(|| "null".to_string(), |f| f.id.to_string());
            writeln!(
                out,
                r#""trigger":{{"mode":"{}","end_us":{},"interval_us":{},"frame":{},"prebuffer_truncated":{}}},"#,
                t.mode, t.end_us, t.interval_us, frame, t.truncated
            )?;
        } else {
            writeln!(out, r#""trigger":null,"#)?;
        }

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

#[test]
fn trigger_clock_precedes_legacy_and_includes_events_before_log_flush() {
    let mut t = Timeline::default();
    assert_eq!(t.default_skip_ms(), 3000);
    t.trigger = Trigger::parse("gameplay 0 0 false");
    assert_eq!(t.default_skip_ms(), 0);
    t.read_log(b"2026-01-01T00:00:00.00Z DLSS: feature made\n2026-01-01T00:00:01.005Z cinematic camera changed cinematic=false\n2026-01-01T00:00:01.020Z Recorder clock: gameplay elapsed_us=20000\n".as_slice()).unwrap();
    assert_eq!(t.controls, [(5000, "Director to gameplay")]);
    assert!(Trigger::parse("<script> 0 0 false").is_none());
    assert!(Trigger::parse("hitch 25 90 false").is_none());
}

#[test]
fn manual_delay_and_hitch_metadata_are_respected() {
    let mut t = Timeline::default();
    t.trigger = Trigger::parse("manual 0 0 false");
    t.read_log(b"2026-01-01T23:59:59.9Z Recorder clock: manual elapsed_us=-100000\n2026-01-02T00:00:00.01Z cinematic camera changed cinematic=false\n".as_slice()).unwrap();
    assert_eq!(t.controls, [(10000, "Director to gameplay")]);
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n40001,2,7,0,returned,0,0,0\n0,0,0,0,complete,2,0,1024\n",
        super::HEADER
    );
    let (rows, _, _) = super::collect(data.as_bytes()).unwrap();
    t.trigger = Trigger::parse("hitch 40001 40000 true");
    let mut html = Vec::new();
    t.html(&mut html, &rows, None, 2).unwrap();
    let text = String::from_utf8(html).unwrap();
    assert!(
        text.contains("#f2") && text.contains("40.000 ms") && text.contains("reached capacity")
    );
    let mut json = Vec::new();
    t.json(&mut json, &rows).unwrap();
    assert!(
        String::from_utf8(json)
            .unwrap()
            .contains(r#""interval_us":40000,"frame":2,"prebuffer_truncated":true"#)
    );
}
