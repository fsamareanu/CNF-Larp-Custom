//! Time an individual mutex acquisition and its critical section.
//! The producer publishes after unlock. Logical lock IDs never expose addresses.
use std::sync::{Condvar, Mutex, MutexGuard, PoisonError, TryLockError};
use std::time::Instant;

pub struct Probe {
    id: u32,
    acquired: Option<Instant>,
    wait_ns: u64,
    kind: &'static str,
}

fn ns(start: Instant, end: Instant) -> u64 {
    end.duration_since(start).as_nanos().min(u64::MAX as u128) as u64
}

/// One stable ID per mutex. The flag records an observed WouldBlock, not an
/// inference from elapsed time. Outside the window use the original lock.
pub fn lock<T>(id: u32, mutex: &Mutex<T>) -> (Probe, MutexGuard<'_, T>) {
    let mut probe = Probe {
        id,
        acquired: None,
        wait_ns: 0,
        kind: "lockfast",
    };
    if !crate::recording("lockwait") {
        return (probe, mutex.lock().unwrap_or_else(PoisonError::into_inner));
    }
    let start = Instant::now();
    let guard = match mutex.try_lock() {
        Ok(guard) => guard,
        Err(TryLockError::Poisoned(e)) => e.into_inner(),
        Err(TryLockError::WouldBlock) => {
            probe.kind = "lockwait";
            mutex.lock().unwrap_or_else(PoisonError::into_inner)
        }
    };
    let acquired = Instant::now();
    probe.acquired = Some(acquired);
    probe.wait_ns = ns(start, acquired);
    (probe, guard)
}

impl Probe {
    fn publish(&mut self, end: Instant) {
        if let Some(acquired) = self.acquired.take() {
            crate::handoff::lock_event(end, self.kind, self.id, self.wait_ns, ns(acquired, end));
        }
    }

    /// A condition wait releases the mutex. Split the hold here, and keep
    /// sleep plus reacquisition separate from ordinary mutex acquisition.
    pub fn wait<'a, T>(&mut self, cv: &Condvar, guard: MutexGuard<'a, T>) -> MutexGuard<'a, T> {
        if self.acquired.is_none() {
            return cv.wait(guard).unwrap_or_else(PoisonError::into_inner);
        }
        self.publish(Instant::now());
        let start = Instant::now();
        let guard = cv.wait(guard).unwrap_or_else(PoisonError::into_inner);
        let acquired = Instant::now();
        self.kind = "lockwake";
        self.acquired = Some(acquired);
        self.wait_ns = ns(start, acquired);
        guard
    }

    pub fn unlock<T>(mut self, guard: MutexGuard<'_, T>) {
        let end = self.acquired.map(|_| Instant::now());
        drop(guard);
        if let Some(end) = end {
            self.publish(end);
        }
    }
}
