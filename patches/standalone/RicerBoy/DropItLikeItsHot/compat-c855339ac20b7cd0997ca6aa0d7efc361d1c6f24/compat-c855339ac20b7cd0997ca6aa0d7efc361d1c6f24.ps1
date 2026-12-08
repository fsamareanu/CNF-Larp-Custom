param([string]$Patch)

$Patch = Update-LarpDilihShutdownReportPatch $Patch 'crate::copyslab::report_at_exit();'
$hostPath = 'crates/larp-gpu/src/host.rs'
$source = (Get-Content -LiteralPath $hostPath -Raw).Replace("`r`n", "`n")
if ($source.Contains("            crate::shadow::memory_line();`n            crate::descriptor::fill_line();`n            if let Some(report) = ON_EVERY_REPORT.get() {")) {
    $section = Get-LarpFrozenPatchSection $Patch $hostPath
    $hunk = [regex]::Match($section, '(?m)^@@ -\d+,6 \+\d+,7 @@ impl Meter \{\n(?=(?:[^\n]*\n){3}\+            crate::copyslab::report\(\);)')
    if (-not $hunk.Success) { throw 'Unexpected copy-slab meter hunk.' }
    $adapted = Set-LarpUniqueText $section $hunk.Value ($hunk.Value.Replace(',6 ', ',7 ').Replace(',7 @@', ',8 @@'))
    $adapted = Set-LarpUniqueText $adapted "             crate::shadow::memory_line();`n" "             crate::shadow::memory_line();`n             crate::descriptor::fill_line();`n"
    $Patch = Set-LarpUniqueText $Patch $section $adapted
    Write-Host 'Preserved the upstream descriptor meter alongside the copy-slab report.'
}
$Patch
