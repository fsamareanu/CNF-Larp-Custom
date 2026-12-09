//! Priority-only port of the DILIH recording policy. Existing CPU placement
//! still owns affinity. Unknown title layouts pass through unchanged.

use super::host;
use std::collections::HashMap;
use std::ffi::c_void;
use std::sync::{Mutex, OnceLock};

const TRAMPOLINE: usize = 0x2215ea0;
const RENDER: usize = 0x23cefb0;
const RECORDER: usize = 0x43c4140;
const PROLOGUE: [u8; 21] = [
    0x56, 0x48, 0x83, 0xec, 0x20, 0x65, 0x48, 0x8b, 0x14, 0x25, 0x58, 0, 0, 0,
    0x48, 0x89, 0xce, 0x48, 0x8b, 0x41, 0x10,
];
const HIGHEST: i32 = 2;

// Keep a handle while tracking each thread ID. Reap dead threads before
// recording new IDs, and query liveness before replacing a priority request.
static RECORDERS: OnceLock<Mutex<HashMap<u32, usize>>> = OnceLock::new();

fn policy(mode: Option<&str>, parts: Option<&str>) -> bool {
    matches!(mode.map(str::trim), None | Some("1" | "on"))
        && parts.is_none_or(|parts| parts.trim() == "priority")
}

fn enabled() -> bool {
    static ENABLED: OnceLock<bool> = OnceLock::new();
    *ENABLED.get_or_init(|| {
        let mode = std::env::var("LARP_RECORD_SIDE").ok();
        let parts = std::env::var("LARP_RECORD_SIDE_PARTS").ok();
        let active = policy(mode.as_deref(), parts.as_deref());
        tracing::info!(active, "title threads: priority-only render and recording policy");
        active
    })
}

fn process() -> *mut c_void {
    host!("kernel32.dll", "GetCurrentProcess": extern "system" fn() -> *mut c_void)()
}

fn read<const N: usize>(address: usize) -> Option<[u8; N]> {
    let read = host!("kernel32.dll", "ReadProcessMemory": extern "system" fn(*mut c_void, *const c_void, *mut c_void, usize, *mut usize) -> i32);
    let mut bytes = [0u8; N];
    let mut count = 0;
    (read(process(), address as *const c_void, bytes.as_mut_ptr().cast(), N, &mut count) != 0 && count == N)
        .then_some(bytes)
}

fn accepted_prologue(bytes: [u8; 21]) -> bool {
    bytes == PROLOGUE
        || (bytes[..5] == PROLOGUE[..5] && bytes[5] == 0xe8
            && bytes[10..14] == [0x0f, 0x1f, 0x40, 0] && bytes[14..] == PROLOGUE[14..])
}

pub(super) fn classifies(start: usize, parameter: usize) -> bool {
    if !enabled() {
        return false;
    }
    let Some(trampoline) = crate::runtime::main_image().and_then(|base| base.checked_add(TRAMPOLINE)) else {
        return false;
    };
    if start != trampoline || !read::<21>(start).is_some_and(accepted_prologue) {
        return false;
    }
    let base = trampoline - TRAMPOLINE;
    read::<8>(parameter)
        .and_then(|entry| usize::from_le_bytes(entry).checked_sub(base))
        .is_some_and(|entry| matches!(entry, RENDER | RECORDER))
}

fn thread_id(thread: *mut c_void) -> u32 {
    host!("kernel32.dll", "GetThreadId": extern "system" fn(*mut c_void) -> u32)(thread)
}

fn running(handle: usize) -> bool {
    const WAIT_TIMEOUT: u32 = 258;
    host!("kernel32.dll", "WaitForSingleObject": extern "system" fn(*mut c_void, u32) -> u32)(handle as *mut c_void, 0)
        == WAIT_TIMEOUT
}

pub(super) fn created(thread: *mut c_void) {
    let id = thread_id(thread);
    if id == 0 {
        return;
    }
    let duplicate = host!("kernel32.dll", "DuplicateHandle": extern "system" fn(*mut c_void, *mut c_void, *mut c_void, *mut *mut c_void, u32, i32, u32) -> i32);
    let mut handle = std::ptr::null_mut();
    if duplicate(process(), thread, process(), &mut handle, 0, 0, 2) == 0 {
        return;
    }
    let close = host!("kernel32.dll", "CloseHandle": extern "system" fn(*mut c_void) -> i32);
    let mut known = RECORDERS.get_or_init(|| Mutex::new(HashMap::new())).lock().unwrap_or_else(|e| e.into_inner());
    known.retain(|_, old| {
        if running(*old) {
            return true;
        }
        close(*old as *mut c_void);
        false
    });
    if let Some(old) = known.insert(id, handle as usize) {
        close(old as *mut c_void);
    }
    let set = host!("kernel32.dll", "SetThreadPriority": extern "system" fn(*mut c_void, i32) -> i32);
    if set(thread, HIGHEST) == 0 {
        tracing::warn!(id, "title threads: host refused render or recording priority");
    }
}

pub(super) fn priority(thread: *mut c_void, asked: i32) -> Option<i32> {
    if matches!(asked, 0x10000 | 0x20000) {
        return None;
    }
    let known = RECORDERS.get()?.lock().unwrap_or_else(|e| e.into_inner());
    known.get(&thread_id(thread)).copied().filter(|handle| running(*handle)).map(|_| HIGHEST)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn priority_policy_keeps_affinity_modes_out() {
        assert!(policy(None, None));
        assert!(policy(Some("1"), Some(" priority ")));
        assert!(!policy(Some("0"), None));
        assert!(!policy(Some("1"), Some("priority,reserve")));
    }

    #[test]
    fn trampoline_accepts_only_native_and_loader_tls_shapes() {
        assert!(accepted_prologue(PROLOGUE));
        let mut patched = PROLOGUE;
        patched[5..14].copy_from_slice(&[0xe8, 1, 2, 3, 4, 0x0f, 0x1f, 0x40, 0]);
        assert!(accepted_prologue(patched));
        patched[18] ^= 1;
        assert!(!accepted_prologue(patched));
    }
}
