#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ConflictHandlers.ps1')

function Assert-ResolverFixture {
    param([bool]$Passed, [string]$Case)
    if (-not $Passed) { throw "Resolver fixture failed: $Case" }
    Write-Host "PASS $Case"
}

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
