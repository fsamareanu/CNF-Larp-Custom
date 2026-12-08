param([string]$Section,[string]$Path,[string]$Source)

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
