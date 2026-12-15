//! Worker-local packed index read summaries. No allocations or raw addresses.
use std::{cell::Cell, time::Instant};

#[derive(Clone, Copy, Default)]
struct Stats {
    calls: u32,
    failures: u32,
    total: u64,
    longest: u64,
}

impl Stats {
    fn add(&mut self, ns: u64, ok: bool) {
        self.calls = self.calls.saturating_add(1);
        self.failures = self.failures.saturating_add(u32::from(!ok));
        self.total = self.total.saturating_add(ns);
        self.longest = self.longest.max(ns);
    }

    fn counts(self) -> u64 {
        (u64::from(self.failures) << 32) | u64::from(self.calls)
    }
}

const KINDS: [&str; 4] = ["idxhead", "idxkernel", "idxblocks", "idxblockkernel"];
type Batch = [Stats; 4];
thread_local! {
    static CURRENT: Cell<Option<Batch>> = const { Cell::new(None) };
}

struct Scope(Option<Batch>);

impl Drop for Scope {
    fn drop(&mut self) {
        if let Some(batch) = CURRENT.replace(self.0) {
            let end = Instant::now();
            for (kind, stats) in KINDS.into_iter().zip(batch) {
                if stats.calls != 0 {
                    crate::mark_at(end, kind, stats.total, stats.longest, stats.counts());
                }
            }
        }
    }
}

/// One scope per build or rehydrate callback. Nested callbacks restore their caller.
pub fn batch<T>(work: impl FnOnce() -> T) -> T {
    if !crate::requested("idxhead") || !crate::active() {
        return work();
    }
    let _scope = Scope(CURRENT.replace(Some(Batch::default())));
    work()
}

/// Measure complete reads and their nested kernel fallbacks separately.
#[derive(Clone, Copy)]
#[repr(usize)]
pub enum Part {
    Header = 0,
    Blocks = 2,
}

impl Part {
    pub fn read(self, work: impl FnOnce() -> bool) -> bool {
        measure(self as usize, work)
    }

    pub fn kernel(self, work: impl FnOnce() -> bool) -> bool {
        measure(self as usize + 1, work)
    }
}

fn measure(index: usize, work: impl FnOnce() -> bool) -> bool {
    if CURRENT.with(|cell| cell.get().is_none()) {
        return work();
    }
    let start = Instant::now();
    let ok = work();
    let elapsed = start.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
    // No borrow across the read. The fallback may already have updated its own slot.
    if let Some(mut batch) = CURRENT.get() {
        batch[index].add(elapsed, ok);
        CURRENT.set(Some(batch));
    }
    ok
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn single_stall_differs_from_burst_at_equal_total() {
        let mut slow = Stats::default();
        slow.add(4_000_000, true);
        let mut burst = Stats::default();
        for i in 0..40 {
            burst.add(100_000, i != 0);
        }
        assert_eq!(slow.total, burst.total);
        assert_eq!((slow.calls, slow.longest), (1, 4_000_000));
        assert_eq!(
            (burst.counts(), burst.longest),
            ((1u64 << 32) | 40, 100_000)
        );
    }

    #[test]
    fn fallback_and_nested_scopes_preserve_results_and_counts() {
        assert!(Part::Header.read(|| true));
        assert!(CURRENT.get().is_none());
        let outer = Scope(CURRENT.replace(Some(Batch::default())));
        assert!(!Part::Header.read(|| Part::Header.kernel(|| false)));
        {
            let _inner = Scope(CURRENT.replace(Some(Batch::default())));
            assert!(Part::Blocks.read(|| true));
            assert_eq!(CURRENT.get().unwrap().map(|s| s.calls), [0, 0, 1, 0]);
        }
        let stats = CURRENT.get().unwrap();
        assert_eq!(stats.map(|s| s.calls), [1, 1, 0, 0]);
        assert_eq!(stats.map(|s| s.failures), [1, 1, 0, 0]);
        assert!(stats[0].total >= stats[1].total);
        drop(outer);
        assert!(CURRENT.get().is_none());
    }
}
