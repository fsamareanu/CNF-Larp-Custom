//! Output paths belong to the offline inspector. Never execute a launcher or expand variables.
use std::{
    fs, io,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

pub(super) const KEY: &str = "LARP_RECORDER_REPORT_DIR";

fn config(text: &str) -> Option<PathBuf> {
    text.trim_start_matches('\u{feff}')
        .lines()
        .filter_map(|line| {
            let (key, value) = line.split_once('=')?;
            key.trim()
                .eq_ignore_ascii_case(KEY)
                .then(|| PathBuf::from(value.trim()))
        })
        .last()
        .filter(|p| !p.as_os_str().is_empty())
}
fn root(exe: &Path, cli: Option<PathBuf>, env: Option<PathBuf>) -> io::Result<PathBuf> {
    if let Some(path) = cli {
        if path.as_os_str().is_empty() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "empty output directory",
            ));
        }
        return std::path::absolute(path);
    }
    let tools = exe.parent().ok_or(io::ErrorKind::InvalidInput)?;
    let package = if tools.ends_with("bin/recorder") {
        tools.parent().and_then(Path::parent).unwrap_or(tools)
    } else {
        tools
    };
    let mut selected = env.filter(|p| !p.as_os_str().is_empty());
    if selected.is_none() && tools.ends_with("bin/recorder") {
        match fs::read_to_string(package.join("user.env")) {
            Ok(s) => selected = config(&s),
            Err(e) if e.kind() == io::ErrorKind::NotFound => {}
            Err(e) => return Err(e),
        }
    }
    Ok(selected.map_or_else(
        || package.join("capture").join("reports"),
        |p| package.join(p),
    ))
}

fn raw_id(csv: &Path) -> Option<(u128, u32, u32)> {
    let name = csv.parent()?.file_name()?.to_str()?.strip_prefix("run-")?;
    let mut parts = name.split('-');
    let (stamp, pid, seq) = (parts.next()?, parts.next()?, parts.next()?);
    if parts.next().is_some()
        || !(3..=4).contains(&seq.len())
        || ![stamp, pid, seq]
            .iter()
            .all(|s| s.bytes().all(|b| b.is_ascii_digit()))
    {
        return None;
    }
    let id = (stamp.parse().ok()?, pid.parse().ok()?, seq.parse().ok()?);
    (id.2 < 1024).then_some(id)
}
pub(super) fn reserve(dir: &Path, csv: &Path) -> io::Result<PathBuf> {
    fs::create_dir_all(dir)?;
    let now = || {
        (
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_millis(),
            std::process::id(),
            0u32,
        )
    };
    let (stamp, pid, start) = raw_id(csv).unwrap_or_else(now);
    for seq in start..start + 1024 {
        let path = dir.join(format!("run-{stamp}-{pid}-{seq:03}"));
        match fs::create_dir(&path) {
            Ok(()) => return Ok(path),
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(e),
        }
    }
    Err(io::Error::new(
        io::ErrorKind::AlreadyExists,
        "report directory collision limit reached",
    ))
}
pub(super) fn create(csv: &Path, cli: Option<PathBuf>) -> io::Result<PathBuf> {
    let dir = root(
        &std::env::current_exe()?,
        cli,
        std::env::var_os(KEY).map(PathBuf::from),
    )?;
    reserve(&dir, csv)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn paths_follow_precedence_and_preserve_raw_id() {
        let base = reserve(&std::env::temp_dir(), Path::new("test.csv")).unwrap();
        let exe = base.join("bin/recorder/recorder-inspect.exe");
        assert_eq!(
            root(&exe, None, None).unwrap(),
            base.join("capture/reports")
        );
        fs::write(
            base.join("user.env"),
            format!("\u{feff}# {KEY}=no\n{KEY}=first\n{KEY}=local reports\n"),
        )
        .unwrap();
        assert_eq!(root(&exe, None, None).unwrap(), base.join("local reports"));
        let env = Some(PathBuf::from("from-env"));
        assert_eq!(
            root(&exe, None, env.clone()).unwrap(),
            base.join("from-env")
        );
        assert_eq!(root(&exe, Some(base.clone()), env).unwrap(), base);
        let csv = Path::new("run-123-456-007/handoff.csv");
        let first = reserve(&base, csv).unwrap();
        let second = reserve(&base, csv).unwrap();
        assert!(first.ends_with("run-123-456-007"));
        assert!(second.ends_with("run-123-456-008"));
        assert!(raw_id(Path::new("run-1-2-003-extra/handoff.csv")).is_none());
        fs::remove_dir(first).unwrap();
        fs::remove_dir(second).unwrap();
        fs::remove_file(base.join("user.env")).unwrap();
        fs::remove_dir(base).unwrap();
    }
}
