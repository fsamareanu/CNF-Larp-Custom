//! Resolve sampled function starts by exact PE export RVA. Never load a DLL,
//! execute a helper, search PATH, or open a path supplied by the capture.
use super::Frame;
use std::collections::{BTreeMap, BTreeSet};
use std::fs::File;
use std::io::Read;
use std::path::{Path, PathBuf};

#[cfg(windows)]
fn system_dir() -> Option<PathBuf> {
    use std::ffi::OsString;
    use std::os::windows::ffi::OsStringExt;
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetSystemDirectoryW(path: *mut u16, size: u32) -> u32;
    }
    let mut buf = [0u16; 32768];
    // SAFETY: Windows writes at most the supplied buffer length in UTF-16 units.
    let len = unsafe { GetSystemDirectoryW(buf.as_mut_ptr(), buf.len() as u32) } as usize;
    (len > 0 && len < buf.len()).then(|| OsString::from_wide(&buf[..len]).into())
}

#[cfg(not(windows))]
fn system_dir() -> Option<PathBuf> {
    None
}

fn read(path: &Path, limit: u64) -> Option<Vec<u8>> {
    let meta = path.symlink_metadata().ok()?;
    if !meta.is_file() || meta.len() > limit {
        return None;
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 {
            return None;
        }
    }
    let mut data = Vec::new();
    File::open(path)
        .ok()?
        .take(limit + 1)
        .read_to_end(&mut data)
        .ok()?;
    (data.len() as u64 <= limit).then_some(data)
}

fn dll_name(name: &str) -> bool {
    let Some(stem) = name.strip_suffix(".dll") else {
        return false;
    };
    !stem.is_empty()
        && stem.len() <= 128
        && stem
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'-'))
        && !matches!(stem, "con" | "prn" | "aux" | "nul" | "conin" | "conout")
        && !(stem.len() == 4 && (stem.starts_with("com") || stem.starts_with("lpt")))
}

// PE32+ offsets and RVAs are u32. The inspector targets 64-bit Windows.
// Map only bytes backed by a single section in the file.
fn exports(
    data: &[u8],
    module: &str,
    size: u32,
    stamp: u32,
    wanted: &BTreeSet<u32>,
) -> Option<BTreeMap<u32, String>> {
    let word = |i: usize| Some(u16::from_le_bytes(data.get(i..i + 2)?.try_into().ok()?) as usize);
    let dword = |i: usize| Some(u32::from_le_bytes(data.get(i..i + 4)?.try_into().ok()?));
    let pe = dword(0x3c)? as usize;
    let opt = pe + 24;
    if data.get(..2)? != b"MZ"
        || data.get(pe..pe + 4)? != b"PE\0\0"
        || word(pe + 4)? != 0x8664
        || word(opt)? != 0x20b
        || word(pe + 20)? < 120
        || stamp == 0
        || dword(pe + 8)? != stamp
        || dword(opt + 56)? != size
        || dword(opt + 108)? == 0
    {
        return None;
    }
    let section = opt + word(pe + 20)?;
    let count = word(pe + 6)?;
    if count > 96 {
        return None;
    }
    let offset = |rva: u32, len: usize| {
        for i in 0..count {
            let header = section + i * 40;
            let Some(delta) = rva.checked_sub(dword(header + 12)?) else {
                continue;
            };
            if delta as usize + len <= dword(header + 16)? as usize {
                let at = dword(header + 20)? as usize + delta as usize;
                data.get(at..at + len)?;
                return Some(at);
            }
        }
        None
    };
    let name = |rva| {
        let at = offset(rva, 1)?;
        let bytes = data.get(at..)?;
        let end = bytes.iter().take(256).position(|&b| b == 0)?;
        offset(rva, end + 1)?;
        std::str::from_utf8(&bytes[..end]).ok()
    };
    let start = dword(opt + 112)?;
    let stop = start.checked_add(dword(opt + 116)?)?;
    let dir = offset(start, 40)?;
    if stop - start < 40 || stop > size || !name(dword(dir + 12)?)?.eq_ignore_ascii_case(module) {
        return None;
    }
    let nf = dword(dir + 20)? as usize;
    let nn = dword(dir + 24)? as usize;
    if nf > 65536 || nn > 65536 {
        return None;
    }
    let functions = offset(dword(dir + 28)?, nf * 4)?;
    let names = offset(dword(dir + 32)?, nn * 4)?;
    let ordinals = offset(dword(dir + 36)?, nn * 2)?;
    let mut result = BTreeMap::<u32, String>::new();
    for i in 0..nn {
        let ordinal = word(ordinals + i * 2)?;
        if ordinal >= nf {
            return None;
        }
        let rva = dword(functions + ordinal * 4)?;
        if rva == 0 || rva >= size || (start..stop).contains(&rva) || !wanted.contains(&rva) {
            continue;
        }
        let symbol = name(dword(names + i * 4)?)?;
        if !symbol.is_empty()
            && symbol
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'_')
        {
            result
                .entry(rva)
                .and_modify(|s| {
                    if s.len() >= 256 {
                        return;
                    }
                    s.push_str(" / ");
                    s.push_str(symbol);
                })
                .or_insert_with(|| format!("{module}!{symbol}"));
        }
    }
    Some(result)
}

pub(super) fn resolve(csv: &Path, frames: &mut [Frame]) {
    let mut requested = BTreeMap::<u64, BTreeSet<u32>>::new();
    for e in frames.iter().flat_map(|f| &f.quiet) {
        requested.entry(e.b >> 32).or_default().insert(e.b as u32);
    }
    if requested.is_empty() {
        return;
    }
    let Some(dir) = system_dir() else { return };
    let Some(bytes) = read(&csv.with_file_name("cpu-clock.txt"), 32 << 20) else {
        return;
    };
    let Ok(text) = std::str::from_utf8(&bytes) else {
        return;
    };
    if text.lines().next() != Some("larp-cpu-sample 1") {
        return;
    }
    let mut used = BTreeSet::new();
    let mut resolved = BTreeMap::new();
    for row in text.lines().filter(|s| s.starts_with("module ")) {
        let mut fields = row.split_whitespace().skip(1);
        let Some(id) = fields.next().and_then(|s| s.parse::<u64>().ok()) else {
            return;
        };
        let Some(wanted) = requested.get(&id) else {
            continue;
        };
        if !used.insert(id) || used.len() > 64 {
            return;
        }
        if fields.next() != Some("n") {
            continue;
        }
        // Skip the recorded load address, which need not match this machine.
        fields.next();
        let mut hex = || u32::from_str_radix(fields.next()?, 16).ok();
        let (Some(size), Some(stamp)) = (hex(), hex()) else {
            continue;
        };
        let Some(module) = fields.next().map(str::to_ascii_lowercase) else {
            continue;
        };
        if !dll_name(&module) || fields.next().is_some() {
            continue;
        }
        let Some(data) = read(&dir.join(&module), 64 << 20) else {
            continue;
        };
        if let Some(names) = exports(&data, &module, size, stamp, wanted) {
            for (rva, symbol) in names {
                resolved.insert((id << 32) | u64::from(rva), symbol);
            }
        }
    }
    for f in frames {
        for e in &f.quiet {
            if let Some(symbol) = resolved.get(&e.b) {
                f.symbols.entry(e.b).or_insert_with(|| symbol.clone());
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn restrict_module_names_and_reject_invalid_pe() {
        for name in [
            "../ntdll.dll",
            "c:/x.dll",
            "nul.dll",
            "aux.dll",
            "a:b.dll",
            "x.dll.exe",
            "<b>.dll",
        ] {
            assert!(!dll_name(name));
        }
        assert!(dll_name("system_lib-1.dll"));
        for len in [0, 64, 1024] {
            assert!(exports(&vec![255; len], "example.dll", 1, 1, &BTreeSet::new()).is_none());
        }
    }

    #[test]
    fn require_exact_name_timestamp_image_size_and_export_rva() {
        // Minimal PE32+ image with one section and one named export.
        let mut data = vec![0u8; 1024];
        let name = "timing.dll";
        let stamp = 123;
        let size = 0x3000;
        let mut put = |offset: usize, value: u32| {
            data[offset..offset + 4].copy_from_slice(&value.to_le_bytes())
        };
        put(0, 0x5a4d);
        put(60, 64);
        put(64, 0x4550);
        put(68, 0x18664);
        put(72, stamp);
        put(84, 240);
        put(88, 0x20b);
        put(144, size);
        put(196, 1);
        put(200, 0x1000);
        put(204, 0x100);
        put(340, 0x1000);
        put(344, 512);
        put(348, 512);
        put(524, 0x1050);
        put(532, 1);
        put(536, 1);
        put(540, 0x1030);
        put(544, 0x1034);
        put(548, 0x1038);
        put(560, 0x1150);
        put(564, 0x1060);
        data[592..602].copy_from_slice(name.as_bytes());
        data[608..612].copy_from_slice(b"Wait");
        let requested = BTreeSet::from([0x1150, 0x1151]);
        let found = exports(&data, name, size, stamp, &requested).unwrap();
        assert_eq!(found.len(), 1);
        assert_eq!(found[&0x1150], "timing.dll!Wait");
        assert!(
            exports(&data, name, size, stamp, &BTreeSet::from([0x1151]))
                .unwrap()
                .is_empty()
        );
        assert!(exports(&data, "other.dll", size, stamp, &requested).is_none());
        assert!(exports(&data, name, size + 1, stamp, &requested).is_none());
        assert!(exports(&data, name, size, stamp ^ 1, &requested).is_none());
        // Forwarded export points into the export directory, never to executable code.
        data[560..564].copy_from_slice(&0x1080u32.to_le_bytes());
        assert!(
            exports(&data, name, size, stamp, &BTreeSet::from([0x1080]))
                .unwrap()
                .is_empty()
        );
    }
}
