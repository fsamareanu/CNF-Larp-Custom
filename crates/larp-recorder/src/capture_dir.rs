//! Reserve a private output directory before starting either producer.
//! Atomic creation also covers concurrent launches and a clock moving backwards.
use std::io::{self, ErrorKind};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

pub(crate) fn allocate(template: &Path) -> io::Result<PathBuf> {
    let millis = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    reserve(template, millis, std::process::id())
}

fn reserve(template: &Path, millis: u128, pid: u32) -> io::Result<PathBuf> {
    let name = template
        .file_name()
        .ok_or_else(|| io::Error::new(ErrorKind::InvalidInput, "expected a CSV filename"))?;
    if !template
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case(std::ffi::OsStr::new("csv")))
    {
        return Err(io::Error::new(
            ErrorKind::InvalidInput,
            "capture template must end in .csv",
        ));
    }
    let parent = std::path::absolute(template)?
        .parent()
        .ok_or_else(|| io::Error::new(ErrorKind::InvalidInput, "missing capture parent"))?
        .to_path_buf();
    std::fs::create_dir_all(&parent)?;
    for attempt in 0..1024 {
        let dir = parent.join(format!("run-{millis}-{pid}-{attempt:03}"));
        match std::fs::create_dir(&dir) {
            Ok(()) => return Ok(dir.join(name)),
            Err(e) if e.kind() == ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(e),
        }
    }
    Err(io::Error::new(
        ErrorKind::AlreadyExists,
        "capture directory collision limit reached",
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fresh_nested_paths_and_same_clock_collision() {
        let root = std::env::temp_dir().join(format!(
            "recorder-test-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let template = root.join("nested/handoff.csv");
        let first = reserve(&template, 123, 456).unwrap();
        std::fs::write(&first, b"original").unwrap();
        let second = reserve(&template, 123, 456).unwrap();
        assert_ne!(first.parent(), second.parent());
        assert!(second.parent().unwrap().is_dir());
        assert!(!second.exists());
        assert_eq!(std::fs::read(&first).unwrap(), b"original");
        assert!(reserve(&root.join("cpu-clock.txt"), 123, 456).is_err());
        std::fs::remove_file(&first).unwrap();
        for file in [first, second] {
            std::fs::remove_dir(file.parent().unwrap()).unwrap();
        }
        std::fs::remove_dir(root.join("nested")).unwrap();
        std::fs::remove_dir(root).unwrap();
    }
}
