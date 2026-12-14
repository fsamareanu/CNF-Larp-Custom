//! Elapsed CPU-side lifecycle operations. Parent and child times overlap.
use super::{Event, Frame};
use std::io::Write;

const OPS: [&str; 15] = [
    "Take draw state",
    "Take idle list",
    "Return draw states",
    "Return idle lists",
    "Recycle submitted batch",
    "Clear and retain draw state",
    "Release uploads",
    "Release host list and account scratch",
    "Clear host list",
    "Return allocator leases",
    "Clear deferred references",
    "Reset and return allocator",
    "Open allocator and reset list",
    "Create host list",
    "Reopen host list",
];

pub(super) fn detail(e: Event) -> String {
    let Some(label) = usize::try_from(e.c).ok().and_then(|i| OPS.get(i)) else {
        return format!("Unknown recycle operation {}", e.c);
    };
    let ms = |ns: u64| ns as f64 / 1e6;
    let mut text = format!("{label} · {:.3} ms elapsed", ms(e.a));
    if e.c < 4 {
        if e.b > e.a {
            text.push_str(" · inconsistent pool timing");
        } else {
            text.push_str(&format!(
                " · {:.3} ms acquiring pool · {:.3} ms after acquisition",
                ms(e.b),
                ms(e.a - e.b)
            ));
        }
    }
    text
}

pub(super) fn show(out: &mut impl Write, f: &Frame) -> std::io::Result<()> {
    if f.recycle.is_empty() {
        return Ok(());
    }
    writeln!(
        out,
        "<h4>Command-list recycling</h4><p>Operations ending in this interval, including scheduling delays. Pool waits are included. Nested operations overlap. A negative start falls in an earlier interval.</p><table><tr><th>Start to end in frame (ms)</th><th>Worker</th><th>Operation</th></tr>"
    )?;
    for &e in &f.recycle {
        let end = e.at.saturating_sub(f.lo) as f64 / 1000.;
        let start = end - e.a as f64 / 1e6;
        writeln!(
            out,
            "<tr><td>{start:.3} to {end:.3}</td><td>{}</td><td>{}</td></tr>",
            f.object("thread", e.tid),
            detail(e)
        )?;
    }
    writeln!(out, "</table>")
}

#[test]
fn pool_time_stays_nested_and_links_to_worker() {
    let data = format!(
        "{}\n1,1,7,0,returned,0,0,0\n4001,2,8,0,recycle,6000000,5300000,1\n50000,2,7,0,returned,0,0,0\n0,0,0,0,complete,3,0,524288\n",
        super::HEADER
    );
    let (rows, _, _) = super::collect(data.as_bytes()).unwrap();
    let mut out = Vec::new();
    show(&mut out, &rows[0]).unwrap();
    let page = String::from_utf8(out).unwrap();
    assert!(page.contains("-2.000 to 4.000"));
    assert!(page.contains(
        "Take idle list · 6.000 ms elapsed · 5.300 ms acquiring pool · 0.700 ms after acquisition"
    ));
    assert!(page.contains(&rows[0].object("thread", 8)));
    assert!(
        detail(Event {
            a: 1,
            b: 2,
            ..Default::default()
        })
        .contains("inconsistent")
    );
    assert!(
        !detail(Event {
            c: 4,
            ..Default::default()
        })
        .contains("pool")
    );
    assert!(
        detail(Event {
            c: u64::MAX,
            ..Default::default()
        })
        .contains("Unknown")
    );
}
