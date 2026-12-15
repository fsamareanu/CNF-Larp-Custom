//! CPU-only diagnostic. Preserve allocation order and final-reference retirements.
//! Replay does not sleep or simulate game work. Ready stock is an upper bound,
//! prepared before timing to isolate the effect of avoiding process-heap calls.
use std::{collections::HashMap, hint::black_box, time::Instant};
struct Event {
    allocate: bool,
    key: usize,
    len: usize,
    target: bool,
}
fn main() {
    let args: Vec<String> = std::env::args().collect();
    let budget = args[2].parse::<usize>().unwrap();
    assert!(budget <= 128);
    let mut plan = Vec::new();
    let mut outstanding = HashMap::new();
    let mut bytes = 0;
    let mut counts = HashMap::<usize, usize>::new();
    let mut last = i64::MIN;
    for line in std::fs::read_to_string(&args[1]).unwrap().lines() {
        let v: Vec<i64> = line
            .split_whitespace()
            .map(|s| s.parse().unwrap())
            .collect();
        assert_eq!(v.len(), 5);
        assert!(v[0] >= last && v[0] <= 11_000_000);
        last = v[0];
        assert!(matches!(v[1], 0 | 1) && v[2] > 0 && v[3] > 0 && matches!(v[4], 0 | 1));
        let x = Event {
            allocate: v[1] == 1,
            key: v[2] as usize,
            len: v[3] as usize,
            target: v[4] == 1,
        };
        if x.allocate {
            assert!(outstanding.insert(x.key, x.len).is_none());
            bytes += x.len;
            assert!(bytes <= 1024 * 1024 * 1024, "refuse a large live set");
            if x.target {
                *counts.entry(x.len).or_default() += 1;
            }
        } else {
            assert!(!x.target);
            assert_eq!(outstanding.remove(&x.key), Some(x.len));
            bytes -= x.len;
        }
        plan.push(x);
    }
    assert!(!counts.is_empty());
    let mut sizes = counts.into_iter().collect::<Vec<_>>();
    sizes.sort_unstable_by_key(|&(size, n)| std::cmp::Reverse((size * n, size)));
    let mut ready = HashMap::<usize, Vec<Box<[u8]>>>::new();
    let mut used = 0;
    let prep = Instant::now();
    for (size, n) in sizes {
        for _ in 0..n {
            if used + size > budget * 1024 * 1024 {
                break;
            }
            let mut buf = vec![0u8; size].into_boxed_slice();
            for b in buf.iter_mut().step_by(4096) {
                *black_box(b) = 0;
            }
            ready.entry(size).or_default().push(buf);
            used += size;
        }
    }
    let prep_us = prep.elapsed().as_micros();
    let mut live = HashMap::new();
    let (mut hits, mut requests, mut target_ns, mut max_ns) = (0, 0, 0, 0);
    for x in plan {
        if x.allocate {
            let clock = x.target.then(Instant::now);
            let buf = if x.target && budget > 0 {
                ready.get_mut(&x.len).and_then(|q| q.pop())
            } else {
                None
            };
            hits += usize::from(buf.is_some());
            let b =
                black_box(buf.unwrap_or_else(|| vec![0u8; black_box(x.len)].into_boxed_slice()));
            if let Some(start) = clock {
                let ns = start.elapsed().as_nanos();
                target_ns += ns;
                max_ns = max_ns.max(ns);
                requests += 1;
            }
            assert!(live.insert(x.key, b).is_none());
        } else {
            drop(live.remove(&x.key).unwrap());
        }
    }
    println!("{budget},{used},{prep_us},{requests},{hits},{target_ns},{max_ns}");
}
