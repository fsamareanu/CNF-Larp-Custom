function Merge-LarpRetirementBuckets {
    param([string]$Text, [string]$Current)
    $Text = $Text.Replace("`r`n", "`n")
    $Current = $Current.Replace("`r`n", "`n")
    $blocks = @(Get-LarpConflictBlocks $Text)
    if ($blocks.Count -ne 6 -or $Text -cnotmatch 'retired_contiguous' -or
        $blocks[0].Groups[2].Value -cnotmatch 'BTreeMap<u64, Vec<Retired>>' -or
        $blocks[1].Groups[2].Value -cnotmatch '\.entry\(started\)' -or
        $blocks[2].Groups[2].Value -cnotmatch '\.entry\(started\)' -or
        $blocks[3].Groups[2].Value -cnotmatch 'split_off\(&\(finished \+ 1\)\)' -or
        $blocks[4].Groups[2].Value -cnotmatch 'split_off\(&\(finished \+ 1\)\)' -or
        $blocks[5].Groups[2].Value -cnotmatch 'RETIRED_WAITING\.load') { return $null }
    for ($i = $blocks.Count - 1; $i -ge 0; --$i) {
        $block = $blocks[$i]
        $Text = $Text.Remove($block.Index,$block.Length).Insert($block.Index,$block.Groups[1].Value)
    }
    $original = [regex]::Match($Current,'(?ms)^fn bury\(finished: u64\) \{.*?(?=^/// Immediately offloads)')
    $bury = [regex]::Match($Text,'(?ms)^fn bury\(finished: u64\) \{.*?(?=^/// Immediately offloads)')
    $reap = [regex]::Match($Current,'(?ms)^pub\(crate\) fn reap_now<.*?(?=^/// Objects )')
    $seenReap = [regex]::Match($Text,'(?ms)^pub\(crate\) fn reap_now<.*?(?=^/// Objects )')
    if (!$original.Success -or !$bury.Success -or !$reap.Success -or !$seenReap.Success) { return $null }
    $tail = $original.Value.IndexOf('    if release_done.is_empty()')
    if ($tail -lt 0) { return $null }
    $newBury = @'
fn take_retirement_buckets<T>(
    retired: &mut std::collections::BTreeMap<u64, Vec<T>>,
    finished: u64,
) -> std::collections::BTreeMap<u64, Vec<T>> {
    let kept = finished.checked_add(1).map_or_else(std::collections::BTreeMap::new, |next| retired.split_off(&next));
    let done = std::mem::replace(retired, kept);
    RETIRED_QUEUED.fetch_sub(done.values().map(Vec::len).sum(), Ordering::SeqCst);
    done
}

fn bury(finished: u64) {
    let done = {
        let mut retired = RETIRED.lock().unwrap_or_else(|e| e.into_inner());
        take_retirement_buckets(&mut retired, finished)
    };
    drop(done);
    let release_done: Vec<ReleaseEntry> = {
        let mut retired = RETIRED_RELEASE.lock().unwrap_or_else(|e| e.into_inner());
        take_retirement_buckets(&mut retired, finished).into_values().flatten().collect()
    };
'@
    $Text = $Text.Replace($bury.Value,$newBury.Replace("`r`n","`n") + "`n" + $original.Value.Substring($tail)).Replace($seenReap.Value,$reap.Value)
    $pairs = [ordered]@{
        'static RETIRED: Mutex<Vec<(u64, Retired)>> = Mutex::new(Vec::new());' = 'static RETIRED: Mutex<std::collections::BTreeMap<u64, Vec<Retired>>> = Mutex::new(std::collections::BTreeMap::new());'
        'retired.extend(ready_retired.into_iter().map(|obj| (stamp, obj)));' = 'retired.entry(stamp).or_default().extend(ready_retired);'
        'retired.extend(ready_release.into_iter().map(|(_, bytes, obj)| (stamp, bytes, obj)));' = 'retired.entry(stamp).or_default().extend(ready_release.into_iter().map(|(_, bytes, obj)| (stamp, bytes, obj)));'
        'retired.push((started, Retired(Box::new(object))));' = 'retired.entry(started).or_default().push(Retired(Box::new(object)));'
        'retired.push((started, bytes, Box::new(object)));' = 'retired.entry(started).or_default().push((started, bytes, Box::new(object)));'
        'RETIRED.lock().unwrap_or_else(|e| e.into_inner()).len();' = 'RETIRED.lock().unwrap_or_else(|e| e.into_inner()).values().map(Vec::len).sum::<usize>();'
        'RETIRED_RELEASE.lock().unwrap_or_else(|e| e.into_inner()).len();' = 'RETIRED_RELEASE.lock().unwrap_or_else(|e| e.into_inner()).values().map(Vec::len).sum::<usize>();'
    }
    foreach ($key in $pairs.Keys) {
        if ([regex]::Matches($Text,[regex]::Escape($key)).Count -ne 1) { return $null }
        $Text = $Text.Replace($key,$pairs[$key])
    }
    $type = [regex]::Matches($Text,'(?ms)^type ReleaseEntry = [^\n]+\n(?:(?://[^\n]*|\n)\n)*static RETIRED_RELEASE: Mutex<[^\n]+\n(?:[ \t]+Mutex::new[^\n]+\n)?')
    if ($type.Count -ne 1) { return $null }
    $decl = @'
type ReleaseEntry = (u64, usize, Box<dyn std::any::Any + Send>);
static RETIRED_RELEASE: Mutex<std::collections::BTreeMap<u64, Vec<ReleaseEntry>>> =
    Mutex::new(std::collections::BTreeMap::new());
'@
    $Text.Replace($type[0].Value,$decl.Replace("`r`n","`n")+"`n")
}
