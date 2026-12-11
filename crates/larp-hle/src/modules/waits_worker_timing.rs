use std::cell::Cell;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use windows_sys::Win32::Foundation::{GetLastError, HANDLE, SetLastError, WAIT_OBJECT_0};
use windows_sys::Win32::System::Diagnostics::Debug::{ReadProcessMemory, RtlCaptureStackBackTrace};
use windows_sys::Win32::System::Threading::{
    GetCurrentProcess, GetCurrentThreadId, ReleaseSemaphore as host_release_semaphore,
    WaitForMultipleObjects as host_wait_multiple,
};

const SLOW: Duration = Duration::from_millis(20);
const MAX_WAITERS: usize = 256;

#[derive(Clone, Copy)]
struct Waiter {
    handle: usize,
    tid: u32,
    start: Instant,
}

static WAITERS: Mutex<Vec<Waiter>> = Mutex::new(Vec::new());
thread_local! { static LAST_WAKE: Cell<Option<Instant>> = const { Cell::new(None) }; }

pub(super) fn enabled() -> bool {
    if std::env::var("CNF_TITLE_WORKER_TIMING").as_deref() != Ok("1") {
        return false;
    }
    WAITERS
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .reserve(MAX_WAITERS);
    tracing::info!(
        threshold_us = SLOW.as_micros() as u64,
        "title worker timing enabled"
    );
    true
}

fn title_rva(address: usize) -> Option<usize> {
    let base = crate::runtime::main_image()?;
    address
        .checked_sub(base)
        .filter(|&rva| rva < super::runtime::image_size(base))
}

fn title_stack() -> [usize; 12] {
    let mut frames = [std::ptr::null_mut(); 24];
    // SAFETY: Windows writes at most the number of entries in the local array.
    let n = unsafe {
        RtlCaptureStackBackTrace(
            0,
            frames.len() as u32,
            frames.as_mut_ptr(),
            std::ptr::null_mut(),
        )
    };
    let mut rvas = [0; 12];
    for (out, rva) in rvas.iter_mut().zip(
        frames[..usize::from(n)]
            .iter()
            .filter_map(|&frame| title_rva(frame as usize)),
    ) {
        *out = rva;
    }
    rvas
}

pub(super) fn wait(handle: HANDLE, timeout: u32, caller: usize, call: impl FnOnce() -> u32) -> u32 {
    wait_for(&[handle as usize], timeout, caller, call)
}

fn wait_for(handles: &[usize], timeout: u32, caller: usize, call: impl FnOnce() -> u32) -> u32 {
    if timeout == 0 {
        return call();
    }
    // SAFETY: these calls access only the calling thread's Win32 state.
    let (original_error, tid) = unsafe { (GetLastError(), GetCurrentThreadId()) };
    let start = Instant::now();
    {
        let mut waiters = WAITERS.lock().unwrap_or_else(|e| e.into_inner());
        if handles.len() <= MAX_WAITERS - waiters.len() {
            waiters.extend(handles.iter().map(|&handle| Waiter { handle, tid, start }));
        }
    }
    unsafe { SetLastError(original_error) };
    let result = call();
    let error = unsafe { GetLastError() };
    let end = Instant::now();
    let elapsed = end.duration_since(start);
    {
        let mut waiters = WAITERS.lock().unwrap_or_else(|e| e.into_inner());
        waiters.retain(|w| w.tid != tid || w.start != start);
    }
    if result.wrapping_sub(WAIT_OBJECT_0) < handles.len() as u32 {
        LAST_WAKE.set(Some(end));
    }
    if elapsed >= SLOW {
        tracing::info!(
            tid, handles = ?handles, caller_rva = ?title_rva(caller),
            elapsed_us = elapsed.as_micros() as u64, timeout_ms = timeout, result,
            title_stack_rvas = ?title_stack(), "title worker wait"
        );
    }
    unsafe { SetLastError(error) };
    result
}

#[allow(non_snake_case)]
pub(super) extern "system" fn WaitForMultipleObjects(
    count: u32,
    handles: *const HANDLE,
    wait_all: i32,
    timeout: u32,
) -> u32 {
    let call = || unsafe { host_wait_multiple(count, handles, wait_all, timeout) };
    if !(1..=64).contains(&count) || timeout == 0 {
        return call();
    }
    let original_error = unsafe { GetLastError() };
    let mut snapshot = [0usize; 64];
    let bytes = count as usize * size_of::<HANDLE>();
    // SAFETY: the destination is a local array, and Windows validates the title's
    // pointer. If the diagnostic read fails, the original wait still runs.
    let read = unsafe {
        ReadProcessMemory(
            GetCurrentProcess(),
            handles.cast(),
            snapshot.as_mut_ptr().cast(),
            bytes,
            std::ptr::null_mut(),
        )
    };
    unsafe { SetLastError(original_error) };
    if read == 0 {
        return call();
    }
    wait_for(&snapshot[..count as usize], timeout, 0, call)
}

#[allow(non_snake_case)]
#[unsafe(naked)]
pub(super) extern "system" fn ReleaseSemaphore(
    _handle: HANDLE,
    _count: i32,
    _previous: *mut i32,
) -> i32 {
    core::arch::naked_asm!("mov r9, [rsp]", "jmp {from}", from = sym release_from)
}

extern "system" fn release_from(
    handle: HANDLE,
    count: i32,
    previous: *mut i32,
    caller: usize,
) -> i32 {
    let original_error = unsafe { GetLastError() };
    let now = Instant::now();
    let signal = {
        let waiters = WAITERS.lock().unwrap_or_else(|e| e.into_inner());
        waiters
            .iter()
            .filter(|waiter| {
                waiter.handle == handle as usize
                    && now.saturating_duration_since(waiter.start) >= SLOW
            })
            .min_by_key(|waiter| waiter.start)
            .copied()
    };
    // SAFETY: pass the title's arguments directly to the original Windows API.
    unsafe { SetLastError(original_error) };
    let result = unsafe { host_release_semaphore(handle, count, previous) };
    let error = unsafe { GetLastError() };
    if let Some(waiter) = signal.filter(|_| result != 0) {
        // Time since this thread's last observed wake includes any subsequent
        // CPU work and waits. The scheduler trace separates those components.
        let since_wake_us = LAST_WAKE
            .get()
            .map(|wake| now.saturating_duration_since(wake).as_micros() as u64);
        tracing::info!(
            tid = unsafe { GetCurrentThreadId() }, waiter_tid = waiter.tid, handle = waiter.handle,
            caller_rva = ?title_rva(caller), waited_before_signal_us = now.duration_since(waiter.start).as_micros() as u64,
            since_wake_us = ?since_wake_us, release_count = count, title_stack_rvas = ?title_stack(),
            "title worker semaphore signal"
        );
    }
    unsafe { SetLastError(error) };
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows_sys::Win32::Foundation::{CloseHandle, WAIT_FAILED};
    use windows_sys::Win32::System::Threading::CreateSemaphoreW;

    #[test]
    fn timing_preserves_semaphore_and_wait_results() {
        // SAFETY: the test owns both handles and closes them after the waits.
        unsafe {
            let first = CreateSemaphoreW(std::ptr::null(), 0, 1, std::ptr::null());
            let second = CreateSemaphoreW(std::ptr::null(), 0, 1, std::ptr::null());
            assert!(!first.is_null() && !second.is_null());
            let handles = [first, second];
            let mut previous = -1;
            assert_ne!(ReleaseSemaphore(second, 1, &mut previous), 0);
            assert_eq!(previous, 0);
            assert_eq!(
                WaitForMultipleObjects(2, handles.as_ptr(), 0, 10),
                WAIT_OBJECT_0 + 1
            );
            assert_eq!(WaitForMultipleObjects(2, handles.as_ptr(), 0, 0), 258);
            assert_ne!(CloseHandle(first), 0);
            assert_ne!(CloseHandle(second), 0);

            let invalid = [std::ptr::null_mut()];
            let baseline = host_wait_multiple(1, invalid.as_ptr(), 0, 10);
            let baseline_error = GetLastError();
            let actual = WaitForMultipleObjects(1, invalid.as_ptr(), 0, 10);
            let actual_error = GetLastError();
            assert_eq!(baseline, WAIT_FAILED);
            assert_eq!(actual, baseline);
            assert_eq!(actual_error, baseline_error);
        }
    }
}
