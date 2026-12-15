//! Standalone, synthetic capture for checking the offline inspector. No renderer required.
use larp_recorder as recorder;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

static FRAME: AtomicU64 = AtomicU64::new(0);

fn main() {
    recorder::prepare(|| FRAME.load(Ordering::Relaxed), "recorder-example");
    recorder::begin();
    let csv = recorder::profile()
        .expect("set LARP_HANDOFF_CAPTURE to a relative .csv path")
        .with_file_name("handoff.csv");
    for (id, delay) in [0, 16, 42, 16].into_iter().enumerate() {
        FRAME.store(id as u64 + 1, Ordering::Relaxed);
        if id == 2 && recorder::requested("lockwait") {
            let mutex = std::sync::Mutex::new(());
            std::thread::scope(|scope| {
                let (probe, guard) = recorder::lockspan::lock(7, &mutex);
                let (tx, rx) = std::sync::mpsc::sync_channel(0);
                let shared = &mutex;
                scope.spawn(move || {
                    tx.send(()).unwrap();
                    let (probe, guard) = recorder::lockspan::lock(7, shared);
                    probe.unlock(guard);
                });
                rx.recv_timeout(Duration::from_secs(2)).unwrap();
                std::thread::sleep(Duration::from_millis(delay));
                probe.unlock(guard);
            });
        } else {
            std::thread::sleep(Duration::from_millis(delay));
        }
        recorder::mark("present", 0, 0, 0);
        recorder::mark("returned", 0, 0, 0);
    }

    // A real host stays alive. This short example must let the async export finish.
    let deadline = Instant::now() + recorder::window() + Duration::from_secs(5);
    loop {
        if std::fs::read_to_string(&csv).is_ok_and(|s| {
            s.ends_with('\n')
                && s.lines()
                    .last()
                    .is_some_and(|line| {
                        let mut fields = line.split(',');
                        fields.nth(4) == Some("complete")
                            && fields.next().and_then(|v| v.parse::<usize>().ok()) == Some(s.lines().count() - 2)
                            && fields.next() == Some("0")
                    })
        }) {
            println!("{}", csv.display());
            return;
        }
        assert!(
            Instant::now() < deadline,
            "use LARP_RECORDER_FEATURES=presentation with no capture delay"
        );
        std::thread::sleep(Duration::from_millis(50));
    }
}
