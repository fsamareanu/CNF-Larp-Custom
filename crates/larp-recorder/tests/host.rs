//! Exercise the public boundary in fresh processes. Never change the caller's settings.
use std::{
    env, fs,
    process::Command,
    thread,
    time::{Duration, Instant},
};

#[test]
fn host_contract() {
    if let Some(mode) = env::var_os("RECORDER_CONTRACT_CHILD") {
        larp_recorder::prepare(|| 731, "contract");
        larp_recorder::prepare(|| 999, "ignored");
        larp_recorder::begin();
        if mode == "disabled" {
            assert!(!larp_recorder::active());
            assert!(larp_recorder::profile().is_none());
            return;
        }
        assert!(larp_recorder::active());
        larp_recorder::mark("present", 1, 2, 3);
        larp_recorder::mark("mip", 4, 5, 6);
        let csv = larp_recorder::profile()
            .unwrap()
            .with_file_name("handoff.csv");
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            if let Ok(data) = fs::read_to_string(&csv)
                && data
                    .lines()
                    .last()
                    .is_some_and(|s| s.starts_with("0,0,0,0,complete,1,0,"))
            {
                assert_eq!(data.lines().next(), Some("us,frame,tid,cycles,kind,a,b,c"));
                let row: Vec<_> = data.lines().nth(1).unwrap().split(',').collect();
                assert_eq!(row[1], "731");
                assert_eq!(&row[4..], &["present", "1", "2", "3"]);
                break;
            }
            assert!(
                Instant::now() < deadline,
                "missing complete capture at {csv:?}"
            );
            thread::sleep(Duration::from_millis(30));
        }
        return;
    }
    let exe = env::current_exe().unwrap();
    // Put temporary data beside this private test executable.
    let root = exe
        .parent()
        .unwrap()
        .join(format!("recorder-contract-{}", std::process::id()));
    fs::create_dir(&root).unwrap();
    for mode in ["disabled", "enabled", "enabled"] {
        let mut child = Command::new(&exe);
        child
            .args(["--exact", "host_contract"])
            .current_dir(&root)
            .env("RECORDER_CONTRACT_CHILD", mode);
        for (key, _) in env::vars_os() {
            if key
                .to_string_lossy()
                .to_ascii_uppercase()
                .starts_with("LARP_")
            {
                child.env_remove(key);
            }
        }
        if mode == "enabled" {
            child
                .env("LARP_HANDOFF_CAPTURE", "./handoff.csv")
                .env("LARP_HANDOFF_SECONDS", "1")
                .env("LARP_RECORDER_FEATURES", "presentation");
        }
        assert!(child.status().unwrap().success());
        if mode == "disabled" {
            assert_eq!(fs::read_dir(&root).unwrap().count(), 0);
        }
    }
    assert_eq!(fs::read_dir(&root).unwrap().count(), 2);
    for run in fs::read_dir(&root).unwrap() {
        let path = run.unwrap().path();
        fs::remove_file(path.join("handoff.csv")).unwrap();
        fs::remove_dir(path).unwrap();
    }
    fs::remove_dir(root).unwrap();
}
