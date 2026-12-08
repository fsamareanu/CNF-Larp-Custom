param([string[]]$GitIdentity)

$path = 'crates/larp-gpu/src/pipeline/make.rs'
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
