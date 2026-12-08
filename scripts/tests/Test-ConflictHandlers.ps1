#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../resolver/ConflictHandlers.ps1')
. (Join-Path $PSScriptRoot '../resolver/FrozenPatchRepairs.ps1')
. (Join-Path $PSScriptRoot '../compatibility/larpcity/larp/compat-PR2016/compat-PR2016.ps1')

function Assert-ResolverFixture {
    param([bool]$Passed, [string]$Case)
    if (-not $Passed) { throw "Resolver fixture failed: $Case" }
    Write-Host "PASS $Case"
}

$translationStage = @(
    '    // Earlier source additions stay in the merge.'
    '    let mut stage = Stage {'
    '        translation: translated.clone(),'
    '<<<<<<< HEAD'
    '                quad,'
    '                plan: translated.plan(),'
    '======='
    '                plan: Plan::of(&*translated),'
    '>>>>>>> incoming'
    '    };'
    ''
) -join "`n"
$resolvedStage = Merge-LarpTranslationCacheConflict 'crates/larp-gpu/src/pipeline/host.rs' $translationStage
Assert-ResolverFixture ($resolvedStage.Contains('translation: translated.clone(),') -and
    $resolvedStage.Contains('plan: translated.plan(),') -and -not $resolvedStage.Contains('<<<<<<<') -and
    $resolvedStage.Contains('Earlier source additions')) '#2016 retains the translation lease and shared plan'
Assert-ResolverFixture ($null -eq (Merge-LarpTranslationCacheConflict 'crates/larp-gpu/src/pipeline/host.rs' (
    $translationStage.Replace('Plan::of(&*translated)', 'Plan::changed(&*translated)')))) '#2016 rejects a different binding plan API'

$modules = @(
    'mod make;'
    '<<<<<<< HEAD'
    'pub(crate) mod samplers;'
    '======='
    'pub(crate) mod pack;'
    '>>>>>>> incoming'
    ''
    '#[cfg(test)]'
    'mod extra_tests;'
) -join "`n"
$base = "mod make;`n"
$expected = $modules.Replace("<<<<<<< HEAD`npub(crate) mod samplers;`n=======`npub(crate) mod pack;`n>>>>>>> incoming`n",
    "pub(crate) mod pack;`npub(crate) mod samplers;`n")
Assert-ResolverFixture ((Merge-LarpRustModuleAdditions $modules $base samplers pack make) -ceq $expected) 'reviewed module order'

$shifted = ("// independent upstream change`n`n" + $modules).Replace('pub(crate) mod samplers;', "    // upstream explanation`n    pub ( crate ) mod  samplers ;").Replace("`n","`r`n")
$expectedShifted = ("// independent upstream change`n`n" + $expected).Replace('pub(crate) mod samplers;', "    // upstream explanation`n    pub ( crate ) mod  samplers ;").Replace("`n","`r`n")
Assert-ResolverFixture ((Merge-LarpRustModuleAdditions $shifted $base samplers pack make) -ceq $expectedShifted) 'CRLF, shifted location, comments and whitespace'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions $modules "mod make;`nmod pack;" samplers pack make)) 'base declaration was not an addition'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions ($modules + "`nmod pack;") $base samplers pack make)) 'duplicate module outside conflict'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions ($modules.Replace('pub(crate) mod pack;', 'pub(super) mod pack;')) $base samplers pack make)) 'incompatible visibility'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions ($modules.Replace('<<<<<<< HEAD', "#[cfg(unix)]`n<<<<<<< HEAD")) $base samplers pack make)) 'shared conditional attribute'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions ($modules.Replace('=======', "||||||| base`nmod other;`n=======")) $base samplers pack make)) 'diff3 requires its own review'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions ($modules.Replace('pub(crate) mod pack;', "pub(crate) mod pack;`nfn changes_behavior() {}")) $base samplers pack make)) 'unreviewed sibling code'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions ($modules + "`n<<<<<<< dangling") $base samplers pack make)) 'unbalanced conflict markers'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions ($modules + "`n" + $modules) $base samplers pack make)) 'ambiguous conflict location'
$reference = $modules.Replace('=======', "||||||| base`n=======")
Assert-ResolverFixture (Test-LarpAdditiveConflictPreimage $modules $reference) 'empty common ancestor and matching additions'
Assert-ResolverFixture (-not (Test-LarpAdditiveConflictPreimage $modules ($reference.Replace('||||||| base', "||||||| base`nmod removed_api;")))) 'shared deletion is incompatible with additive merge'
Assert-ResolverFixture (-not (Test-LarpAdditiveConflictPreimage $modules ($reference.Replace('mod pack;', 'mod other;')))) 'worktree conflict differs from replayed index'

$tests = @(
    '#[cfg(test)]'
    'mod tests {'
    '    #[test]'
    '<<<<<<< HEAD'
    '    fn existing() {'
    '        assert!(true);'
    '======='
    '    fn new_test() {'
    '        assert_eq!(1, 1);'
    '>>>>>>> incoming'
    '    }'
    '}'
    ''
    '#[cfg(test)]'
    'mod independently_merged;'
) -join "`n"
$prefix = '#\[test\]\s*\z'
$suffix = '^    }\n}(?:\n|\z)'
$separator = "    }`n`n    #[test]`n"
$fixed = Join-LarpReviewedRustTests $tests $prefix $suffix $separator
$expectedTests = $tests.Replace("<<<<<<< HEAD`n",'').Replace("=======`n",$separator).Replace(">>>>>>> incoming`n",'')
Assert-ResolverFixture ($fixed -ceq $expectedTests) 'test bodies, shared close, and independent tests preserved'
Assert-ResolverFixture ($null -eq (Join-LarpReviewedRustTests ($tests.Replace('#[test]', '#[ignore]')) $prefix $suffix $separator)) 'changed test attribute'
Assert-ResolverFixture ($null -eq (Join-LarpReviewedRustTests ($tests.Replace("    }`n}", "    }`n    impl Other {}")) $prefix $suffix $separator)) 'unexpected shared suffix'

$index = @(1..3 | ForEach-Object { "100644 $('a' * 40) $_`tsrc/file.rs" })
$changed = @($index[0], "100644 $('b' * 40) 2`tsrc/file.rs", $index[2])
Assert-ResolverFixture (Test-LarpReviewedStage2Evolution -Expected $index -Actual $changed) 'stage-2-only evolution'
Assert-ResolverFixture (-not (Test-LarpReviewedStage2Evolution -Expected $index -Actual @($changed[0],$changed[1],$changed[2].Replace('a','b')))) 'incoming change requires review'
Assert-ResolverFixture (-not (Test-LarpReviewedStage2Evolution -Expected $index -Actual @($changed[0],$changed[1].Replace('file.rs','renamed.rs'),$changed[2]))) 'changed index path requires review'
Assert-ResolverFixture (-not (Test-LarpReviewedStage2Evolution -Expected @('malformed') -Actual @('malformed'))) 'identical malformed index rows'

$worker = @(
    '// independently merged worker setup'
    '<<<<<<< HEAD'
    'raised = set_own_priority(lock, mark, raised, want, |normal| { set_own_thread_priority(normal); });'
    '======='
    '    } else if pipelines_lowest() {'
    '        THREAD_PRIORITY_LOWEST'
    '>>>>>>> incoming'
    'raised = after_made(lock, mark, raised);'
    'fn pipelines_lowest() -> bool { false }'
    'fn set_own_thread_priority(normal: bool) -> bool {'
    '    let priority = if normal { THREAD_PRIORITY_NORMAL } else { THREAD_PRIORITY_BELOW_NORMAL };'
    '    false'
    '}'
) -join "`n"
$workerMerged = Merge-LarpWorkerPriorityConflict ($worker.Replace("`n", "`r`n"))
Assert-ResolverFixture ($workerMerged -match 'set_own_priority' -and $workerMerged -match 'after_made' -and
    $workerMerged -match 'else if pipelines_lowest\(\)' -and $workerMerged -notmatch '<<<<<<<') 'worker boost lifecycle and opt-in idle priority'
Assert-ResolverFixture ($null -eq (Merge-LarpWorkerPriorityConflict ($worker.Replace('raised = after_made', 'removed = after_unrelated')))) 'reject unknown worker boost completion'
Assert-ResolverFixture ($null -eq (Merge-LarpWorkerPriorityConflict ($worker.Replace('THREAD_PRIORITY_LOWEST', 'THREAD_PRIORITY_HIGHEST')))) 'reject unexpected worker priority'

$manifestModules = $modules.Replace('pub(crate) mod samplers;', "mod manifest;`npub(crate) mod samplers;")
$manifestExpected = $expected.Replace('pub(crate) mod samplers;', "mod manifest;`npub(crate) mod samplers;")
Assert-ResolverFixture ((Merge-LarpRustModuleAdditions $manifestModules $base samplers pack make manifest) -ceq $manifestExpected) 'preserve independent private manifest'
Assert-ResolverFixture ($null -eq (Merge-LarpRustModuleAdditions $manifestModules "mod make;`nmod manifest;" samplers pack make manifest)) 'reject existing private manifest'

$runtimeStringArray = @'
/// Instrumentation is not part of the identity.
@OURS@ upstream
const RUNTIME_ONLY: [&str; 2] = [
@SPLIT@
/// Include display settings.
const RUNTIME_ONLY: [&str; 2] = [
@THEIRS@ incoming
    "LARP_LOG",
    "LARP_TRACY_FINE",
    "LARP_DISPLAY_MODE",
];
'@
$runtimeStringArray = $runtimeStringArray.Replace('@OURS@',('<' * 7)).Replace('@SPLIT@',('=' * 7)).Replace('@THEIRS@',('>' * 7))
$runtimeResolved = Merge-LarpRustStringArrayHeader $runtimeStringArray 'RUNTIME_ONLY'
if ($runtimeResolved -cnotmatch 'const RUNTIME_ONLY: \[&str; 3\]' -or
    $runtimeResolved -cnotmatch 'LARP_TRACY_FINE' -or $runtimeResolved -cnotmatch 'LARP_DISPLAY_MODE') {
    throw 'Runtime-only manifest resolver failed to preserve both additions.'
}
if ((Merge-LarpRustStringArrayHeader ($runtimeStringArray.Replace('LARP_DISPLAY_MODE','LARP_LOG')) 'RUNTIME_ONLY') -or
    (Merge-LarpRustStringArrayHeader $runtimeStringArray 'RUNTIME_ONLY_PREFIXES')) {
    throw 'Runtime-only manifest resolver accepted an invalid array.'
}
Write-Host 'PASS runtime-only manifest array length, retained entries and rejection cases'

$identityFixture = @'
fn translation_settings() -> [u8; 32] {
    hash.update(&[u8::from(larp_shader::emit::host_nvidia())]);
}
'@
Assert-LarpNvidiaManifestIdentity $identityFixture
foreach ($bad in @($identityFixture.Replace('host_nvidia()', 'host_uses_wave32()'), $identityFixture.Replace('    hash.update', "    hash.update(&[u8::from(larp_shader::emit::host_nvidia())]);`n    hash.update"))) {
    $rejected = $false
    try { Assert-LarpNvidiaManifestIdentity $bad } catch { $rejected = $true }
    if (-not $rejected) { throw 'NVIDIA manifest identity guard accepted a missing or duplicate key.' }
}
Write-Host 'PASS NVIDIA manifest identity guard'

$stageFixture = @{ 1 = ('a' * 40); 2 = ('b' * 40); 3 = ('c' * 40) }
$patchFixture = "diff --git a/crates/example.rs b/crates/example.rs`nindex aaaaaaa..ccccccc 100644`n--- a/crates/example.rs`n+++ b/crates/example.rs`n@@ -1,1 +1,1 @@`n-old`n+new`n"
$sectionFixture = Get-LarpFrozenPatchSection $patchFixture 'crates/example.rs'
Assert-ResolverFixture (Test-LarpFrozenPortStages $sectionFixture $stageFixture) 'frozen port verifies both incoming Git blob identities'
$stageFixture[3] = ('d' * 40)
Assert-ResolverFixture (-not (Test-LarpFrozenPortStages $sectionFixture $stageFixture)) 'frozen port rejects a changed incoming blob'
Assert-ResolverFixture ($null -eq (Get-LarpFrozenPatchSection $patchFixture 'crates/other.rs')) 'frozen port rejects an absent file section'
