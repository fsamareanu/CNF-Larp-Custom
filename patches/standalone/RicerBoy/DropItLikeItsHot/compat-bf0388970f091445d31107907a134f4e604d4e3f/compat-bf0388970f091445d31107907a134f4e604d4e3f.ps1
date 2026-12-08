param([string]$Patch)

# #2586 keeps stripped-form marks when the primary lane-pair form cannot emit.
Invoke-LarpLoggedCommand git @('merge-base','--is-ancestor','d0522978088efdbd2271aade6f55661d0aa9ef57','HEAD')
if ($LASTEXITCODE -ne 0) { return $Patch }

$path = 'crates/larp-shader/src/emit/by_hash.rs'
$section = Get-LarpFrozenPatchSection $Patch $path
$old = @'
+    fn incompatible_shadow_rules_do_not_overlap() {
+        assert!(WHOLE.iter().all(|(hash, _)| !stripped_gone_of(*hash)));
'@ -replace "`r`n","`n"
$new = @'
+    fn only_reviewed_tiled_shadow_rules_overlap() {
+        // #2586 retains stripped marks as a fallback for these lane-pair shaders.
+        let reviewed = [
+            0x65de113e23fa4fdd, 0x466ec41d3f9d24c0, 0x56f3bf2d9388e5a7,
+            0x31d703207b51549a, 0x240cb516c1af0bc3, 0x1d44a723bdebbf27,
+            0xb4b0427232707598, 0xabd7a22106898c66, 0xab5455fc6abb804f,
+            0xd7db57731ada919b,
+        ];
+        for hash in reviewed {
+            assert_eq!(rule_of(hash), Some(Rule::LanePairs), "{hash:016x}");
+            assert!(stripped_gone_of(hash), "{hash:016x}");
+        }
+        for &(hash, _) in WHOLE {
+            assert_eq!(stripped_gone_of(hash), reviewed.contains(&hash), "{hash:016x}");
+        }
'@ -replace "`r`n","`n"
$added = ($new -split "`n").Count - ($old -split "`n").Count
$repaired = Set-LarpUniqueText $section $old $new
$repaired = Set-LarpUniqueText $repaired '@@ -589,6 +603,17 @@' ("@@ -589,6 +603,{0} @@" -f (17 + $added))
$Patch = Set-LarpUniqueText $Patch $section $repaired

# Preserve the fork's single MiscCB exception. Verify it alongside the upstream
# fallback policy for all ten other shaders in upstream's integration test.
$integrationTest = @'
diff --git a/crates/larp-shader/tests/tiled_shadows.rs b/crates/larp-shader/tests/tiled_shadows.rs
--- a/crates/larp-shader/tests/tiled_shadows.rs
+++ b/crates/larp-shader/tests/tiled_shadows.rs
@@ -23,6 +23,7 @@
 /// 32-lane waves, in lane pairs before any other form (`by_hash::rule_of` is `WHOLE`'s
-/// first entry for the hash). Each also stays in `STRIPPED_GONE`: `emit_forms` goes on to
-/// the stripped forms when lane pairs refuse a program, and those keep their marks only
-/// for the programs that list names.
+/// first entry for the hash). The ten upstream variants stay in `STRIPPED_GONE`.
+/// Their stripped forms retain their marks if lane pairs refuse the shader.
+/// DILIH excludes MiscCB because its stripped translation produced block artifacts.
+/// The lane-pair rule still applies to MiscCB.
 ///
 /// Only these: the form of the other tiled shadow programs is not this test's to decide.
@@ -45,9 +46,10 @@
     for (hash, name) in programs {
         let rule = WHOLE.iter().find(|e| e.0 == hash).map(|e| e.1);
         assert_eq!(rule, Some(Rule::LanePairs), "{name} ({hash:016x})");
-        assert!(
+        assert_eq!(
             STRIPPED_GONE.contains(&hash),
-            "{name} ({hash:016x}): its stripped form would lose its marks"
+            hash != 0x804b342cb4b9d1e9,
+            "{name} ({hash:016x}): wrong stripped-form mark policy"
         );
     }
 }
'@ -replace "`r`n","`n"
Write-Host 'Preserved the exact reviewed #2586 lane-pair and stripped-fallback overlap in the DILIH regression.'
$Patch.TrimEnd("`r","`n") + "`n" + $integrationTest + "`n"
