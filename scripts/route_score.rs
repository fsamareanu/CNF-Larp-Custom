//! Compare a complete recorder interval export with separately labeled scene cuts.
//! Input must already be trimmed to the intended gameplay route.
use std::{env, fs};

fn tail_count(n: usize) -> usize {
    n.div_ceil(10_000)
}

fn score(rows: &[(f64, f64)], cuts: &[(f64, f64)]) -> Result<(), String> {
    let mut values = Vec::new();
    let mut window = std::collections::VecDeque::new();
    let mut elapsed = 0.0;
    let mut slow = (f64::INFINITY, 0.0);
    for &(end, ms) in rows {
        if cuts.iter().any(|&(from, to)| (from..to).contains(&end)) {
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
        "{} n={n} omitted={} >35/40/50={}/{}/{} fps={:.2} lows={:.2}/{:.2} p95/99={:.2}/{:.2} max={:.3} band={:.2}% slow5={:.2} ending={:.3} excess={:.3} low0.01={:.2} tail_frames={}",
        if cuts.is_empty() { "full" } else { "filtered" },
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
        values.iter().map(|x| (x - 35.0).max(0.0)).sum::<f64>(),
        low(tail_count(n)),
        tail_count(n)
    );
    Ok(())
}

fn parse_cuts(args: &[String]) -> Result<(Vec<(f64, f64)>, usize), String> {
    let mut cuts = Vec::new();
    let mut i = 1;
    loop {
        let value = |at| {
            args.get(at)
                .and_then(|s: &String| s.parse::<f64>().ok())
                .filter(|v| v.is_finite())
                .ok_or("missing or invalid cut boundary")
        };
        let (from, to) = (value(i)?, value(i + 1)?);
        if from < 0.0 || from >= to || cuts.last().is_some_and(|&(_, end)| end > from) {
            return Err("cuts must be ordered, disjoint and nonempty".into());
        }
        cuts.push((from, to));
        i += 2;
        match args.get(i).map(String::as_str) {
            Some("--cut") => i += 1,
            Some(_) => return Ok((cuts, i)),
            None => return Err("expected frames.csv after cuts".into()),
        }
    }
}

fn main() -> Result<(), String> {
    let args = env::args().collect::<Vec<_>>();
    if args.len() < 4 {
        return Err(
            "usage: route_score CUT_START_S CUT_END_S [--cut START END]... frames.csv ...".into(),
        );
    }
    let number = |s: &str| {
        s.parse::<f64>()
            .ok()
            .filter(|n| n.is_finite())
            .ok_or_else(|| format!("invalid number {s}"))
    };
    let (cuts, first_path) = parse_cuts(&args)?;
    for path in &args[first_path..] {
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
        score(&rows, &[])?;
        for &(from, to) in &cuts {
            let values = rows
                .iter()
                .filter(|&&(end, _)| (from..to).contains(&end))
                .map(|&(_, ms)| ms);
            let n = values.clone().count();
            let over = values.clone().filter(|&ms| ms > 35.0).count();
            if let Some(max) = values.reduce(f64::max) {
                println!("cut [{from},{to}) n={n} >35={over} max={max:.3}");
            } else {
                println!("cut [{from},{to}) no samples");
            }
        }
        score(&rows, &cuts)?;
    }
    Ok(())
}

#[test]
fn cut_does_not_join_disjoint_gameplay() {
    let rows: Vec<_> = (1..=300).map(|n| (n as f64 / 50.0, 20.0)).collect();
    assert!(score(&rows, &[]).is_ok());
    assert!(score(&rows, &[(3.0, 3.2)]).is_err());
}

#[test]
fn two_cuts_reset_both_rolling_windows() {
    let rows: Vec<_> = (1..=600).map(|n| (n as f64 / 50.0, 20.0)).collect();
    assert!(score(&rows, &[(4.0, 4.1)]).is_ok());
    assert!(score(&rows, &[(4.0, 4.1), (8.0, 8.1)]).is_err());
}

#[test]
fn cut_arguments_require_disjoint_windows_and_a_file() {
    let parse = |s: &str| parse_cuts(&s.split_whitespace().map(str::to_owned).collect::<Vec<_>>());
    assert_eq!(parse("test 1 2 file"), Ok((vec![(1.0, 2.0)], 3)));
    assert_eq!(
        parse("test 1 2 --cut 2 3 file"),
        Ok((vec![(1.0, 2.0), (2.0, 3.0)], 6))
    );
    for bad in [
        "test 1 2 --cut 1 3 file",
        "test 1 2 --cut 4",
        "test 1 2 --cut 3 4",
        "test 1 NaN file",
    ] {
        assert!(parse(bad).is_err());
    }
}

#[test]
fn one_in_ten_thousand_rounds_up_after_filtering() {
    assert_eq!(tail_count(7952), 1);
    assert_eq!(tail_count(10_000), 1);
    assert_eq!(tail_count(10_001), 2);
    assert_eq!(tail_count(16_733), 2);
}
