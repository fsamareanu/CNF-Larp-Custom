//! Compare a complete recorder interval export with a separately labeled scene cut.
//! Input must already be trimmed to the intended gameplay route.
use std::{env, fs};

fn score(rows: &[(f64, f64)], cut: Option<(f64, f64)>) -> Result<(), String> {
    let mut values = Vec::new();
    let mut window = std::collections::VecDeque::new();
    let mut elapsed = 0.0;
    let mut slow = (f64::INFINITY, 0.0);
    for &(end, ms) in rows {
        if cut.is_some_and(|(from, to)| (from..to).contains(&end)) {
            window.clear();
            elapsed = 0.0;
            continue;
        }
        values.push(ms);
        window.push_back(ms);
        elapsed += ms;
        // Shortest contiguous suffix covering at least five seconds. Never bridge a cut.
        while elapsed - window[0] >= 5000.0 {
            elapsed -= window.pop_front().unwrap();
        }
        let fps = window.len() as f64 * 1000.0 / elapsed;
        if elapsed >= 5000.0 && fps < slow.0 {
            slow = (fps, end);
        }
    }
    if !slow.0.is_finite() {
        return Err("need at least five contiguous seconds".into());
    }
    values.sort_unstable_by(f64::total_cmp);
    let n = values.len();
    let count = |threshold| values.iter().filter(|&&x| x > threshold).count();
    let low = |k: usize| k as f64 * 1000.0 / values[n - k..].iter().sum::<f64>();
    let percentile = |p| values[(n * p + 99usize) / 100usize - 1usize];
    let band = values
        .iter()
        .filter(|&&ms| (1000.0 / 60.0..=1000.0 / 54.0).contains(&ms))
        .count();
    println!(
        "{} n={n} omitted={} >35/40/50={}/{}/{} fps={:.2} lows={:.2}/{:.2} p95/99={:.2}/{:.2} max={:.3} band={:.2}% slow5={:.2} ending={:.3} excess={:.3}",
        if cut.is_some() { "filtered" } else { "full" },
        rows.len() - n,
        count(35.0),
        count(40.0),
        count(50.0),
        low(n),
        low(n.div_ceil(100)),
        low(n.div_ceil(1000)),
        percentile(95usize),
        percentile(99usize),
        values[n - 1],
        band as f64 * 100.0 / n as f64,
        slow.0,
        slow.1,
        values.iter().map(|x| (x - 35.0).max(0.0)).sum::<f64>()
    );
    Ok(())
}

fn main() -> Result<(), String> {
    let args = env::args().collect::<Vec<_>>();
    if args.len() < 4 {
        return Err("usage: route_score CUT_START_S CUT_END_S frames.csv ...".into());
    }
    let number = |s: &str| {
        s.parse::<f64>()
            .ok()
            .filter(|n| n.is_finite())
            .ok_or_else(|| format!("invalid number {s}"))
    };
    let cut = (number(&args[1])?, number(&args[2])?);
    if cut.0 < 0.0 || cut.1 <= cut.0 {
        return Err("invalid cut".into());
    }
    for path in &args[3..] {
        let text = fs::read_to_string(path).map_err(|e| e.to_string())?;
        let mut lines = text.lines();
        if !lines
            .next()
            .is_some_and(|s| s.starts_with("frame,end_s,interval_ms,"))
        {
            return Err("unexpected frames.csv header".into());
        }
        let mut rows = Vec::new();
        let mut previous = -1.0;
        for line in lines {
            let mut fields = line.split(',').skip(1);
            let end = number(fields.next().unwrap_or(""))?;
            let ms = number(fields.next().unwrap_or(""))?;
            if end < 0.0
                || end <= previous
                || ms <= 0.0
                || (previous >= 0.0 && ((end - previous) * 1000.0 - ms).abs() > 0.01)
            {
                return Err(format!("invalid or discontinuous record at {end}"));
            }
            previous = end;
            rows.push((end, ms));
        }
        println!("{path}");
        score(&rows, None)?;
        score(&rows, Some(cut))?;
    }
    Ok(())
}

#[test]
fn cut_does_not_join_disjoint_gameplay() {
    let rows: Vec<_> = (1..=300).map(|n| (n as f64 / 50.0, 20.0)).collect();
    assert!(score(&rows, None).is_ok());
    assert!(score(&rows, Some((3.0, 3.2))).is_err());
}
