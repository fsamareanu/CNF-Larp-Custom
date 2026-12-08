param([string]$Section,[string]$Path,[string]$Source,[switch]$MergeRefreshed)

if ($MergeRefreshed) {
    if ((Invoke-Checked git @('rev-parse','MERGE_HEAD')).Trim() -cne '12bc9969470925d27a7b8d5640846ef3697916f3') { return $false }
    $draw = 'crates/larp-gpu/src/draw.rs'
    $make = 'crates/larp-gpu/src/pipeline/make.rs'
    $paths = @(Invoke-Checked git @('diff','--name-only','--diff-filter=U'))
    if ($paths.Count -ne 2 -or $draw -cnotin $paths -or $make -cnotin $paths) { return $false }
    $resolved = @{}
    foreach ($file in $paths) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($file)
        $content = [IO.File]::ReadAllText($full).Replace("`r`n","`n")
        $blocks = @(Get-LarpConflictBlocks $content)
        if ($blocks.Count -ne 1) { return $false }
        $ours = $blocks[0].Groups[1].Value
        $incoming = $blocks[0].Groups[2].Value
        if ($file -ceq $draw) {
            if ($incoming.Trim() -cne 'return Prepare::Dropped;' -or $ours -cnotmatch '(?s)if kind == DISPATCH\s+&& let Some\(shaders\) = crate::pipeline::refused\(self.pipeline as This\)\s+\{\s+crate::indirect::guard\(&shaders\);\s+\}\s+return false;\s*\z') { return $false }
            $merged = $ours.Replace('return false;', 'return Prepare::Dropped;')
        } else {
            $legacy = '        match budgeted_wait('
            $position = $ours.IndexOf($legacy, [StringComparison]::Ordinal)
            if ($position -lt 0 -or $ours -cnotmatch 'crate::cullfirst::of_container' -or
                $ours -cnotmatch 'p\.dropped_once\.store\(true, Ordering::Relaxed\)' -or
                $incoming -cnotmatch '(?s)if p\.made\.get\(\)\.is_none\(\) \{\s+match run_budgeted_wait\(.*?&p\.dropped_frame,' -or
                $content -cnotmatch 'BudgetedWait::SkipInFlight') { return $false }
            $merged = $ours.Substring(0,$position) + $incoming
        }
        $resolved[$full] = $content.Replace($blocks[0].Value,$merged)
    }
    foreach ($full in $resolved.Keys) {
        [IO.File]::WriteAllText($full,$resolved[$full],[Text.UTF8Encoding]::new($false))
    }
    Invoke-Checked git (@('add','--') + $paths) | Out-Host
    Write-Host 'Resolved refreshed #1642 while preserving cull-first waits and indirect dispatch guards.'
    return $true
}

$Source = $Source.Replace("`r`n","`n")
if ($Path -ceq 'crates/larp-gpu/src/pipeline/make.rs') {
    $anchor = "        start(p, REQUESTED);`n"
    $cull = @'
        if crate::cullfirst::on() && p.shaders.iter().any(|s| crate::cullfirst::of_container(s.stage, &s.container)) {
            wait_for(p, frame);
            return p.made.get()?.as_ref();
        }
'@ -replace "`r`n","`n"
    if (-not $Source.Contains($anchor + $cull + "`n        match budgeted_wait(")) { return $Section }
    $Section = Set-LarpUniqueText $Section '@@ -505,35 +513,42 @@' '@@ -505,39 +513,46 @@'
    $context = ($cull -split "`n" | ForEach-Object { " $_`n" }) -join ''
    return (Set-LarpUniqueText $Section (" " + $anchor + '-        match budgeted_wait(') (" " + $anchor + $context + '-        match budgeted_wait('))
}
if ($Path -ceq 'crates/larp-gpu/src/draw.rs') {
    $anchor = "            crate::pipeline::note_drop(self.pipeline as This);`n"
    $guard = @'
            if kind == DISPATCH
                && let Some(shaders) = crate::pipeline::refused(self.pipeline as This)
            {
                crate::indirect::guard(&shaders);
            }
'@ -replace "`r`n","`n"
    if (-not $Source.Contains($anchor + $guard + "`n            return false;")) { return $Section }
    $hunk = [regex]::Match($Section,'(?ms)^@@ -6548,8 \+6591,13 @@.*?(?=^@@ |\z)')
    if (-not $hunk.Success) { throw 'Unexpected #1642 indirect draw hunk.' }
    $context = ($guard -split "`n" | ForEach-Object { " $_`n" }) -join ''
    $repair = Set-LarpUniqueText $hunk.Value '@@ -6548,8 +6591,13 @@' '@@ -6548,13 +6591,18 @@'
    $repair = Set-LarpUniqueText $repair (" " + $anchor + "-            return false;`n+            return Prepare::Dropped;") (" " + $anchor + $context + "-            return false;`n+            return Prepare::Dropped;")
    return (Set-LarpUniqueText $Section $hunk.Value $repair)
}
return $Section
