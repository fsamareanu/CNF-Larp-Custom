function Merge-LarpPlacedHeapSizing {
    param([string]$Source)
    $text = $Source -replace '\r\n', "`n"
    $blocks = @(Get-LarpConflictBlocks $text)
    if ($blocks.Count -ne 3) { return $null }
    $start,$making,$tests = $blocks
    if ($start.Groups[1].Value -cnotmatch '^\s*if ahead_mode\(\) == 2 \{\n\s*ahead_start\(\);\s*\z' -or
        $start.Groups[2].Value -cnotmatch '^\s*if !kind\.holds\(len\) \{\n\s*return None;\s*\z' -or
        $making.Groups[1].Value -cnotmatch 'let _making = if ahead_mode\(\) == 2' -or
        $making.Groups[2].Value -cnotmatch 'let capacity = kind\.heap_size\(\);' -or
        $tests.Groups[1].Value -cnotmatch 'fn ahead_make\(kind: Kind\)' -or
        $tests.Groups[2].Value -cnotmatch 'fn occupancy_counts_present_heaps_only\(') { return $null }

    $text = $text.Replace($start.Value,($start.Groups[2].Value + '    }' + "`n" + $start.Groups[1].Value))
    $text = $text.Replace($making.Value,$making.Groups[1].Value)
    $text = $text.Replace($tests.Value,($tests.Groups[1].Value + "`n" + $tests.Groups[2].Value))

    $edits = [ordered]@{
        '    if ahead_mode() == 2 {#LF#        CUT[kind as usize].fetch_add(len, Ordering::Relaxed);' = '    let capacity = kind.heap_size();#LF#    if ahead_mode() == 2 {#LF#        CUT[kind as usize].fetch_add(len, Ordering::Relaxed);'
        '/// The description of a heap of #T#kind#T# (all [#T#HEAP#T#] long).' = '/// The description of a heap of #T#kind#T#, sized for its backing pool.'
        '        SizeInBytes: HEAP,' = '        SizeInBytes: kind.heap_size(),'
        '    pool.heaps.iter().flatten().count() as u64 * HEAP' = '    pool.heaps.iter().flatten().map(|heap| heap.capacity).sum()'
        '    (rate * LEAD_MS / 1000).clamp(AHEAD_LOW, 2 * HEAP)' = '    let capacity = kind.heap_size();#LF#    (rate * LEAD_MS / 1000).clamp(AHEAD_LOW.min(capacity), 2 * capacity)'
        '    if twice || RATE[kind].load(Ordering::Relaxed) * LEAD_MS / 1000 > HEAP { 2 } else { 1 }' = '    let capacity = [Kind::Card, Kind::Upload, Kind::ReadBack, Kind::Shared][kind].heap_size();#LF#    if twice || RATE[kind].load(Ordering::Relaxed) * LEAD_MS / 1000 > capacity { 2 } else { 1 }'
        '    crate::made::at("heap of placed buffers", HEAP);#LF#    crate::hostmem::heap_of_pieces(kind.place(), HEAP);' = '    let capacity = kind.heap_size();#LF#    crate::made::at("heap of placed buffers", capacity);#LF#    crate::hostmem::heap_of_pieces(kind.place(), capacity);'
        '    free.insert(0, HEAP);#LF#    LAST_AHEAD.lock().unwrap_or_else(|e| e.into_inner())[kind as usize]' = '    free.insert(0, capacity);#LF#    LAST_AHEAD.lock().unwrap_or_else(|e| e.into_inner())[kind as usize]'
        '    let made = Heap { heap, free, free_bytes: HEAP };#LF#    let mut pools = pools();' = '    let made = Heap { heap, capacity, free, free_bytes: capacity };#LF#    let mut pools = pools();'
        '        let made = Heap { heap, free, free_bytes: HEAP };' = '        let made = Heap { heap, capacity: HEAP, free, free_bytes: HEAP };'
        '"LARP_HEAP_AHEAD={}: makes of {} MiB heaps of placed buffers counted by kind and thread{}",#LF#                if m == 1 { "report" } else { "1" },#LF#                HEAP >> 20,' = '"LARP_HEAP_AHEAD={}: placed buffer heap creation counted by kind and thread{}",#LF#                if m == 1 { "report" } else { "1" },'
        '"heap ahead (LARP_HEAP_AHEAD={}) {}: heaps of {} MiB {}; longest on demand {:.3} ms; upload heaps stocked at start {} ({:.1} ms), kept while held is at most {} MB",#LF#        if ahead_mode() == 2 { "1" } else { "report" },#LF#        if exit { "at exit, the whole run" } else { "the last 5 s" },#LF#        HEAP >> 20,' = '"heap ahead (LARP_HEAP_AHEAD={}) {}: {}; longest on demand {:.3} ms; upload heaps stocked at start {} ({:.1} ms), kept while held is at most {} MB",#LF#        if ahead_mode() == 2 { "1" } else { "report" },#LF#        if exit { "at exit, the whole run" } else { "the last 5 s" },'
    }
    foreach ($edit in $edits.GetEnumerator()) {
        $old = $edit.Key.Replace('#LF#',[string][char]10).Replace('#T#',[string][char]96)
        $new = $edit.Value.Replace('#LF#',[string][char]10).Replace('#T#',[string][char]96)
        if ([regex]::Matches($text,[regex]::Escape($old)).Count -ne 1) { return $null }
        $text = $text.Replace($old,$new)
    }
    $text
}
