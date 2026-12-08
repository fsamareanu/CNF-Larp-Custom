function Invoke-LarpRayReconstructionPort {
        Enter-LarpBuildStage 'Apply DLSS Ray Reconstruction port'
        Write-Host 'Checking the DropItLikeItsHot DLSS Ray Reconstruction patch.'
        $rrTempPatch = [IO.Path]::GetTempFileName()
        try {
            # Git for Windows may check out patch archives as CRLF. Git apply
            # expects LF patch records, irrespective of the checkout settings.
            $rrText = [IO.File]::ReadAllText($rrPatchPath).Replace("`r`n", "`n")
            $fgSource = Get-Content -LiteralPath 'crates/larp-gpu/src/dlssfg.rs' -Raw
            if ($fgSource -cmatch '(?s)fn seed_inputs_for_test\(\) -> TestInputsGuard \{(?:(?!\n\}).)*pending\.push\(\(0x1234, inputs\(&copies\)\)\);(?:(?!\n\}).)*\*held\(&SUBMITTED\) = Some\(inputs\(&copies\)\);\s*\*held\(&COPIES\) = Some\(copies\);') {
                # The refreshed #1558 test fixture finishes both borrows before moving copies.
                $oldSeedHunk = [regex]'(?m)^@@[^\n]* fn seed_inputs_for_test\(\) -> TestInputsGuard \{\n(?:[ +\-][^\n]*\n)*?-    \*held\(&COPIES\) = Some\(copies\);\n\+    \*held\(&COPIES\) = Some\(copies\.clone\(\)\);\n(?: [^\n]*\n)*'
                if ($oldSeedHunk.Matches($rrText).Count -ne 1) { throw 'Unexpected RR test fixture hunk.' }
                $rrText = $oldSeedHunk.Replace($rrText, '', 1)
                Write-Host 'DLSS RR: retain #1558 test fixture borrowing before ownership transfer.'
            }
            $dlssSource = Get-Content -LiteralPath 'crates/larp-gpu/src/dlss.rs' -Raw
            $presetContext = '         parse_negate_jitter, plan_reactive_transition, with_reactive_transition,'
            if ($dlssSource.Contains('parse_negate_jitter, parse_preset, plan_reactive_transition, with_reactive_transition,')) {
                if ([regex]::Matches($rrText,[regex]::Escape($presetContext)).Count -ne 1) { throw 'Unexpected RR preset test import context.' }
                $rrText = $rrText.Replace($presetContext,$presetContext.Replace('parse_negate_jitter,','parse_negate_jitter, parse_preset,'))
            }
            $newCameraCall = '    let view = inputs.camera.as_ref().and_then(|camera| View::of(camera, &inputs));'
            $clipCameraCall = '        let recorded = inputs.camera.as_ref().and_then(|camera| View::of(camera, &inputs));'
            $clipCameraContext = @(
                '    let clip_views = if use_clip_matrices() {'
                $clipCameraCall
                '        let mut earlier_slot = held(&SL_EARLIER);'
                '        if let Some(view) = recorded {'
            ) -join "`n"
            $fgSource = $fgSource.Replace("`r`n", "`n")
            $clipContextCount = [regex]::Matches($fgSource,[regex]::Escape($clipCameraContext)).Count
            if ($fgSource.Contains($newCameraCall) -or $clipContextCount -eq 1) {
                $cameraHunk = '(?m)^@@[^\n]* fn for_streamline\(\) -> Option<ForStreamline> \{\n(?:[ +\-][^\n]*\n)*?-    let recorded = inputs\.camera\.as_ref\(\)\.and_then\(\|camera\| View::of\(camera, &inputs\)\);\n\+    let recorded = inputs\.camera\.as_ref\(\)\.and_then\(\|camera\| View::of\(camera, inputs\.planes, inputs\.fov, inputs\.depth_inverted\)\);\n(?: [^\n]*\n)*'
                if ([regex]::Matches($rrText,$cameraHunk).Count -ne 1) { throw 'Unexpected RR camera signature hunk.' }
                if ($clipContextCount -eq 1) {
                    $newCameraCall = $clipCameraCall
                    $before = '     let clip_views = if use_clip_matrices() {'
                    $after = @('         let mut earlier_slot = held(&SL_EARLIER);', '         if let Some(view) = recorded {')
                } else {
                    $before = '     };'
                    $after = @('     let mut earlier = held(&SL_EARLIER);', '     let camera_changed = earlier.is_some() != view.is_some();')
                }
                $cameraReplacement = @(
                    '@@ -2687,4 +2698,4 @@'
                    $before
                    "-$newCameraCall"
                    ('+' + $newCameraCall.Replace('View::of(camera, &inputs)','View::of(camera, inputs.planes, inputs.fov, inputs.depth_inverted)'))
                    $after
                    ''
                ) -join [char]10
                $rrText = [regex]::Replace($rrText,$cameraHunk,$cameraReplacement)
                Write-Host 'DLSS RR: preserve upstream projection validation and adapt the title-camera call.'
            }
            [IO.File]::WriteAllText($rrTempPatch, $rrText, [Text.UTF8Encoding]::new($false))
            # The archived RR port includes full preimage blob IDs. Try an exact
            # application first, then a real three-way merge with the current PR stack.
            # Never accept a partial patch or overwrite a conflicting source file.
            $rrDocPaths = @([regex]::Matches($rrText, '(?m)^diff --git a/(.+?) b/(.+?)$') | ForEach-Object {
                $path = $_.Groups[2].Value
                if (Test-LarpDocumentationPath $path) { $path }
            } | Select-Object -Unique)
            $rrDocExcludes = @($rrDocPaths | ForEach-Object { "--exclude=$_" })
            # Source hunks are mandatory; documentation is applied independently.
            if (Test-LarpGitApply -Arguments (@('apply', '--check', '--index') + $rrDocExcludes + @('--', $rrTempPatch))) {
                Invoke-Checked git (@('apply', '--index') + $rrDocExcludes + @('--', $rrTempPatch))
            } else {
                Write-Host 'DLSS RR: exact source context changed; attempting a three-way application.'
                Invoke-Checked git (@('apply', '--3way', '--index') + $rrDocExcludes + @('--', $rrTempPatch))
            }
            foreach ($rrDocPath in $rrDocPaths) {
                if (Test-LarpGitApply -Arguments @('apply', '--check', '--index', "--include=$rrDocPath", '--', $rrTempPatch)) {
                    Invoke-Checked git @('apply', '--index', "--include=$rrDocPath", '--', $rrTempPatch)
                    Write-Host "DLSS RR: applied documentation $rrDocPath."
                } else {
                    Write-Warning "DLSS RR: retained current documentation $rrDocPath; archived hunks no longer match."
                }
            }
            if (@(Invoke-Checked git @('ls-files', '-u')).Count -ne 0) {
                throw 'Unresolved DLSS RR index entries remain.'
            }
            Invoke-Checked git @('diff', '--cached', '--check') | Out-Host
        } catch {
            $rrError = $_
            Write-Host 'Unresolved DLSS RR port; index stages and conflict diff follow:'
            Invoke-LarpLoggedCommand git @('ls-files', '-u')
            Invoke-LarpLoggedCommand git @('diff', '--cc', '--no-ext-diff')
            Invoke-Checked git @('reset', '--hard', 'HEAD') | Out-Host
            throw "The DLSS Ray Reconstruction patch did not apply to the merged PR stack. Build and install were skipped. $rrError"
        } finally {
            Remove-Item -LiteralPath $rrTempPatch -Force -ErrorAction SilentlyContinue
        }
        Invoke-Checked git ($gitIdentity + @(
            'commit', '-m', 'Port DropItLikeItsHot DLSS Ray Reconstruction',
            '-m', 'Source: RicerBoy/DropItLikeItsHot@5e7292bb73a159731933d811bf557787719bd534'
        ))
        }
