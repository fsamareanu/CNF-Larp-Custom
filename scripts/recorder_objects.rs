//! Local dictionary. Keys and descriptions come from the inspector, never the trace.
use super::Frame;
use std::{
    fs::File,
    io::{self, BufWriter, Write},
    path::Path,
};
const TERMS: &[(&str, &str, &str)] = &[
    (
        "frame",
        "Frame and interval",
        "One interval between successive Present returns. The frame ID identifies the ending marker. Times are relative to capture start, which may be delayed after DLSS.",
    ),
    (
        "thread",
        "Thread",
        "A Windows thread ID for this process lifetime. Present thread marks the end of a frame. A signaling worker issued an observed release and may itself have waited for another worker.",
    ),
    (
        "site",
        "Caller and module offset",
        "The call site is a relative offset for this exact build. A matching symbol file is needed to name it. A CPU sample is an observation at one instant, not the duration of that function.",
    ),
    (
        "handle",
        "Handle",
        "A process-local reference to a synchronization object. The same value can be reused. Only one observed release during a successful wait is considered a candidate.",
    ),
    (
        "wait",
        "Wait",
        "Time in a recorded single-object wait. Zero result means success. Timeout and alertable returns do not identify a sender. Nested durations overlap their parents.",
    ),
    (
        "signal",
        "Release to return",
        "Time from entry into a successful signal call to wait return in microseconds. A short gap suggests that most of the delay preceded the release. It includes scheduling and the call itself.",
    ),
    (
        "semaphore",
        "Semaphore",
        "A release adds permits. A waiter consumes a permit. Multiple releases, missing waits and existing permits limit causal attribution.",
    ),
    (
        "eventset",
        "Event set",
        "A worker requested that Windows signal an event. Reset mode and other waiters can affect who wakes.",
    ),
    (
        "mutex",
        "Mutex release",
        "A worker released an ownership lock. A waiter may still need to acquire it.",
    ),
    (
        "set",
        "Fence notification",
        "A fence value and completion event can coordinate GPU and CPU work. Correlation with an event alone cannot identify the GPU command.",
    ),
    (
        "ticket",
        "Submission ticket",
        "A sequence number for a queued submission or a queue operation. A merged batch finishes several consecutive tickets together. Its last ticket is the completion watermark.",
    ),
    (
        "list",
        "Command list",
        "A recording of graphics or compute commands. A slot gives the order in a submission. A list ID can be reused after reset and is not a permanent resource name.",
    ),
    (
        "drain",
        "Queue drain",
        "The caller waits through a target ticket before proceeding. A drain can include earlier work and overlap worker execution. It is not necessarily time waiting for the GPU.",
    ),
    (
        "stage",
        "FIFO stage",
        "Exclusive time inside a phase of first-in, first-out submission processing. Most is the limit on outstanding lists. Join waits for accompanying work. Times on different workers may overlap.",
    ),
    (
        "bind",
        "Pipeline binding",
        "A bind prepares pipeline state and resources for a draw or dispatch. Only binds lasting at least 100 microseconds are retained. Other bind work subtracts the measured pipeline call, including overhead and any descheduling.",
    ),
    (
        "pipelinebind",
        "SetPipelineState",
        "The CPU call selects a graphics or compute pipeline for a command list. It is measured inside the bind. It is neither shader compilation time nor GPU execution time.",
    ),
    (
        "recording",
        "Command recording",
        "Recorded commands include draws and compute dispatches. Counts belong to the recording thread between list closes. A close ends the list and a reset starts another recording.",
    ),
    (
        "submission",
        "Submission",
        "A worker prepares lists and hands them to the graphics queue. Delayed submissions can block a later drain.",
    ),
    (
        "descriptors",
        "Descriptor work",
        "Resource views tell shaders how to access buffers or textures. Resolution locates a view and publication makes the resulting descriptors available.",
    ),
    (
        "memory",
        "Mip memory",
        "Mip levels are texture resolutions. A ready hit reuses an available buffer. Allocation size is in bytes. Worker durations from overlapping requests cannot be summed into frame time.",
    ),
    (
        "storage",
        "Storage",
        "A request can spend time reading, unpacking and publishing data. Overlap with a frame does not establish a dependency.",
    ),
    (
        "shaders",
        "Shader and pipeline work",
        "The application may create a pipeline or read a cached blob. A concurrent compilation does not establish a blocking wait.",
    ),
    (
        "presentation",
        "Present and DXGI",
        "Present hands an image to the swap chain. DXGI wall time may include waiting for queue space. It does not measure display latency.",
    ),
    (
        "gpu",
        "GPU synchronization",
        "Fences coordinate queue progress with CPU work. A CPU wait can reflect earlier queue dependencies.",
    ),
    (
        "scheduler",
        "Scheduler",
        "Recorded waits and sleeps explain when a thread could not proceed. A timestamp alone does not distinguish runnable time from execution.",
    ),
    (
        "locks",
        "Shared locks",
        "Contention occurs when another owner holds a shared resource. Look for repeated waits and matching ownership intervals.",
    ),
    (
        "cpu",
        "CPU cycles and samples",
        "Cycle deltas span retained events on the same thread. Compare rates and coverage across similar workloads. The values do not measure elapsed time directly.",
    ),
    (
        "wakes",
        "Worker handoff",
        "Follow each indentation to the worker on which the preceding row depended. Sender matches are hypotheses. Unobserved signals or competing waits can change the interpretation.",
    ),
    (
        "listlinks",
        "Queue list links",
        "Records the original command-list identities for each submission ticket. Does not change submission order. IDs are displayed only in the local report.",
    ),
    (
        "percentile",
        "P95 and P99",
        "95 or 99 percent of measured intervals completed within this duration. Lower values mean a shorter slow tail.",
    ),
    (
        "peer",
        "Comparison frame",
        "A nearby frame of at most 25 ms with similar counts where available. Missing counters weaken the comparison.",
    ),
    (
        "unknown",
        "Unclassified time",
        "No matching recorded span explains this time. It may include uninstrumented work, preemption or incomplete coverage.",
    ),
    (
        "activity",
        "Activity",
        "Measured wall time for a recorded operation. A long concurrent operation may have no dependency on the frame.",
    ),
];
pub(super) fn term(s: &'static str) -> String {
    let key = match s {
        "Host before DXGI" | "DXGI" | "present" | "dxgi" | "pacing" | "reflex" | "cap" => "presentation",
        "sleep" => "scheduler",
        "mip" | "mip allocation" | "mipfresh" | "mipreuse" | "mipbusy" | "texalias" | "texcommit" | "texpiece" => "memory",
        "read" | "unpack" | "landing" | "mipreg" | "mipissue" | "mipjob" => "storage",
        "closed" | "commands" | "reset" => "recording",
        "jobgate" | "jobentry" | "jobrun" => "submission",
        "jobahead" | "joborder" | "jobpops" | "jobreserve" | "jobflags" | "jobqueue" | "jobpick" => "submission",
        "finished" | "queued" | "batch" | "execpart" | "execute" => "submission",
        "compile" | "blob" | "pso" | "psowait" | "psomake" => "shaders",
        "pick" | "resolve" | "heap" | "publish" | "publication" | "descriptor resolution" => {
            "descriptors"
        }
        "relay" | "reach" => "gpu",
        _ if s.contains("lock") => "locks",
        _ if TERMS.iter().any(|v| v.0 == s) => s,
        _ => "activity",
    };
    format!("<a href='objects.html#{key}'>{s}</a>")
}
pub(super) fn write_page(dir: &Path, rows: &[Frame]) -> io::Result<()> {
    let mut out = BufWriter::new(File::create_new(dir.join("objects.html"))?);
    writeln!(
        out,
        "{}<a href='index.html'>← Overview</a><h1>Reading the trace</h1><p>Use Back to return to the selected observation.</p>",
        include_str!("recorder_header.html")
    )?;
    for (key, title, body) in TERMS {
        writeln!(
            out,
            "<article id='{key}'><h2>{title}</h2><p>{body}</p></article>"
        )?;
    }
    let mut objects = std::collections::BTreeMap::new();
    for f in rows {
        f.audit.describe(f.id, &mut objects);
    }
    for ((kind, id), uses) in objects {
        writeln!(
            out,
            "<article id='{kind}-{id}'><h2>{kind} {id}</h2><p>{}</p>",
            term(kind)
        )?;
        for (frame, detail) in uses {
            writeln!(
                out,
                "<div><a href='index.html#wake-{frame}'>Frame {frame}</a> · {detail}</div>"
            )?;
        }
        writeln!(out, "</article>")?;
    }
    writeln!(out, "</main></body></html>")?;
    out.flush()
}
pub(super) type Index = std::collections::BTreeMap<(&'static str, String), Vec<(u64, String)>>;
