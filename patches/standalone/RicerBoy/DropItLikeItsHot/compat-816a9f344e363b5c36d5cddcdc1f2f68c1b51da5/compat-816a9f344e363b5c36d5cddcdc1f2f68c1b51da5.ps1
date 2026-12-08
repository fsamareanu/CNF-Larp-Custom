param([string]$Patch)

$floatPath = 'crates/larp-hle/src/modules/float_mode.rs'
$placementPath = 'crates/larp-hle/src/modules/placement.rs'
$float = (Get-Content -LiteralPath $floatPath -Raw).Replace("`r`n","`n")
$placement = (Get-Content -LiteralPath $placementPath -Raw).Replace("`r`n","`n")
if ($float -cnotmatch 'let keep = keeps_denormals\(value\.as_deref\(\)\);' -or
        -not $placement.Contains("use std::sync::{Mutex, OnceLock};`n`nuse crate::modules::files::host;")) { return $Patch }

$original = Get-LarpFrozenPatchSection $Patch $floatPath
if (-not $original -or $original -cnotmatch '"keep" \| "0" \| "off"') { throw 'Unexpected recording float-mode patch.' }
$floatRepair = @'
diff --git a/crates/larp-hle/src/modules/float_mode.rs b/crates/larp-hle/src/modules/float_mode.rs
--- a/crates/larp-hle/src/modules/float_mode.rs
+++ b/crates/larp-hle/src/modules/float_mode.rs
@@ -37,7 +37,7 @@
 }
__BLANK_CONTEXT__
 fn keeps_denormals(value: Option<&str>) -> bool {
-    value.is_some_and(|v| v.trim().eq_ignore_ascii_case("keep"))
+    value.is_some_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "keep" | "0" | "off"))
 }
__BLANK_CONTEXT__
 #[cfg(test)]
@@ -46,7 +46,8 @@
     fn denormals_are_flushed_unless_explicitly_kept() {
         assert!(!super::keeps_denormals(None));
         assert!(!super::keeps_denormals(Some("")));
-        assert!(!super::keeps_denormals(Some("0")));
+        assert!(super::keeps_denormals(Some("0")));
+        assert!(super::keeps_denormals(Some(" OFF ")));
         assert!(super::keeps_denormals(Some("keep")));
         assert!(super::keeps_denormals(Some(" KEEP ")));
     }
'@
$Patch = $Patch.Replace($original,$floatRepair.Replace("`r`n","`n").Replace('__BLANK_CONTEXT__',' ') + "`n")
$Patch = Set-LarpUniqueText $Patch '@@ -61,6 +61,9 @@ use std::sync::atomic::Ordering::Relaxed;' '@@ -61,5 +61,8 @@ use std::sync::atomic::Ordering::Relaxed;'
$Patch = Set-LarpUniqueText $Patch " use super::float_mode::{console_float_mode, flush_denormals};`n" ''
Write-Host 'Recording port: preserve the shared float-mode parser and extend its opt-outs.'
return $Patch
