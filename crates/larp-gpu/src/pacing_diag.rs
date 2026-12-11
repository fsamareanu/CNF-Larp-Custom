//! Opt-in timings for a short pacing capture. Each interval collects completed
//! calls across threads. Timed phases can nest or overlap, so their sums are
//! useful for attribution but must not be subtracted from frame wall time.

use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

#[derive(Clone, Copy)]
pub(crate) enum Phase {
    Present,
    SubmitLock,
    Preparing,
    CardWait,
    HeapLock,
    HeapPicksLock,
    HeapSelect,
    HeapMirror,
    HeapRefresh,
    UploadedPlaced,
    UploadedCommitted,
    OwnedAlias,
    OwnedSlab,
    OwnedCommitted,
}

#[derive(Clone, Copy, Default)]
struct Timing {
    count: u64,
    total_us: u64,
    longest_us: u64,
}

impl Timing {
    const EMPTY: Self = Self {
        count: 0,
        total_us: 0,
        longest_us: 0,
    };

    fn add(&mut self, us: u64) {
        self.count += 1;
        self.total_us += us;
        self.longest_us = self.longest_us.max(us);
    }

    fn tuple(self) -> (u64, u64, u64) {
        (self.count, self.total_us, self.longest_us)
    }
}

const PHASES: usize = Phase::OwnedCommitted as usize + 1;
static TIMINGS: Mutex<[Timing; PHASES]> = Mutex::new([Timing::EMPTY; PHASES]);

fn enabled() -> bool {
    static ENABLED: OnceLock<bool> = OnceLock::new();
    *ENABLED.get_or_init(|| {
        let enabled = larp_core::switch::on("LARP_PACING_DIAGNOSTICS");
        if enabled {
            tracing::info!(
                "pacing diagnostics enabled: slow frames >= 50 ms or heap phases >= 20 ms"
            );
        }
        enabled
    })
}

pub(crate) fn start() -> Option<Instant> {
    enabled().then(Instant::now)
}

pub(crate) fn finish(phase: Phase, started: Option<Instant>) {
    if let Some(started) = started {
        add(phase, started.elapsed().as_micros() as u64);
    }
}

fn add(phase: Phase, us: u64) {
    TIMINGS.lock().unwrap_or_else(|e| e.into_inner())[phase as usize].add(us);
}

pub(crate) fn measured_us(phase: Phase, us: u64) {
    if enabled() {
        add(phase, us);
    }
}

pub(crate) fn measure<T>(phase: Phase, operation: impl FnOnce() -> T) -> T {
    let started = start();
    let result = operation();
    finish(phase, started);
    result
}

pub(crate) fn frame(interval: Option<Duration>) {
    if !enabled() {
        return;
    }
    let timings = {
        let mut pending = TIMINGS.lock().unwrap_or_else(|e| e.into_inner());
        std::mem::replace(&mut *pending, [Timing::EMPTY; PHASES])
    };
    let Some(interval) = interval else { return };
    let get = |phase: Phase| timings[phase as usize];
    let heap_total = [
        Phase::HeapLock,
        Phase::HeapPicksLock,
        Phase::HeapSelect,
        Phase::HeapMirror,
        Phase::HeapRefresh,
    ]
    .iter()
    .map(|&phase| get(phase).total_us)
    .sum::<u64>();
    if interval < Duration::from_millis(50) && heap_total < 20_000 {
        return;
    }
    let present = get(Phase::Present);
    tracing::info!(
        title_frame = crate::frame::current(),
        interval_us = interval.as_micros() as u64,
        present_calls = present.count,
        present_us = present.total_us,
        present_longest_us = present.longest_us,
        submit_lock_us = get(Phase::SubmitLock).total_us,
        preparing_us = get(Phase::Preparing).total_us,
        card_wait_us = get(Phase::CardWait).total_us,
        heap_pass_lock_us = get(Phase::HeapLock).total_us,
        heap_picks_lock_us = get(Phase::HeapPicksLock).total_us,
        heap_select_us = get(Phase::HeapSelect).total_us,
        heap_mirror_and_resolve_us = get(Phase::HeapMirror).total_us,
        heap_refresh_us = get(Phase::HeapRefresh).total_us,
        uploaded_placed = ?get(Phase::UploadedPlaced).tuple(),
        uploaded_committed = ?get(Phase::UploadedCommitted).tuple(),
        owned_alias = ?get(Phase::OwnedAlias).tuple(),
        owned_slab = ?get(Phase::OwnedSlab).tuple(),
        owned_committed = ?get(Phase::OwnedCommitted).tuple(),
        "pacing sample: allocation attempts are (count, total_us, longest_us)"
    );
}
