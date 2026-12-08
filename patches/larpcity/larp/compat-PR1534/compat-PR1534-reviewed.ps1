@{
            Index = @'
100644 5cf3ff738b8ba79fef948e9273045c1faff9efc2 1	crates/larp-gpu/src/cardzones.rs
100644 9221835fc974a6cc8ac1ebfd6af30fdcb128f59c 2	crates/larp-gpu/src/cardzones.rs
100644 f96bef0a9b0039316acfd3a4d1bf1b40ea4c8769 3	crates/larp-gpu/src/cardzones.rs
'@
            Reason = 'Preserve upstream GPU timing and the custom PR behavior.'
            Patch = @'
diff --git a/crates/larp-gpu/src/cardzones.rs b/crates/larp-gpu/src/cardzones.rs
--- a/crates/larp-gpu/src/cardzones.rs
+++ b/crates/larp-gpu/src/cardzones.rs
@@ -216,15 +216,19 @@
         self.marks.lock().unwrap_or_else(|e| e.into_inner())
     }
 
+    fn clear_marks(&self) {
+        self.key.store(0, Ordering::Relaxed);
+        let mut m = self.marks();
+        m.marks.clear();
+        (m.on, m.closed, m.probed) = (false, 0, false);
+    }
+
     /// For a list taken into use again.
     pub(crate) fn reset(&self) {
         if !on() {
             return;
         }
-        self.key.store(0, Ordering::Relaxed);
-        let mut m = self.marks();
-        m.marks.clear();
-        (m.on, m.closed, m.probed) = (false, 0, false);
+        self.clear_marks();
     }
 }
 
@@ -393,7 +397,78 @@
 
 /// Layers whose runs were read, or will not be: their timestamps are
 /// used again by the next [`layer`].
-static SPARE: Mutex<Vec<Layer>> = Mutex::new(Vec::new());
+static SPARE: Mutex<SpareLayers> = Mutex::new(SpareLayers::new());
+/// Maximum number of spare [`Layer`] objects retained for reuse.
+const MAX_SPARE_LAYERS: usize = 32;
+/// Maximum retained byte footprint across spare [`Layer`] entries in [`SPARE`].
+const MAX_SPARE_BYTES: usize = 16 * 1024 * 1024;
+
+#[derive(Default)]
+struct SpareLayers {
+    layers: Vec<Layer>,
+    bytes: usize,
+}
+
+fn layer_retained_bytes(layer: &Layer) -> usize {
+    let m = layer.zones.marks();
+    let marks_bytes = m.marks.capacity() * std::mem::size_of::<Mark>()
+        + m.marks
+            .iter()
+            .map(|mark| match &mark.name {
+                Cow::Owned(name) => name.capacity(),
+                Cow::Borrowed(_) => 0,
+            })
+            .sum::<usize>();
+    let stamps_bytes = m.stamps.as_ref().map_or(0, |s| {
+        (usize::try_from(s.count).unwrap_or(0) * std::mem::size_of::<u64>() * 2)
+            .next_multiple_of(64 << 10)
+    });
+    std::mem::size_of::<Layer>() + marks_bytes + stamps_bytes
+}
+
+impl SpareLayers {
+    const fn new() -> Self {
+        Self { layers: Vec::new(), bytes: 0 }
+    }
+
+    fn pop(&mut self) -> Option<Layer> {
+        let layer = self.layers.pop()?;
+        self.bytes = self.bytes.saturating_sub(layer_retained_bytes(&layer));
+        Some(layer)
+    }
+
+    fn extend(&mut self, incoming: Vec<Layer>) -> Vec<Layer> {
+        let mut excess = Vec::new();
+        for layer in incoming {
+            if self.layers.len() >= MAX_SPARE_LAYERS {
+                excess.push(layer);
+                continue;
+            }
+            let bytes = layer_retained_bytes(&layer);
+            if self.bytes.saturating_add(bytes) <= MAX_SPARE_BYTES {
+                self.bytes += bytes;
+                self.layers.push(layer);
+            } else {
+                excess.push(layer);
+            }
+        }
+        excess
+    }
+}
+
+fn return_spare(layers: Vec<Layer>) {
+    if layers.is_empty() {
+        return;
+    }
+    for layer in &layers {
+        layer.zones.clear_marks();
+    }
+    let excess = {
+        let mut spare = SPARE.lock().unwrap_or_else(|e| e.into_inner());
+        spare.extend(layers)
+    };
+    drop(excess);
+}
 
 /// At the start of `list`, a list of the layer's own, open and recorded
 /// while a submission is prepared on this thread (or, the present's copy,
@@ -566,7 +641,7 @@
     }
     SENT.take();
     let layers = LAYERS.with(|l| std::mem::take(&mut *l.borrow_mut()));
-    SPARE.lock().unwrap_or_else(|e| e.into_inner()).extend(layers);
+    return_spare(layers);
 }
 
 /// As a flight lands, before its title list of place `run` in the order
@@ -582,7 +657,7 @@
     for layer in &done {
         landed_on(layer.queue, &layer.zones, if layer.ahead { layer.sent } else { sent });
     }
-    SPARE.lock().unwrap_or_else(|e| e.into_inner()).extend(done);
+    return_spare(done);
 }
 
 /// A host queue's row in the profiler, and when the profiler was last told
@@ -1017,3 +1092,60 @@
         assert_eq!(names, wanted);
     }
 }
+
+#[cfg(test)]
+mod tests {
+    use super::*;
+
+    fn test_layer_with_marks_capacity(cap: usize) -> Layer {
+        let zones = OnList::default();
+        zones.marks().marks.reserve_exact(cap);
+        Layer { list: 0, zones, queue: 0, ahead: false, at: None, sent: Sending::default() }
+    }
+
+    #[test]
+    fn return_spare_caps_retained_layers_at_max() {
+        let mut spare = SpareLayers::new();
+        let incoming = (0..MAX_SPARE_LAYERS + 12).map(|_| test_layer_with_marks_capacity(0)).collect();
+        let excess = spare.extend(incoming);
+        assert_eq!(spare.layers.len(), MAX_SPARE_LAYERS);
+        assert_eq!(excess.len(), 12);
+        let more_excess = spare.extend(vec![
+            test_layer_with_marks_capacity(0),
+            test_layer_with_marks_capacity(0),
+        ]);
+        assert_eq!(spare.layers.len(), MAX_SPARE_LAYERS);
+        assert_eq!(more_excess.len(), 2);
+        while spare.pop().is_some() {}
+        assert_eq!(spare.bytes, 0);
+    }
+
+    #[test]
+    fn return_spare_bounds_retained_bytes_under_high_water_frame() {
+        let mut spare = SpareLayers::new();
+        let mark_size = std::mem::size_of::<Mark>();
+        let marks_per_layer = (1024 * 1024) / mark_size;
+        let high_water: Vec<Layer> =
+            (0..24).map(|_| test_layer_with_marks_capacity(marks_per_layer)).collect();
+
+        let excess = spare.extend(high_water);
+        assert!(!excess.is_empty());
+        assert!(spare.layers.len() < MAX_SPARE_LAYERS);
+        assert!(spare.bytes <= MAX_SPARE_BYTES);
+
+        let actual_marks_bytes: usize =
+            spare.layers.iter().map(|l| l.zones.marks().marks.capacity() * mark_size).sum();
+        assert!(actual_marks_bytes <= MAX_SPARE_BYTES);
+        assert_eq!(spare.bytes, spare.layers.iter().map(layer_retained_bytes).sum::<usize>());
+
+        let oversized = test_layer_with_marks_capacity((MAX_SPARE_BYTES / mark_size) + 1024);
+        let small = test_layer_with_marks_capacity(4);
+        let mixed_excess = spare.extend(vec![oversized, small]);
+        assert_eq!(mixed_excess.len(), 1);
+        assert!(spare.bytes <= MAX_SPARE_BYTES);
+
+        while spare.pop().is_some() {}
+        assert!(spare.layers.is_empty());
+        assert_eq!(spare.bytes, 0);
+    }
+}
'@
        }
