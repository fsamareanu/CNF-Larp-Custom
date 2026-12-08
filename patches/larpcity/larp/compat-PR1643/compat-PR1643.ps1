param([string[]]$GitIdentity, [string]$MeshDeltaHead)

$path = 'crates/larp-gpu/src/pipeline/make.rs'
if ($MeshDeltaHead) {
    $oldParent = '59ea0b7e8a818677722ac75212c5406039ebd8bf'
    $docs = 'docs/environment-variables.md'
    $paths = @(Invoke-LarpLoggedCommand git @('diff','--name-only',$oldParent,$MeshDeltaHead) -CaptureOutput)
    if ($LASTEXITCODE -ne 0 -or $MeshDeltaHead -cne 'ddcb415d4188de5e058fc9a6463dbe7db2b687ad' -or
        (Invoke-Checked git @('rev-parse',"$MeshDeltaHead^")).Trim() -cne $oldParent -or
        $paths.Count -ne 2 -or $path -cnotin $paths -or $docs -cnotin $paths) {
        throw 'Review the current #1643 single-commit delta before replaying it on the new #1642.'
    }
    try {
        Invoke-Checked git ($GitIdentity + @('cherry-pick','--no-commit',$MeshDeltaHead)) | Out-Host
        $meshSource = [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path))
        if (-not $meshSource.Contains('frame <= dropped_frame || (multi_drop_mesh && is_mesh)') -or
            -not $meshSource.Contains('fn mesh_pipelines_skip_in_flight_across_frames_only_when_multi_drop_enabled')) {
            throw '#1643 lost the mesh-only gate or its regression.'
        }
        Assert-LarpMergeResolved
        Invoke-Checked git ($GitIdentity + @('commit','-m','Replay #1643 mesh-only pipeline multi-drop','-m',"Source: $MeshDeltaHead")) | Out-Host
    } catch {
        Invoke-LarpLoggedCommand git @('diff','--cc','--no-ext-diff')
        Invoke-Checked git (@('restore','--source=HEAD','--staged','--worktree','--') + $paths) | Out-Host
        throw
    }
}
$source = (Get-Content -LiteralPath $path -Raw).Replace("`r`n","`n")
$old = @'
        let mk_shader = |stage: &'static str, hash: &str| {
            Arc::new(Shader {
                stage,
                hash: hash.to_owned(),
                container: Default::default(),
                translated: OnceLock::new(),
                quad: OnceLock::new(),
            })
        };
'@ -replace "`r`n","`n"
if (-not $source.Contains($old)) { return }
$helper = [regex]::Match($source,'(?ms)^    fn pending\(stage: &''static str, name: &str\) -> Arc<Pending> \{\n(.*?)^    \}')
if (-not $helper.Success -or -not $helper.Value.Contains('full_hash: [0; 32],') -or
    -not $helper.Value.Contains('Arc::new(Pending::new(vec![shader], None))')) { return }
$shared = $helper.Value.Replace('fn pending','fn test_shader').Replace('-> Arc<Pending>', '-> Arc<Shader>').
    Replace('let shader = Arc::new(Shader {','Arc::new(Shader {').
    Replace("        });`n        Arc::new(Pending::new(vec![shader], None))",'        })')
$pending = @'
    fn pending(stage: &'static str, name: &str) -> Arc<Pending> {
        Arc::new(Pending::new(vec![test_shader(stage, name)], None))
    }
'@
Edit-LarpSource $path $helper.Value ($shared + "`n`n" + $pending)
Edit-LarpSource $path $old '        let mk_shader = test_shader;'
Assert-LarpMergeResolved
Invoke-Checked git ($GitIdentity + @('commit','-m','Use current shader fixtures in mesh pipeline classification test')) | Out-Host
