//! One-shot flight recorder. Producers never wait for free space or do file I/O.
//! Timestamps, not arrival order, establish the cross-thread timeline.
use std::io::{BufWriter, Write};
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::sync::{
    Mutex, OnceLock,
    mpsc::{Receiver, SyncSender, sync_channel},
};
use std::time::{Duration, Instant};
const GROUPS: [&str; 24] = [
    "cpu",
    "scheduler",
    "locks",
    "submission",
    "gpu",
    "recording",
    "memory",
    "descriptors",
    "shaders",
    "storage",
    "presentation",
    "wakes",
    "pipelinebind",
    "listlinks",
    "bindphases",
    "dispatchsample",
    "quiet",
    "psouse",
    "rtbuild",
    "recycle",
    "rtprep",
    "packedreads",
    "mutexes",
    "runnable",
];
const ALL: usize = (1 << GROUPS.len()) - 1;
fn parse(s: &str) -> Result<usize, &str> {
    if s.trim().is_empty() || s.trim().eq_ignore_ascii_case("all") {
        return Ok(ALL);
    }
    if s.trim().eq_ignore_ascii_case("none") {
        return Ok(0);
    }
    let mut mask = 0;
    for name in s.split(',').map(str::trim) {
        let i = GROUPS
            .iter()
            .position(|x| x.eq_ignore_ascii_case(name))
            .ok_or(name)?;
        mask |= 1 << i;
    }
    Ok(mask)
}

fn mask() -> usize {
    static MASK: OnceLock<usize> = OnceLock::new();
    *MASK.get_or_init(|| {
        if !std::env::var_os("LARP_HANDOFF_CAPTURE").is_some_and(|p| !p.is_empty()) {
            return 0;
        }
        let raw = std::env::var("LARP_RECORDER_FEATURES").unwrap_or_default();
        let bits = parse(&raw).unwrap_or_else(|bad| {
            tracing::warn!(bad, "invalid LARP_RECORDER_FEATURES, recorder disabled");
            0
        });
        let groups = GROUPS
            .iter()
            .enumerate()
            .filter_map(|(i, s)| (bits & (1 << i) != 0).then_some(*s))
            .collect::<Vec<_>>();
        tracing::info!(?groups, bits, "handoff recorder selection");
        bits
    })
}

fn selected(kind: &str, bits: usize) -> bool {
    let group = match kind {
        "sample" | "stack" => 0,
        "quiet" | "quietstack" => return bits & 1 != 0 && bits & (1 << 16) != 0,
        "ask" | "set" | "wait" => return bits & ((1 << 1) | (1 << 11)) != 0,
        "sleep" | "thread" => 1,
        "site" | "eventset" | "semaphore" | "mutex" => 11,
        "miplock" | "submitlock" | "heaplock" | "mipsowner" => 2,
        "queued" | "drain" | "finished" | "batch" | "phase" | "execute" => return bits & ((1 << 3) | (1 << 13)) != 0,
        "lockfast" | "lockwait" | "lockwake" => 22,
        "runready" | "runerror" => 23,
        "recycle" => 19,
        "idxhead" | "idxkernel" | "idxblocks" | "idxblockkernel" => 21,
        "rtprep" | "rtinputs" | "rtsize" | "rtrefresh" | "rtfinish" => 20,
        "psouse" => 17,
        "rtbatch" | "rtcalls" | "rtpeak" => 18,
        "bindprobe" | "dispatchprobe" => 15,
        "ticketlist" => 13,
        "signal" | "reach" | "relay" | "gpu" => 4,
        "reset" | "closed" | "commands" => 5,
        "bind" => return bits & ((1 << 5) | (1 << 12) | (1 << 14)) != 0,
        "bindpeak" => return bits & (1 << 14) != 0,
        "mip" | "ready" | "retire" | "pressure" => 6,
        "pick" | "resolve" | "mirrorpeak" | "heap" | "publish" => 7,
        "pso" | "blob" | "compile" => 8,
        "request" | "read" | "unpack" | "storage" | "landing" => 9,
        "host" | "dxgi" | "reflex" | "call" | "cap" => 10,
        // Clock anchors are shared by all reports.
        "returned" | "present" => return bits != 0,
        _ => return false,
    };
    bits & (1 << group) != 0
}

pub fn requested(kind: &str) -> bool {
    selected(kind, mask())
}
pub fn recording(kind: &str) -> bool {
    active() && requested(kind)
}

// Numeric values are the offline report schema. Measure contiguous sections,
// including early returns, without writing per-stage events on the hot path.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u64)]
pub enum BindPhase {
    Setup = 0,
    Heaps = 1,
    Signature = 2,
    Pipeline = 3,
    Retention = 4,
    Stage = 5,
    Tables = 6,
    Memory = 7,
    Constants = 8,
    Views = 9,
    Uavs = 10,
}
// Sample ordinary compute binds below the slow-event threshold. Separate
// counters avoid pairing a failed bind with a later dispatch. No global RMW.
thread_local! {
    static BIND_STEP: std::cell::Cell<u8> = const { std::cell::Cell::new(0) };
    static ISSUE_STEP: std::cell::Cell<u8> = const { std::cell::Cell::new(0) };
}
fn due(step: &std::cell::Cell<u8>) -> bool {
    let pick = step.get() == 0;
    step.set(if pick { 60 } else { step.get() - 1 });
    pick
}

#[inline]
pub fn issue_sample() -> Option<Instant> {
    (requested("dispatchprobe") && ISSUE_STEP.with(due) && active()).then(Instant::now)
}

struct Breakdown {
    sampled: bool,
    since: Instant,
    phase: BindPhase,
    peak: (BindPhase, Duration),
    pipeline: u64,
}
impl Breakdown {
    fn finish(&mut self, now: Instant) {
        let elapsed = now.duration_since(self.since);
        if elapsed > self.peak.1 {
            self.peak = (self.phase, elapsed);
        }
        self.since = now;
    }
}
// Per host wrapper, not per address. Count before the delayed window too.
// Low 48 bits: starts. High 16: calls not yet returned. Neither counter
// can wrap in a capture (even 1 billion starts/s for 600 s fits).
#[derive(Default)]
pub struct PipelineUses(std::sync::atomic::AtomicU64);

const BUSY: u64 = 1 << 48;

impl PipelineUses {
    #[inline]
    fn track(&self, set: impl FnOnce()) -> u64 {
        // No data is published through this count. The modification order
        // of this one atomic gives the ordinal and overlap in one snapshot.
        let prior = self.0.fetch_add(BUSY + 1, Relaxed);
        set();
        self.0.fetch_sub(BUSY, Relaxed);
        prior
    }
}

pub struct Bind(Option<Instant>, bool, u64, Option<Breakdown>);
pub fn slow_bind(compute: bool, pipeline: u64) -> Bind {
    let sampled = compute && requested("bindprobe") && BIND_STEP.with(due);
    let start = ((sampled || requested("bind") || requested("psouse")) && active()).then(Instant::now);
    let bits = if start.is_some() { mask() } else { 0 };
    let detail = sampled || bits & ((1 << 12) | (1 << 14) | (1 << 17)) != 0;
    let parts = start.filter(|_| sampled || bits & (1 << 14) != 0).map(|since| Breakdown {
        sampled,
        since,
        phase: BindPhase::Setup,
        peak: (BindPhase::Setup, Duration::ZERO),
        pipeline,
    });
    Bind(start, compute, u64::from(detail), parts)
}
impl Bind {
    #[inline]
    pub fn phase(&mut self, next: BindPhase) {
        if let Some(parts) = &mut self.3 {
            parts.finish(Instant::now());
            parts.phase = next;
        }
    }
    #[inline]
    pub fn observe_pipeline(&mut self, uses: &PipelineUses, id: u64, set: impl FnOnce()) {
        if !requested("psouse") {
            return self.pipeline(set);
        }
        let prior = uses.track(|| self.pipeline(set));
        if self.2 >= 102 {
            mark_at(Instant::now(), "psouse", self.2 - 2, prior, id);
        }
    }

    #[inline]
    fn pipeline(&mut self, set: impl FnOnce()) {
        if self.2 == 0 {
            return set();
        }
        self.phase(BindPhase::Pipeline);
        let start = Instant::now();
        set();
        // 0 = unknown, 1 = unchanged, 2 + wall microseconds = one SetPipelineState.
        self.2 = 2 + start.elapsed().as_micros() as u64;
        self.phase(BindPhase::Retention);
    }
}
impl Drop for Bind {
    fn drop(&mut self) {
        if let Some(start) = self.0 {
            let now = Instant::now();
            let us = now.duration_since(start).as_micros() as u64;
            if let Some(parts) = &mut self.3 {
                parts.finish(now);
                if parts.sampled {
                    let (phase, peak) = parts.peak;
                    // Nanoseconds in the low 56 bits, phase ID in the high byte.
                    let packed = ((phase as u64) << 56) | (peak.as_nanos().min((1 << 56) - 1) as u64);
                    mark_at(now, "bindprobe", now.duration_since(start).as_nanos() as u64, packed, parts.pipeline);
                }
            }
            if us >= 100 {
                mark_at(now, "bind", us, self.1 as u64, self.2);
                if let Some(parts) = &mut self.3 {
                    let (phase, duration) = parts.peak;
                    mark_at(now, "bindpeak", phase as u64, duration.as_micros() as u64, parts.pipeline);
                }
            }
        }
    }
}

pub struct Span(Option<(Instant, &'static str, u64, u64)>);
pub fn span(kind: &'static str, b: u64, c: u64) -> Span {
    Span(recording(kind).then(|| (Instant::now(), kind, b, c)))
}
impl Drop for Span {
    fn drop(&mut self) {
        if let Some((start, kind, b, c)) = self.0 {
            mark(kind, start.elapsed().as_micros() as u64, b, c)
        }
    }
}

const WINDOW: Duration = Duration::from_secs(15);
static LENGTH: OnceLock<Duration> = OnceLock::new();
pub fn window() -> Duration {
    *LENGTH.get().unwrap_or(&WINDOW)
}

struct Event {
    at: u64,
    frame: u64,
    cycles: u64,
    tid: u32,
    kind: &'static str,
    a: u64,
    b: u64,
    c: u64,
}

// One bank per process. Keep hot producers on separate cache lines. The
// exporter owns the buffers even after short-lived producer threads exit.
const LANES: usize = 128;
const BLOCK: usize = 1024;
#[repr(align(64))]
struct Lane(Mutex<Vec<Event>>);

struct Bank {
    lanes: Vec<Lane>,
    next_lane: AtomicUsize,
    sender: SyncSender<Event>,
    lost: AtomicUsize,
}
impl Bank {
    fn new(n: usize) -> (Self, Receiver<Event>) {
        // Reserve at least half the queue for bursts and overflow threads.
        let count = LANES.min(n / (2 * BLOCK));
        let (sender, rx) = sync_channel(n - count * BLOCK);
        (
            Self {
                lanes: (0..count)
                    .map(|_| Lane(Mutex::new(Vec::with_capacity(BLOCK))))
                    .collect(),
                next_lane: AtomicUsize::new(0),
                sender,
                lost: AtomicUsize::new(0),
            },
            rx,
        )
    }
    fn put(&self, event: Event) {
        thread_local! {
            static INDEX: std::cell::Cell<Option<usize>> = const { std::cell::Cell::new(None) };
        }
        let index = INDEX.get().unwrap_or_else(|| {
            let i = self.next_lane.fetch_add(1, Relaxed);
            INDEX.set(Some(i));
            i
        });
        if let Some(lane) = self.lanes.get(index)
            && let Ok(mut buffer) = lane.0.try_lock()
            && buffer.len() < BLOCK
        {
            buffer.push(event);
            return;
        }
        // Never wait for an exporter, including one descheduled mid-swap.
        if self.sender.try_send(event).is_err() {
            self.lost.fetch_add(1, Relaxed);
        }
    }
    fn save(&self, rx: Receiver<Event>, out: &mut impl Write, end: Instant) -> std::io::Result<()> {
        self.save_until(rx, out, || Instant::now() >= end)
    }
    fn save_until(
        &self,
        rx: Receiver<Event>,
        out: &mut impl Write,
        finished: impl Fn() -> bool,
    ) -> std::io::Result<()> {
        writeln!(out, "us,frame,tid,cycles,kind,a,b,c")?;
        let mut count = 0u64;
        let mut next = Instant::now();
        let mut scratch = Vec::with_capacity(BLOCK);
        loop {
            let last = finished();
            if Instant::now() >= next && recording("pressure") {
                use windows_sys::Win32::System::SystemInformation::{
                    GlobalMemoryStatusEx, MEMORYSTATUSEX,
                };
                // SAFETY: plain integer fields, with the required size initialized.
                let mut m: MEMORYSTATUSEX = unsafe { std::mem::zeroed() };
                m.dwLength = std::mem::size_of_val(&m) as u32;
                if unsafe { GlobalMemoryStatusEx(&mut m) } != 0 {
                    mark(
                        "pressure",
                        m.ullAvailPhys,
                        m.ullAvailPageFile,
                        m.dwMemoryLoad as u64,
                    )
                }
                next = Instant::now() + Duration::from_millis(250);
            }
            let mut write_event = |e: Event| -> std::io::Result<()> {
                writeln!(
                    out,
                    "{},{},{},{},{},{},{},{}",
                    e.at, e.frame, e.tid, e.cycles, e.kind, e.a, e.b, e.c
                )?;
                count += 1;
                Ok(())
            };
            for lane in &self.lanes {
                {
                    let mut buffer = if last {
                        lane.0.lock().unwrap_or_else(|e| e.into_inner())
                    } else if let Ok(buffer) = lane.0.try_lock() {
                        buffer
                    } else {
                        continue;
                    };
                    if buffer.is_empty() {
                        continue;
                    }
                    std::mem::swap(&mut *buffer, &mut scratch);
                }
                // Only the writer touches scratch during formatting and I/O.
                for event in scratch.drain(..) {
                    write_event(event)?;
                }
            }
            for event in rx.try_iter().take(if last { usize::MAX } else { 32768 }) {
                write_event(event)?;
            }
            if last {
                break;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        writeln!(
            out,
            "0,0,0,0,complete,{count},{},{}",
            self.lost.load(Relaxed),
            mask()
        )?;
        out.flush()
    }
}
#[path = "capture_dir.rs"]
mod capture_dir;
static OUTPUT: OnceLock<std::path::PathBuf> = OnceLock::new();

pub fn profile() -> Option<std::path::PathBuf> {
    OUTPUT.get().map(|dir| dir.join("cpu-clock.txt"))
}

static BANK: OnceLock<Bank> = OnceLock::new();
static START: OnceLock<Instant> = OnceLock::new();
static DELAY: OnceLock<Duration> = OnceLock::new();

pub(crate) fn prepare() {
    static READY: OnceLock<()> = OnceLock::new();
    READY.get_or_init(|| {
        let Some(path) = std::env::var_os("LARP_HANDOFF_CAPTURE") else {
            return;
        };
        if path.is_empty() || mask() == 0 {
            return;
        }
        let path = match capture_dir::allocate(std::path::Path::new(&path)) {
            Ok(path) => path,
            Err(error) => {
                tracing::error!(%error, "cannot reserve recorder capture folder");
                return;
            }
        };
        let Some(dir) = path.parent() else { return };
        OUTPUT.get_or_init(|| dir.to_path_buf());
        tracing::info!("Recorder capture folder: {}", dir.display());
        DELAY.get_or_init(|| {
            let ms = std::env::var("LARP_HANDOFF_DELAY_MS")
                .ok()
                .and_then(|s| s.trim().parse::<u64>().ok())
                .unwrap_or(0);
            Duration::from_millis(ms.min(3_600_000))
        });

        let seconds = std::env::var("LARP_HANDOFF_SECONDS")
            .ok()
            .and_then(|s| s.trim().parse::<u64>().ok())
            .unwrap_or(15)
            .clamp(1, 600);
        LENGTH.get_or_init(|| Duration::from_secs(seconds));
        let (bank, rx) = Bank::new(262144);
        // Publish before returning to the host. An immediate begin must not race
        // the export thread's first time slice.
        let bank = BANK.get_or_init(|| bank);
        let task = std::thread::Builder::new()
            .name("handoff-export".into())
            .spawn(move || {
                let start = loop {
                    if let Some(start) = START.get() {
                        break *start;
                    }
                    std::thread::sleep(Duration::from_millis(100));
                };

                crate::runnable::run(start);
                let saved = std::fs::File::create_new(path).and_then(|f| {
                    bank.save(
                        rx,
                        &mut BufWriter::with_capacity(1 << 20, f),
                        start + window() + Duration::from_millis(500),
                    )
                });
                if let Err(error) = saved {
                    tracing::error!(%error,"handoff trace export failed");
                }
            });
        if let Err(error) = task {
            tracing::error!(%error,"handoff recorder could not start");
        }
    });
}

pub fn begin() {
    if BANK.get().is_some() {
        START.get_or_init(|| Instant::now() + DELAY.get().copied().unwrap_or_default());
    }
}

fn in_window(start: Instant, now: Instant) -> Option<Duration> {
    now.checked_duration_since(start)
        .filter(|&age| age < window())
}

pub fn active() -> bool {
    START
        .get()
        .is_some_and(|&start| in_window(start, Instant::now()).is_some())
}

pub fn mark(kind: &'static str, a: u64, b: u64, c: u64) {
    let Some(start) = START.get() else { return };
    if !requested(kind) {
        return;
    }
    record_at(*start, Instant::now(), kind, a, b, c);
}

/// A slow list lifecycle operation, measured only inside the requested window.
/// Declare before the lock guard so the report is emitted after unlocking.
/// The two elapsed portions include time descheduled. Nested spans overlap.
pub struct RecycleClock {
    op: u64,
    start: Option<Instant>,
    acquired: Option<Instant>,
}

impl RecycleClock {
    pub fn start(op: u64) -> Self {
        Self { op, start: (requested("recycle") && active()).then(Instant::now), acquired: None }
    }

    pub fn acquired(&mut self) {
        self.acquired = self.start.map(|_| Instant::now());
    }

    fn parts(&self, end: Instant) -> Option<(u64, u64)> {
        let start = self.start?;
        let total = end.duration_since(start).as_nanos() as u64;
        let wait = self.acquired.map_or(0, |at| at.duration_since(start).as_nanos() as u64);
        (total >= 100_000).then_some((total, wait))
    }
}

impl Drop for RecycleClock {
    fn drop(&mut self) {
        if self.start.is_some() {
            let end = Instant::now();
            if let Some((total, wait)) = self.parts(end) {
                mark_at(end, "recycle", total, wait, self.op);
            }
        }
    }
}

/// Timestamp a successful signal at entry, since its waiter can return
/// before the signaling thread next runs. Cycles are sampled at emission.
pub fn mark_at(at: Instant, kind: &'static str, a: u64, b: u64, c: u64) {
    if let Some(&start) = START.get()
        && requested(kind)
    {
        record_at(start, at, kind, a, b, c);
    }
}

/// Keep the sub-microsecond part of the release timestamp for owner matching.
pub(crate) fn lock_event(at: Instant, kind: &'static str, id: u32, wait: u64, hold: u64) {
    if let Some(&start) = START.get()
        && let Some(age) = in_window(start, at)
    {
        let key = u64::from(id) | (u64::from(age.subsec_nanos() % 1000) << 32);
        record_at(start, at, kind, key, wait, hold);
    }
}

fn record_at(start: Instant, at: Instant, kind: &'static str, a: u64, b: u64, c: u64) {
    let Some(elapsed) = in_window(start, at) else {
        return;
    };
    let Some(bank) = BANK.get() else { return };
    use windows_sys::Win32::System::{
        Threading::{GetCurrentThread, GetCurrentThreadId},
        WindowsProgramming::QueryThreadCycleTime,
    };
    let mut cycles = 0;
    // SAFETY: the current thread's pseudo-handle stays valid throughout.
    // The cycle count is a work indicator, never a duration in ms.
    let tid = unsafe {
        QueryThreadCycleTime(GetCurrentThread(), &mut cycles);
        GetCurrentThreadId()
    };

    bank.put(Event {
        at: elapsed.as_micros() as u64,
        frame: crate::current_frame(),
        cycles,
        tid,
        kind,
        a,
        b,
        c,
    });
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn delayed_window_includes_start_and_excludes_end() {
        let now = Instant::now();
        let start = now + Duration::from_millis(113_000);
        assert_eq!(in_window(start, now), None);
        assert_eq!(in_window(start, start), Some(Duration::ZERO));
        assert!(in_window(start, start + WINDOW - Duration::from_micros(1)).is_some());
        assert_eq!(in_window(start, start + WINDOW), None);
    }
    #[test]

    fn pipeline_breakdown_is_opt_in_and_forwards_once() {
        let bits = parse("pipelinebind").unwrap();
        assert_eq!(bits, 1 << 12);
        assert!(selected("bind", bits));
        assert!(!selected("closed", bits));
        assert!(selected("bind", parse("recording").unwrap()));
        assert!(!selected("bind", 0));
        let mut calls = 0;
        for detail in [0, 1] {
            let mut guard = Bind(None, false, detail, None);
            guard.pipeline(|| calls += 1);
            assert_eq!(guard.2 >= 2, detail != 0);
        }
        assert_eq!(calls, 2);
    }
    #[test]
    fn recycle_selection_threshold_and_nested_wait() {
        assert!(selected("recycle", parse("all").unwrap()));
        assert!(selected("recycle", parse("recycle").unwrap()));
        assert!(!selected("recycle", parse("recording,locks").unwrap()));
        let t = Instant::now();
        let mut clock = RecycleClock { op: 1, start: Some(t), acquired: Some(t + Duration::from_micros(70)) };
        assert_eq!(clock.parts(t + Duration::from_nanos(99_999)), None);
        assert_eq!(clock.parts(t + Duration::from_micros(100)), Some((100_000, 70_000)));
        clock.start = None;
        assert_eq!(clock.parts(t + Duration::from_millis(1)), None);
    }
    #[test]
    fn pipeline_use_tracks_before_window_and_separates_wrappers() {
        assert!(selected("psouse", parse("all").unwrap()));
        for kind in ["rtbatch", "rtcalls", "rtpeak"] {
            assert!(selected(kind, parse("all").unwrap()));
            assert!(selected(kind, parse("rtbuild").unwrap()));
            assert!(!selected(kind, parse("gpu,recording").unwrap()));
        }
        assert!(selected("psouse", parse("psouse").unwrap()));
        assert!(!selected("psouse", parse("bindphases,pipelinebind").unwrap()));
        let a = PipelineUses::default();
        let b = PipelineUses::default();
        assert_eq!(a.track(|| assert_eq!(a.track(|| {}), BUSY + 1)), 0);
        assert_eq!(a.track(|| {}), 2);
        assert_eq!(b.track(|| {}), 0);
    }

    #[test]
    fn bind_phases_report_the_longest_contiguous_section() {
        let bits = parse("bindphases").unwrap();
        assert!(selected("bind", bits) && selected("bindpeak", bits));
        assert!(!selected("bindpeak", parse("recording,pipelinebind").unwrap()));
        let since = Instant::now();
        let mut detail = Breakdown {
            sampled: false, since, phase: BindPhase::Tables, peak: (BindPhase::Setup, Duration::ZERO), pipeline: 42,
        };
        detail.finish(since + Duration::from_micros(750));
        detail.phase = BindPhase::Views;
        detail.finish(since + Duration::from_micros(1050));
        assert_eq!(detail.peak, (BindPhase::Tables, Duration::from_micros(750)));
    }
    #[test]
    fn rt_preparation_is_independent_of_driver_timing() {
        for kind in ["idxhead", "idxkernel", "idxblocks", "idxblockkernel"] {
            assert!(selected(kind, parse("packedreads").unwrap()));
            assert!(selected(kind, parse("all").unwrap()));
            assert!(!selected(kind, parse("rtprep").unwrap()));
        }
        for kind in ["rtprep", "rtinputs", "rtsize", "rtrefresh", "rtfinish"] {
            assert!(selected(kind, parse("rtprep").unwrap()));
            assert!(selected(kind, parse("all").unwrap()));
            assert!(!selected(kind, parse("rtbuild").unwrap()));
        }
    }
    #[test]
    fn sparse_compute_probes_are_independent() {
        let step = std::cell::Cell::new(0);
        let picks: Vec<_> = (0..124).filter(|_| due(&step)).collect();
        assert_eq!(picks, [0, 61, 122]);
        for kind in ["bindprobe", "dispatchprobe"] {
            assert!(selected(kind, parse("dispatchsample").unwrap()));
            assert!(selected(kind, ALL));
            assert!(!selected(kind, parse("recording,bindphases").unwrap()));
        }
    }
    #[test]
    fn selectors() {
        assert_eq!(parse(""), Ok(ALL));
        assert_eq!(parse("ALL"), Ok(ALL));
        assert_eq!(parse("none"), Ok(0));
        let wakes = parse("wakes").unwrap();
        let scheduler = parse("scheduler").unwrap();
        for kind in ["wait", "ask", "set"] {
            assert!(selected(kind, wakes) && selected(kind, scheduler));
        }
        for kind in ["site", "eventset", "semaphore", "mutex"] {
            assert!(selected(kind, wakes) && selected(kind, ALL));
            assert!(!selected(kind, scheduler) && !selected(kind, 0));
        }
        for k in ["quiet", "quietstack"] {
            assert!(selected(k, ALL) && selected(k, parse("cpu,quiet").unwrap()));
            assert!(!selected(k, parse("cpu").unwrap()) && !selected(k, parse("quiet").unwrap()));
        }
        assert!(parse("cpu,unknown").is_err());
        let bits = parse(" GPU, submission,gpu ").unwrap();
        assert!(selected("phase", bits) && selected("signal", bits) && selected("returned", bits));
        assert!(!selected("sample", bits) && !selected("wait", bits));
        for (i, k) in [
            "sample", "sleep", "miplock", "phase", "relay", "closed", "ready", "pick", "pso",
            "read", "dxgi", "site",
        ]
        .iter()
        .enumerate()
        {
            if i == 3 {
                let links = parse("listlinks").unwrap();
                assert!(selected("ticketlist", links) && selected("phase", links));
                assert!(selected("phase", 1 << i) && !selected("ticketlist", 1 << i));
                assert!(!selected("phase", ALL ^ (links | (1 << i))));
                continue;
            }
            assert!(selected(k, 1 << i));
            assert!(!selected(k, ALL ^ (1 << i)));
        }
    }
    #[test]
    fn blocked_export_does_not_block_producers_or_lose_the_tail() {
        // Pause midway through the first row, after the writer has detached
        // a batch. The original producer must be able to reuse the same lane.
        struct Sink {
            bytes: Vec<u8>,
            ready: SyncSender<()>,
            resume: Receiver<()>,
            paused: bool,
        }
        impl Write for Sink {
            fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
                if !self.paused && self.bytes.contains(&b'\n') {
                    self.paused = true;
                    self.ready.send(()).unwrap();
                    self.resume.recv_timeout(Duration::from_secs(5)).unwrap();
                }
                self.bytes.extend_from_slice(bytes);
                Ok(bytes.len())
            }
            fn flush(&mut self) -> std::io::Result<()> {
                Ok(())
            }
        }
        let (bank, rx) = Bank::new(16 * BLOCK);
        let (ready, writing) = sync_channel(1);
        let (resume, wait) = sync_channel(1);
        let mut sink = Sink {
            bytes: Vec::new(),
            ready,
            resume: wait,
            paused: false,
        };
        let emit = |id| {
            bank.put(Event {
                at: id,
                frame: 1,
                cycles: 2,
                tid: 3,
                kind: "test",
                a: 0,
                b: 0,
                c: 0,
            })
        };
        let done = std::sync::atomic::AtomicBool::new(false);
        std::thread::scope(|s| {
            let flag = &done;
            s.spawn(move || {
                emit(0);
                writing.recv_timeout(Duration::from_secs(5)).unwrap();
                // Include a burst large enough to use the shared fallback.
                for id in 1..=BLOCK as u64 + 1 {
                    emit(id);
                }
                std::thread::scope(|workers| {
                    for i in 0..6 {
                        workers.spawn(move || {
                            for j in 0..37 {
                                emit(BLOCK as u64 + 2 + i * 37 + j);
                            }
                        });
                    }
                });
                flag.store(true, std::sync::atomic::Ordering::Release);
                resume.send(()).unwrap();
            });
            bank.save_until(rx, &mut sink, || {
                done.load(std::sync::atomic::Ordering::Acquire)
            })
            .unwrap();
        });
        let count = BLOCK + 2 + 6 * 37;
        let csv = String::from_utf8(sink.bytes).unwrap();
        assert!(
            csv.lines()
                .last()
                .unwrap()
                .contains(&format!("complete,{count},0,"))
        );
        let mut ids = csv
            .lines()
            .skip(1)
            .take(count)
            .map(|row| row.split(',').next().unwrap().parse::<usize>().unwrap())
            .collect::<Vec<_>>();
        ids.sort_unstable();
        assert_eq!(ids, (0..count).collect::<Vec<_>>());
    }
    #[test]
    fn partial_lane_and_busy_lane_survive_producer_exit() {
        let (bank, rx) = Bank::new(2 * BLOCK);
        let event = |i| Event {
            at: i,
            tid: 7,
            frame: 2,
            cycles: 3,
            kind: "test",
            a: 0,
            b: 0,
            c: 0,
        };
        std::thread::scope(|s| {
            s.spawn(|| {
                bank.put(event(1));
                let locked = bank.lanes[0].0.lock().unwrap();
                assert_eq!(locked.len(), 1);
                bank.put(event(2));
                assert_eq!(locked.len(), 1);
            });
        });
        let mut bytes = Vec::new();
        bank.save(rx, &mut bytes, Instant::now()).unwrap();
        let csv = String::from_utf8(bytes).unwrap();
        assert!(csv.contains("\n1,2,7,3,test,"));
        assert!(csv.contains("\n2,2,7,3,test,"));
        assert!(csv.contains("complete,2,0,"));
    }
    #[test]
    fn parallel_chunks_and_overflow() {
        const CHUNK: usize = 1024;
        let (bank, rx) = Bank::new(4 * CHUNK);
        std::thread::scope(|s| {
            for tid in 1..=4 {
                let bank = &bank;
                s.spawn(move || {
                    for i in 0..CHUNK {
                        bank.put(Event {
                            tid,
                            at: i as u64,
                            frame: 1,
                            cycles: 1,
                            kind: "record",
                            a: 0,
                            b: 0,
                            c: 0,
                        });
                    }
                });
            }
        });
        assert_eq!(bank.lost.load(Relaxed), 0);
        // All lanes are full, including the shared overflow queue.
        bank.put(Event {
            tid: 5,
            at: 0,
            frame: 1,
            cycles: 1,
            kind: "extra",
            a: 0,
            b: 0,
            c: 0,
        });
        let mut bytes = Vec::new();
        bank.save(rx, &mut bytes, Instant::now()).unwrap();
        let text = String::from_utf8(bytes).unwrap();
        assert!(text.contains("complete,4096,1,"));
        for tid in 1..=4 {
            assert_eq!(text.matches(&format!(",{tid},1,record,")).count(), CHUNK);
        }
    }
}
