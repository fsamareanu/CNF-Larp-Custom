//! First-use spans and overlapping makers of the same pending object.
use super::{Event, Frame};
use std::{collections::BTreeMap, io::Write};

pub(super) struct Wait {
    pub event: Event,
    maker: Option<Event>,
    declared: Option<u64>,
    bound: Option<u64>,
}

impl Wait {
    pub fn new(event: Event) -> Self {
        Self { event, maker: None, declared: None, bound: None }
    }
}

// Completion may cross a Present return. An address or a key on its own
// is insufficient, and a driver blob can serve more than one pending PSO.
// These are observations at a matching address, not proof of ownership.
// Count only a unique preceding marker per type. Repeated wrappers can
// share a pending object, so never guess between competing markers.
fn lead(events: &[Event], kind: &str, wait: Event) -> Option<u64> {
    let start = wait.at.checked_sub(wait.a)?;
    let mut candidates = events.iter().filter(|e| e.kind == kind && e.at <= start);
    let first = candidates.next()?;
    candidates.next().is_none().then_some(start - first.at)
}

pub(super) fn join(rows: &mut [Frame], lifecycle: &[Event]) {
    let mut markers = BTreeMap::<u64, Vec<Event>>::new();
    for &e in lifecycle.iter().filter(|e| e.c != 0) {
        markers.entry(e.c).or_default().push(e);
    }
    let mut makers = BTreeMap::<_, Vec<Event>>::new();
    for &event in rows.iter().flat_map(|f| &f.makers) {
        makers.entry((event.b, event.c)).or_default().push(event);
    }
    for wait in rows.iter_mut().flat_map(|f| &mut f.pending) {
        let e = wait.event;
        if let Some(events) = markers.get(&e.c) {
            wait.declared = lead(events, "psodeclare", e);
            wait.bound = lead(events, "psofirst", e);
        }
        let Some(group) = makers.get(&(e.b, e.c)) else {
            continue;
        };
        let mut overlaps = group.iter().filter(|m| {
            e.a != 0
                && m.a != 0
                && m.at > e.at.saturating_sub(e.a)
                && e.at > m.at.saturating_sub(m.a)
        });
        if let Some(&first) = overlaps.next() {
            if overlaps.next().is_none() {
                wait.maker = Some(first);
            }
        }
    }
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    if f.pending.is_empty() {
        return Ok(());
    }
    writeln!(
        out,
        "<h3>Pipeline first use</h3><p>Time in the wait path can include inline creation. Maker durations overlap. Each row belongs to the interval where the wait ended. Lead times use unique earlier markers at the same pending address. Address reuse is possible.</p><table><tr><th>Pending key</th><th>Thread</th><th>Wait path</th><th>Overlapping maker</th><th>Declaration lead</th><th>First bind lead</th></tr>"
    )?;
    for w in &f.pending {
        let e = w.event;
        let label = |value: Option<u64>| value.map_or_else(|| "No unique earlier marker".into(), |us| format!("{us} µs"));
        let declared = label(w.declared);
        let bound = label(w.bound);
        let who = match w.maker {
            Some(m) => format!(
                "{} {} · {:.3} ms",
                if m.tid == e.tid {
                    "Inline on"
                } else {
                    "Thread"
                },
                m.tid,
                m.a as f64 / 1000.0
            ),
            None => "No unique overlapping maker recorded".to_owned(),
        };
        writeln!(
            out,
            "<tr><td>{:016x}</td><td>{}</td><td>{:.3} ms</td><td>{who}</td><td>{declared}</td><td>{bound}</td></tr>",
            e.b,
            e.tid,
            e.a as f64 / 1000.0
        )?;
    }
    writeln!(out, "</table>")
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    write!(out, r#","pipeline_first_use":["#)?;
    for (i, w) in f.pending.iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        let e = w.event;
        write!(
            out,
            r#"{{"key":"{:016x}","thread":{},"end_us":{},"wait_path_us":{},"maker":"#,
            e.b, e.tid, e.at, e.a
        )?;
        if let Some(m) = w.maker {
            write!(
                out,
                r#"{{"thread":{},"end_us":{},"duration_us":{},"inline":{}}}"#,
                m.tid,
                m.at,
                m.a,
                m.tid == e.tid
            )?;
        } else {
            write!(out, "null")?;
        }
        write!(out, r#","declaration_lead_us":{},"first_bind_lead_us":{}}}"#,
            super::recorder_json::number(w.declared), super::recorder_json::number(w.bound))?;
    }
    write!(out, "]")
}

#[test]
fn cross_frame_matches_require_identity_and_overlap() {
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n40000,2,8,0,psowait,30000,55,99\n41000,2,7,0,returned,0,0,0\n42000,3,9,0,psomake,39000,55,99\n43000,3,4,0,psomake,40000,55,11\n45000,3,4,0,psomake,40000,56,99\n46000,3,4,0,psomake,6000,55,99\n50000,3,7,0,returned,0,0,0\n0,0,0,0,complete,8,0,256\n",
        super::HEADER
    );
    let (rows, _, _) = super::collect(data.as_bytes()).unwrap();
    let mut out = Vec::new();
    show(&mut out, &rows[0]).unwrap();
    assert!(
        String::from_utf8(out)
            .unwrap()
            .contains("Thread 9 · 39.000 ms")
    );
    let mut out = Vec::new();
    json(&mut out, &rows[0]).unwrap();
    assert!(
        String::from_utf8(out)
            .unwrap()
            .contains(r#""maker":{"thread":9,"end_us":42000,"duration_us":39000,"inline":false}"#)
    );
}

#[test]
fn leads_require_an_unambiguous_preceding_marker() {
    let wait = Event { at: 100, a: 20, ..Event::default() };
    let mut marks = [Event { at: 50, kind: "psofirst", ..Event::default() }; 2];
    assert_eq!(lead(&marks, "psofirst", wait), None);
    marks[0].at = 81;
    assert_eq!(lead(&marks, "psofirst", wait), Some(30));
    assert_eq!(lead(&marks, "psodeclare", wait), None);
}
