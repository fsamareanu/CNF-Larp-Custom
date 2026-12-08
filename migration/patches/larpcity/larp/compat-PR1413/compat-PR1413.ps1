function Merge-LarpManifestAndWriterBudget {
    param([string]$Source)
    $source = $Source.Replace("`r`n","`n")
    $blocks = @(Get-LarpConflictBlocks $source)
    if ($blocks.Count -ne 3) { return $null }
    $manifest, $recover, $tests = $blocks
    $kept = $manifest.Groups[1].Value
    $intent = $manifest.Groups[2].Value
    if ($kept -cnotmatch 'let warmed = warm_or_make\(' -or $kept -cnotmatch 'WORLD_LOAD|let world = !compute' -or
        $kept -cnotmatch 'let Some\(mut made\) = warmed else \{\n\z' -or
        $intent -cnotmatch 'self\.compile_or_skip_warmup\(\s*keep_resident,\s*super::blobs::budget_has_room,\s*host,' -or
        $recover.Groups[1].Value -cnotmatch 'if prefetch::release_failed\(self\)' -or
        $recover.Groups[2].Value.Trim().Length -ne 0) { return $null }
    if ($tests.Groups[1].Value -cnotmatch '^    fn boost_targets_only_a_worker' -or
        $tests.Groups[1].Value.TrimEnd() -cnotmatch 'assert_eq!\(parse_leave_out\(Some\(" , "\)\), \(Vec::new\(\), Vec::new\(\)\)\);\z' -or
        $tests.Groups[2].Value -cnotmatch '^    fn saturated_blob_budget_skips_blob_only_warmup_without_blocking_draw_requests\(') {
        return $null
    }

    $budgetPolicy = @'
        let mut warming = self.needs_blob_only(keep_resident);
        if warming && !budget_has_room() {
            if self.release_if_unasked(keep_resident) {
                return None;
            }
            warming = false;
        }
'@
    $budgetPolicy = $budgetPolicy.Replace("`r`n","`n")
    if ([regex]::Matches($source, [regex]::Escape($budgetPolicy)).Count -ne 1) { return $null }
    $warming = '        let warming = self.needs_blob_only(keep_resident);'
    if ([regex]::Matches($kept,[regex]::Escape($warming)).Count -ne 1 ) { return $null }
    $gate = @'
        let Some(warming) = self.warming_with_budget(keep_resident, super::blobs::budget_has_room) else {
            let (lock, done) = &DONE;
            let _held = lock.lock().unwrap_or_else(|e| e.into_inner());
            done.notify_all();
            return;
        };
'@
    $retainedTests = $tests.Groups[1].Value + "    }`n`n    #[test]`n" + $tests.Groups[2].Value
    $fixed = $source.Remove($tests.Index,$tests.Length).Insert($tests.Index,$retainedTests)
    $fixed = $fixed.Remove($recover.Index,$recover.Length).Insert($recover.Index,$recover.Groups[1].Value)
    $fixed = $fixed.Remove($manifest.Index,$manifest.Length).Insert($manifest.Index,$kept.Replace($warming,$gate.Replace("`r`n","`n")))

    $fixed = $fixed.Replace($budgetPolicy,'        let warming = self.warming_with_budget(keep_resident, budget_has_room)?;')
    $helper = @'
    fn warming_with_budget(
        &self,
        keep_resident: bool,
        budget_has_room: impl FnOnce() -> bool,
    ) -> Option<bool> {
PLACEHOLDER
        Some(warming)
    }

    #[cfg(test)]
    fn compile_or_skip_warmup<T>(
'@
    $helper = $helper.Replace("`r`n","`n").Replace('PLACEHOLDER',$budgetPolicy)
    $declaration = '    fn compile_or_skip_warmup<T>('
    if ([regex]::Matches($fixed,[regex]::Escape($declaration)).Count -ne 1) { return $null }
    $fixed.Replace($declaration,$helper)
}
