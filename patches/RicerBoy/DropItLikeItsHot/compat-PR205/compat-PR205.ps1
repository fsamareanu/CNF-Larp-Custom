function Invoke-LarpFork205Port {
    param([string]$RepoRoot)
        Enter-LarpBuildStage 'Apply fork PR #205'
        $reviewed205 = '36a3a3d6cdbd75a8f420b7a9dd77eba830eba32a'
        if ($fork205Head -ne $reviewed205) {
            throw "DropItLikeItsHot PR #205 has changed to $fork205Head; refresh its targeted port before building."
        }
        $patch205 = Join-Path $RepoRoot 'patches/RicerBoy/DropItLikeItsHot/PR205.patch'
        $tmp205 = [IO.Path]::GetTempFileName()
        try {
            # Apply the three functional hunks; append the regression test at
            # file scope because upstream has additional overlay tests.
            $text205 = [IO.File]::ReadAllText($patch205).Replace("`r`n", "`n")
            $testPattern205 = '(?ms)^@@ [^\n]*\n(?:(?!^@@ |^diff --git )[^\n]*\n)*'
            $tests205 = @([regex]::Matches($text205, $testPattern205) | Where-Object { $_.Value.Contains('+mod hdr_encode_tests {') })
            if ($tests205.Count -ne 1) { throw 'Unexpected PR 205 test hunk' }
            $test205 = (($tests205[0].Value -split "`n") | Where-Object { $_.StartsWith('+') } | ForEach-Object { $_.Substring(1) }) -join "`n"
            $test205 = $test205.Replace('Picture { width, height, pixels }', 'Picture { width, height, pixels, rgba: None }')
            $code205 = $text205.Remove($tests205[0].Index, $tests205[0].Length)
            [IO.File]::WriteAllText($tmp205, $code205, [Text.UTF8Encoding]::new($false))
            # The frozen HUD/HDR predecessor accepts full context. Keep the
            # previously reviewed reduced-context fallback for older attempts.
            $frozen205 = $FrozenInputs -and $mainCommit.Trim() -ceq '7e484178ec24da37b356003503a1a73b6405e6aa'
            if ($frozen205) {
                Invoke-Checked git @('apply','--cached','--check',$tmp205) | Out-Host
                Invoke-Checked git @('apply','--cached',$tmp205) | Out-Host
            } else {
                Invoke-Checked git @('apply', '--cached', '--check', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
                Invoke-Checked git @('apply', '--cached', '-C1', '--whitespace=nowarn', $tmp205) | Out-Host
            }
            Invoke-Checked git @('restore', '--worktree', '--', 'crates/larp-gpu/src/overlay.rs') | Out-Host
            Add-LarpSource 'crates/larp-gpu/src/overlay.rs' $test205
            if ($frozen205 -or $mainCommit.Trim() -ceq '4cca837568d80d2fc18f9d56168821ad0c1f9eed') {
                $extra205 = [IO.File]::ReadAllText((Join-Path $RepoRoot 'patches/RicerBoy/DropItLikeItsHot/compat-PR205/compat-PR205-tests.rs'))
                Add-LarpSource 'crates/larp-gpu/src/overlay.rs' $extra205
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
            Invoke-Checked git ($gitIdentity + @('commit', '-m', 'Port DropItLikeItsHot PR #205 HDR overlay encoding cache', '-m', "Source: RicerBoy/DropItLikeItsHot@$fork205Head")) | Out-Host
        } catch {
            $error205 = $_
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "Could not port DropItLikeItsHot PR #205. No build or install attempted. $error205"
        } finally {
            Remove-Item -LiteralPath $tmp205 -Force -ErrorAction SilentlyContinue
        }

        }
