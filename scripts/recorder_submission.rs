use super::{Frame, ms};

// RecorderMain writes the host's WHY_* discriminator into relay field B.
// Keep the numeric code for new conditions. The queue limit is build-specific.
pub(super) fn reason(id: u64) -> &'static str {
    match id {
        2 => "Synchronous submission or present",
        3 => "Replaced alias pool views",
        4 => "Memory value",
        5 => "Memory changed under shader writes",
        6 => "Title memory read",
        7 => "Deferred step",
        8 => "Outstanding command list limit",
        9 => "Pending buffer rebinds",
        10 => "Blocking fence wait",
        11 => "Room for comparison results",
        _ => "Unrecognized relay condition",
    }
}
use std::io::Write;

// IDs mirror the pinned Place enum plus the surrounding and texture scopes.
pub(super) fn label(id: u64) -> &'static str {
    const STAGES: [&str; 73] = [
        "Submission lock",
        "Plan card order",
        "Settle blocked work",
        "Sweep",
        "Begin preparation",
        "Write watch",
        "Deferred steps",
        "List preludes",
        "Batch flush",
        "Snapshots",
        "Send pieces",
        "Texture submission group",
        "Send small uploads",
        "Before card send",
        "Execute and signal",
        "After send",
        "Synchronous completion",
        "Queue",
        "Join",
        "Most",
        "Land",
        "Release",
        "Present",
        "Signal",
        "Wait",
        "Frame wait",
        "Queue entry",
        "Prepare translated lists",
        "Wait for list recording",
        "Submission FIFO drain",
        "Relay wait",
        "Host submission lock",
        "Mip maintenance",
        "Mip relocation",
        "Take mip work",
        "Resolve mip textures and plan copies",
        "Prepare mip list",
        "Plan mip waves",
        "Record mip barriers",
        "Record mip copies",
        "Restore mip states",
        "Publish mip handles",
        "Find affected slots",
        "Remake descriptors",
        "Drain texture events",
        "Flip due slots",
        "Retire lingering slots",
        "Pool first uses",
        "Open buffer updates",
        "Take upload pieces",
        "Collect owned sends",
        "Take queued heap writes",
        "Plan upload routing",
        "Prepare upload references",
        "Dispatch upload batch",
        "Publish upload references",
        "Retire upload references",
        "Order readback writes",
        "Record readback copies",
        "Order copy runs",
        "Acquire copy command list",
        "Record copy commands",
        "Close copy command list",
        "Execute copy command list",
        "Keep copy resources",
        "Signal copy fence",
        "Retire signaled copies",
        "Flush direct heap writes",
        "Prepare sparse mappings",
        "Update tile mappings",
        "Inline graphics uploads",
        "Send unbatched object writes",
        "Send unbatched heap writes",
    ];
    usize::try_from(id)
        .ok()
        .and_then(|i| STAGES.get(i))
        .copied()
        .unwrap_or("Unrecognized stage")
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    if !f.relays.is_empty() {
        writeln!(
            out,
            "<h3>Submission relay waits</h3><p>The condition identifies what the caller needed before continuing. It does not identify why retirement took that long. These waits can overlap submission slices.</p><table><tr><th>Thread</th><th>Condition</th><th>End from trace start</th><th>Wall time</th></tr>"
        )?;
        for e in &f.relays {
            writeln!(
                out,
                "<tr><td>{}</td><td>{} ({})</td><td>{:.3} ms</td><td>{:.3} ms</td></tr>",
                e.tid,
                reason(e.b),
                e.b,
                ms(e.at),
                ms(e.a)
            )?;
        }
        writeln!(out, "</table>")?;
    }
    if f.parts.is_empty() {
        return Ok(());
    }
    writeln!(
        out,
        "<h3>CPU submission slices</h3><p>Exclusive slices of at least 100 µs, grouped by thread and shown where they ended. Threads may overlap.</p><table><tr><th>Thread</th><th>Stage</th><th>Depth</th><th>End from trace start</th><th>Wall time</th></tr>"
    )?;
    let mut parts: Vec<_> = f.parts.iter().collect();
    parts.sort_by_key(|e| (e.tid, e.at));
    for e in parts {
        writeln!(
            out,
            "<tr><td>{}</td><td>{} ({})</td><td>{}</td><td>{:.3} ms</td><td>{:.3} ms</td></tr>",
            e.tid,
            label(e.b),
            e.b,
            e.c,
            ms(e.at),
            ms(e.a)
        )?;
    }
    writeln!(out, "</table>")
}

pub(super) fn json(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    write!(out, r#","relay_waits":["#)?;
    for (i, e) in f.relays.iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        write!(
            out,
            r#"{{"thread":{},"reason_id":{},"condition":"{}","end_us":{},"duration_us":{}}}"#,
            e.tid,
            e.b,
            reason(e.b),
            e.at,
            e.a
        )?;
    }
    write!(out, r#"],"submission_slices":["#)?;
    for (i, e) in f.parts.iter().enumerate() {
        if i != 0 {
            write!(out, ",")?;
        }
        write!(
            out,
            r#"{{"thread":{},"stage":"{}","id":{},"depth":{},"end_us":{},"duration_us":{}}}"#,
            e.tid,
            label(e.b),
            e.b,
            e.c,
            e.at,
            e.a
        )?;
    }
    write!(out, "]")
}

#[test]
fn texture_stages_do_not_relabel_historical_aggregate_as_copy_time() {
    assert_eq!(label(11), "Texture submission group");
    assert_eq!(label(38), "Record mip barriers");
    assert_eq!(label(39), "Record mip copies");
    assert_eq!(label(43), "Remake descriptors");
    assert_eq!(label(48), "Open buffer updates");
    assert_eq!(label(49), "Take upload pieces");
    assert_eq!(label(73), "Unrecognized stage");
}

#[test]
fn slices_keep_thread_depth_and_duration() {
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n45000,2,8,0,execpart,25000,28,2\n46000,2,7,0,returned,0,0,0\n0,0,0,0,complete,3,0,8\n",
        super::HEADER
    );
    let (rows, _, _) = super::collect(data.as_bytes()).unwrap();
    let mut out = Vec::new();
    show(&mut out, &rows[0]).unwrap();
    assert!(
        String::from_utf8(out)
            .unwrap()
            .contains("Wait for list recording (28)</td><td>2</td><td>45.000 ms</td><td>25.000 ms")
    );
    let mut out = Vec::new();
    json(&mut out, &rows[0]).unwrap();
    assert!(String::from_utf8(out).unwrap().contains(r#""thread":8,"stage":"Wait for list recording","id":28,"depth":2,"end_us":45000,"duration_us":25000"#));
}

#[test]
fn relay_conditions_survive_without_submission_slices() {
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n45000,2,8,0,relay,25000,8,0\n45001,2,7,0,relay,100,42,0\n46000,2,7,0,returned,0,0,0\n0,0,0,0,complete,4,0,8\n",
        super::HEADER
    );
    let (rows, _, _) = super::collect(data.as_bytes()).unwrap();
    let mut out = Vec::new();
    show(&mut out, &rows[0]).unwrap();
    let html = String::from_utf8(out).unwrap();
    assert!(html.contains("Outstanding command list limit (8)"));
    assert!(html.contains("Unrecognized relay condition (42)"));
    let mut out = Vec::new();
    json(&mut out, &rows[0]).unwrap();
    let text = String::from_utf8(out).unwrap();
    assert!(text.contains(r#""thread":8,"reason_id":8,"condition":"Outstanding command list limit","end_us":45000,"duration_us":25000"#));
    assert!(text.contains(r#""reason_id":42,"condition":"Unrecognized relay condition""#));
}

#[test]
fn upload_slices_preserve_the_stage_thread_and_duration() {
    let mut distinct = std::collections::HashSet::new();
    for id in 49..=72 {
        assert_ne!(label(id), "Unrecognized stage");
        assert!(distinct.insert(label(id)));
    }
    assert_eq!(label(12), "Send small uploads");
    assert_eq!(label(63), "Execute copy command list");
    assert_eq!(label(65), "Signal copy fence");
    assert_eq!(label(69), "Update tile mappings");
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n252800,2,7,0,execpart,252521,65,3\n253000,2,7,0,returned,0,0,0\n0,0,0,0,complete,3,0,8\n",
        super::HEADER
    );
    let (rows, _, _) = super::collect(data.as_bytes()).unwrap();
    let mut html = Vec::new();
    show(&mut html, &rows[0]).unwrap();
    assert!(String::from_utf8(html).unwrap().contains(
        "Signal copy fence (65)</td><td>3</td><td>252.800 ms</td><td>252.521 ms"
    ));
    let mut out = Vec::new();
    json(&mut out, &rows[0]).unwrap();
    assert!(String::from_utf8(out).unwrap().contains(
        r#""thread":7,"stage":"Signal copy fence","id":65,"depth":3,"end_us":252800,"duration_us":252521"#
    ));
}
