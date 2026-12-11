//! Opt-in per-thread timing for indirect recording and host queue submission.
//! Report a recorder's previous frame when it next records. The last frame
//! may have no report if the thread stops recording.

use std::cell::RefCell;
use std::sync::OnceLock;
use std::time::Instant;

const RECORD_THRESHOLD_US: u64 = 2_000;
const SUBMIT_THRESHOLD_US: u64 = 1_000;

pub(crate) fn start() -> Option<Instant> {
    static ENABLED: OnceLock<bool> = OnceLock::new();
    ENABLED
        .get_or_init(|| {
            let enabled = std::env::var("CNF_INDIRECT_TIMING").as_deref() == Ok("1");
            if enabled {
                tracing::info!(
                    record_threshold_us = RECORD_THRESHOLD_US,
                    submit_threshold_us = SUBMIT_THRESHOLD_US,
                    "indirect timing enabled"
                );
            }
            enabled
        })
        .then(Instant::now)
}

#[derive(Default)]
struct RecorderFrame {
    frame: u64,
    guest_calls: u64,
    host_calls: u64,
    prepare_us: u64,
    host_us: u64,
    longest_host_us: u64,
    largest_total_us: u64,
    largest_kind: u32,
    largest_stride: u32,
    largest_max: u32,
    largest_has_count: bool,
    largest_list: (u64, u64),
    largest_pipeline: String,
}

thread_local! {
    static RECORDER: RefCell<RecorderFrame> = RefCell::new(RecorderFrame::default());
}

fn report(row: &RecorderFrame) {
    if row.prepare_us + row.host_us < RECORD_THRESHOLD_US {
        return;
    }
    tracing::info!(
        title_frame = row.frame, tid = unsafe { windows_sys::Win32::System::Threading::GetCurrentThreadId() },
        guest_calls = row.guest_calls, host_calls = row.host_calls, prepare_us = row.prepare_us,
        host_us = row.host_us, longest_host_us = row.longest_host_us,
        largest_total_us = row.largest_total_us, kind = row.largest_kind, stride = row.largest_stride,
        max_commands = row.largest_max, count_buffer = row.largest_has_count, list = ?row.largest_list,
        pipeline = %row.largest_pipeline, "indirect recording timing"
    );
}

pub(crate) struct Call {
    started: Option<Instant>,
    prepare_us: u64,
    host_us: u64,
    longest_host_us: u64,
    host_calls: u64,
}

impl Call {
    pub(crate) fn new(started: Option<Instant>) -> Self {
        Self {
            started,
            prepare_us: started.map_or(0, |t| t.elapsed().as_micros() as u64),
            host_us: 0,
            longest_host_us: 0,
            host_calls: 0,
        }
    }

    #[inline]
    pub(crate) fn host(&mut self, record: impl FnOnce()) {
        if self.started.is_none() {
            return record();
        }
        let t = Instant::now();
        record();
        let us = t.elapsed().as_micros() as u64;
        self.host_calls += 1;
        self.host_us += us;
        self.longest_host_us = self.longest_host_us.max(us);
    }

    pub(crate) fn finish(
        self,
        kind: u32,
        stride: u32,
        max: u32,
        count: bool,
        pipeline: &str,
        list: impl FnOnce() -> (u64, u64),
    ) {
        if self.started.is_none() {
            return;
        }
        let frame = crate::frame::current();
        let previous = RECORDER.with_borrow_mut(|row| {
            let previous = if row.frame != frame {
                Some(std::mem::replace(
                    row,
                    RecorderFrame {
                        frame,
                        ..Default::default()
                    },
                ))
            } else {
                None
            };
            row.guest_calls += 1;
            row.host_calls += self.host_calls;
            row.prepare_us += self.prepare_us;
            row.host_us += self.host_us;
            row.longest_host_us = row.longest_host_us.max(self.longest_host_us);
            let total_us = self.prepare_us + self.host_us;
            if total_us > row.largest_total_us {
                row.largest_total_us = total_us;
                row.largest_kind = kind;
                row.largest_stride = stride;
                row.largest_max = max;
                row.largest_has_count = count;
                row.largest_list = list();
                row.largest_pipeline.clear();
                row.largest_pipeline.push_str(pipeline);
            }
            previous
        });
        if let Some(previous) = previous {
            report(&previous);
        }
    }
}

pub(crate) fn submission(queue: usize, lists: usize, submit: impl FnOnce()) {
    let t = start();
    submit();
    if let Some(t) = t {
        let us = t.elapsed().as_micros() as u64;
        if us >= SUBMIT_THRESHOLD_US {
            tracing::info!(
                title_frame = crate::frame::current(),
                tid = unsafe { windows_sys::Win32::System::Threading::GetCurrentThreadId() },
                queue,
                lists,
                elapsed_us = us,
                "host ExecuteCommandLists timing"
            );
        }
    }
}
