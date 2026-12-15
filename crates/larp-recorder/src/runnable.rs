//! Observe runnable threads without elevation, suspension or a machine-wide trace.
//! A pair of ready observations with no intervening dispatch is a lower bound.
use std::time::{Duration, Instant};
use windows_sys::Wdk::System::Threading::NtQueryInformationThread;
use windows_sys::Win32::Foundation::{CloseHandle, HANDLE, INVALID_HANDLE_VALUE};
use windows_sys::Win32::System::{
    Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, TH32CS_SNAPTHREAD, THREADENTRY32, Thread32First, Thread32Next,
    },
    Threading::{
        GetCurrentProcessId, GetCurrentThreadId, GetProcessIdOfThread, OpenThread,
        THREAD_QUERY_INFORMATION,
    },
    WindowsProgramming::SYSTEM_THREAD_INFORMATION,
};

struct Owned(HANDLE);
impl Drop for Owned {
    fn drop(&mut self) {
        // SAFETY: exactly one owned, successful OpenThread or snapshot.
        unsafe { CloseHandle(self.0) };
    }
}

struct Thread {
    handle: Owned,
    id: u32,
    ready: Option<(Instant, u32)>,
}

fn refresh(threads: &mut Vec<Thread>) {
    // SAFETY: process and thread IDs are read-only. No target is suspended.
    let (pid, me, snap) = unsafe {
        (
            GetCurrentProcessId(),
            GetCurrentThreadId(),
            CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0),
        )
    };
    if snap == INVALID_HANDLE_VALUE {
        return;
    }
    let snap = Owned(snap);
    let mut e = THREADENTRY32 {
        dwSize: size_of::<THREADENTRY32>() as u32,
        ..Default::default()
    };
    // SAFETY: the snapshot stays live and the output struct is sized.
    let mut more = unsafe { Thread32First(snap.0, &mut e) };
    while more != 0 {
        let id = e.th32ThreadID;
        if e.th32OwnerProcessID == pid && id != me && !threads.iter().any(|t| t.id == id) {
            // SAFETY: OpenThread validates the ID. Verify process membership
            // again after opening in case of ID reuse since the snapshot.
            let raw = unsafe { OpenThread(THREAD_QUERY_INFORMATION, 0, id) };
            if !raw.is_null() {
                let handle = Owned(raw);
                // SAFETY: the query handle is open.
                if unsafe { GetProcessIdOfThread(raw) } == pid {
                    threads.push(Thread {
                        handle,
                        id,
                        ready: None,
                    });
                }
            }
        }
        e.dwSize = size_of::<THREADENTRY32>() as u32;
        // SAFETY: same owned snapshot and initialized entry.
        more = unsafe { Thread32Next(snap.0, &mut e) };
    }
}

fn query(handle: HANDLE) -> Result<SYSTEM_THREAD_INFORMATION, u32> {
    let mut data = SYSTEM_THREAD_INFORMATION::default();
    let mut bytes = 0;
    // SAFETY: ThreadSystemThreadInformation (40) writes one sized native
    // SYSTEM_THREAD_INFORMATION. Reject unavailable or changed layouts.
    let status = unsafe {
        NtQueryInformationThread(
            handle,
            40,
            (&mut data as *mut SYSTEM_THREAD_INFORMATION).cast(),
            size_of_val(&data) as u32,
            &mut bytes,
        )
    };
    if status < 0 || bytes as usize != size_of_val(&data) {
        return Err(status as u32);
    }
    Ok(data)
}

fn observe(
    first: &mut Option<(Instant, u32)>,
    now: Instant,
    state: u32,
    switches: u32,
) -> Option<u64> {
    // Ready, Standby, DeferredReady. Waiting and running break the chain.
    if !matches!(state, 1 | 3 | 7) {
        *first = None;
        return None;
    }
    let (at, count) = first.get_or_insert((now, switches));
    if switches != *count {
        *at = now;
        *count = switches;
    }
    Some(now.duration_since(*at).as_micros() as u64)
}

pub(super) fn run(start: Instant) {
    if !crate::requested("runready") {
        return;
    }
    let task = std::thread::Builder::new()
        .name("recorder-ready".into())
        .spawn(move || {
            let mut threads = Vec::new();
            let mut next = start;
            std::thread::sleep(start.saturating_duration_since(Instant::now()));
            let mut reported = false;
            while crate::active() {
                if Instant::now() >= next {
                    refresh(&mut threads);
                    next = Instant::now() + Duration::from_secs(1);
                }
                for t in &mut threads {
                    match query(t.handle.0) {
                        Ok(info) => {
                            let at = Instant::now();
                            // Reserved3 is ContextSwitches in the native layout.
                            if let Some(us) =
                                observe(&mut t.ready, at, info.ThreadState, info.Reserved3)
                            {
                                crate::mark_at(
                                    at,
                                    "runready",
                                    t.id.into(),
                                    us,
                                    info.ThreadState.into(),
                                );
                            }
                        }
                        Err(code) => {
                            t.ready = None;
                            if !reported {
                                crate::mark("runerror", t.id.into(), code.into(), 0);
                                reported = true;
                            }
                        }
                    }
                }
                std::thread::sleep(Duration::from_millis(2));
            }
        });
    if let Err(error) = task {
        tracing::warn!(%error, "recorder ready sampler unavailable");
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn scheduling_bounds_reset_on_dispatch_or_sleep() {
        let mut first = None;
        let t = Instant::now();
        let later = t + Duration::from_millis(3);
        assert_eq!(observe(&mut first, t, 1, 7), Some(0));
        assert_eq!(observe(&mut first, later, 3, 7), Some(3000));
        assert_eq!(observe(&mut first, later, 1, 8), Some(0));
        assert_eq!(observe(&mut first, later, 5, 8), None);
        assert_eq!(observe(&mut first, later, 7, 8), Some(0));
    }
    #[test]
    fn windows_reports_the_running_thread() {
        // SAFETY: a pseudo handle for this thread, never closed.
        let h = unsafe { windows_sys::Win32::System::Threading::GetCurrentThread() };
        let data = query(h).unwrap();
        assert_eq!(data.ThreadState, 2);
    }
}
