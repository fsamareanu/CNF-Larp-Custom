@{
            Index = @'
100644 74580bcbf8c79c79b26dec34311040a140a8ff40 1	crates/larp-hle/src/modules/apu.rs
100644 7ccd5be9b07a7b2d6bc2b24ba8d182d260e77f04 2	crates/larp-hle/src/modules/apu.rs
100644 86c94e91fb85b16c946dbf205ef1f9f868f91d77 3	crates/larp-hle/src/modules/apu.rs
100644 cf22e48541a1c2a96c108e6bc86e0605ffe801f9 1	crates/larp-hle/src/modules/audio.rs
100644 f20d7123c457dc6ce841d28783702555fec131bc 2	crates/larp-hle/src/modules/audio.rs
100644 9eb3d8cab92482a8f95c7512b3bbd343a7b54b1e 3	crates/larp-hle/src/modules/audio.rs
'@
            Reason = 'Combine the audio pools and denormal handling with the newer scratch buffers and decoder wakeup.'
            Patch = @'
diff --git a/crates/larp-hle/src/modules/apu.rs b/crates/larp-hle/src/modules/apu.rs
index 7ccd5be..dc033db 100644
--- a/crates/larp-hle/src/modules/apu.rs
+++ b/crates/larp-hle/src/modules/apu.rs
@@ -142,8 +142,21 @@ pub struct Connection {
     state: Mutex<State>,
 }
 
+/// Commands run on the title's audio thread, which has a block to fill
+/// every few milliseconds: nothing on their way allocates or frees. The
+/// process heap is one lock shared with every thread (the GPU's submission
+/// threads among them, which allocate all the time), and its operations
+/// take longer the more a long session has fragmented it: an allocation
+/// per packet had the audio thread waiting on that lock until it missed
+/// its blocks, and the sound crackled after 20 to 30 minutes of play. So
+/// decoding goes through one scratch buffer, and a deactivated stream is
+/// kept (with its decoder's and converter's memory) for the next
+/// activation of its channels.
 struct State {
     streams: Vec<Option<Stream>>,
+    /// Deactivated streams, for the next activations.
+    spare: Vec<Stream>,
+    /// Decoded frames of the packet at hand ([`MAX_FRAMES`] stereo).
     /// Results not yet dequeued, per stream.
     queued: Vec<u32>,
     results: VecDeque<ApuResult>,
@@ -220,8 +233,10 @@ pub extern "system" fn XApuConnect(
         chunk: input.frames_per_output as usize,
         state: Mutex::new(State {
             streams: (0..streams).map(|_| None).collect(),
+            spare: Vec::with_capacity(streams),
             queued: vec![0; streams],
-            results: VecDeque::new(),
+            // Room for every command the streams may have queued.
+            results: VecDeque::with_capacity(streams * input.commands_per_stream as usize),
             commands: 0,
             dequeued: 0,
             pcm_scratch: Vec::new(),
@@ -284,16 +299,22 @@ pub extern "system" fn XApuEnqueueCommand(
         input_length: 0,
         input: std::ptr::null(),
     };
-    let state_ref = &mut *state;
-    let slot = &mut state_ref.streams[stream];
+    let State { streams, spare, pcm_scratch, .. } = &mut *state;
+    let slot = &mut streams[stream];
     match id.kind {
         ACTIVATE => {
             // SAFETY: an activate command is this struct.
             let activate = unsafe { command.cast::<Activate>().read_unaligned() };
             let (channels, start_pitch) = (activate.channels, activate.start_pitch);
             tracing::debug!(stream, channels, process = connection.process, "audio stream activated");
+            let kept = spare.iter().rposition(|s| s.channels() == channels as usize);
             result.error = if slot.is_some() {
                 ALREADY_ACTIVE
+            } else if let Some(at) = kept {
+                let mut s = spare.swap_remove(at);
+                s.restart(start_pitch);
+                *slot = Some(s);
+                S_OK
             } else {
                 match Stream::new(connection.process, channels, start_pitch) {
                     Some(s) => {
@@ -308,7 +329,9 @@ pub extern "system" fn XApuEnqueueCommand(
             };
         }
         DEACTIVATE => {
-            *slot = None;
+            if let Some(s) = slot.take() {
+                spare.push(s);
+            }
             #[cfg(feature = "diagnostics")]
             opus_log(handle, stream, None);
         }
@@ -323,9 +346,9 @@ pub extern "system" fn XApuEnqueueCommand(
             let command = unsafe { command.cast::<Process>().read_unaligned() };
             match slot {
                 Some(Stream { decoder: Some(d), converter: None, .. }) => {
-                    process(d, connection.options, &command, &mut state_ref.pcm_scratch, &mut result);
+                    process(d, connection.options, &command, pcm_scratch, &mut result);
                 }
-                Some(s) => s.convert(connection, &command, &mut state_ref.pcm_scratch, &mut result),
+                Some(s) => s.convert(connection, &command, pcm_scratch, &mut result),
                 None => result.error = INVALID_STREAM,
             }
             #[cfg(feature = "diagnostics")]
@@ -404,6 +427,26 @@ impl Stream {
         Some(Stream { decoder, converter })
     }
 
+    /// The channels it was activated with.
+    fn channels(&self) -> usize {
+        match (&self.decoder, &self.converter) {
+            (Some(d), _) => d.channels(),
+            (None, Some(c)) => c.channels,
+            (None, None) => 0,
+        }
+    }
+
+    /// A kept stream as a new activation would make it: both reset, the
+    /// converter at `start_pitch`, their memory kept.
+    fn restart(&mut self, start_pitch: f32) {
+        if let Some(d) = &mut self.decoder {
+            let _ = d.reset_state();
+        }
+        if let Some(c) = &mut self.converter {
+            c.restart(start_pitch);
+        }
+    }
+
     /// Back to as activated: the decoder and the converter, or with
     /// `XApuCommandOptions::Decoder` the decoder only.
     fn reset(&mut self, decoder_only: bool) {
@@ -555,10 +598,15 @@ impl Converter {
     }
 
     fn reset(&mut self) {
-        self.pitch = self.start_pitch;
+        self.restart(self.start_pitch);
+    }
+
+    /// As new at `start_pitch`, keeping the memory of its buffers.
+    fn restart(&mut self, start_pitch: f32) {
+        let fresh = Converter::new(self.channels, start_pitch);
+        (self.start_pitch, self.pitch, self.pos) = (fresh.start_pitch, fresh.pitch, fresh.pos);
         self.input.clear();
         self.input_head = 0;
-        self.pos = 0.0;
         self.output.clear();
     }
 
@@ -895,6 +943,50 @@ mod tests {
         }
     }
 
+    /// A deactivated stream is kept and given to the next activation of its
+    /// channels, which finds it as a new one: nothing kept from before, at
+    /// its own start pitch.
+    #[test]
+    fn a_kept_stream_starts_as_new() {
+        let (handle, base) = connect(CONVERT_PCM, 256, 0);
+        let frames = 200usize;
+        let samples: Vec<f32> = (0..frames).flat_map(|i| [i as f32, -(i as f32)]).collect();
+        // SAFETY: inside the connection memory.
+        unsafe { std::ptr::copy_nonoverlapping(samples.as_ptr().cast::<u8>(), base, samples.len() * 4) };
+        let command = Process {
+            id: id(PROCESS, 0),
+            pitch_ramp: 0.0,
+            target_pitch: 1.0,
+            first_frame: 0,
+            frame_count: frames as u32,
+            input_length: (samples.len() * 4) as u32,
+            input: base,
+            output_length: 256 * 2 * 4,
+            output: base.wrapping_add(0x1_0000),
+        };
+        // Left holding converted frames and its pitch at 1.
+        let start = activate(0, 2, 0.5);
+        let error = run(handle, (&raw const start).cast()).error;
+        assert_eq!(error, S_OK);
+        run(handle, (&raw const command).cast());
+        let stop = id(DEACTIVATE, 0);
+        let error = run(handle, (&raw const stop).cast()).error;
+        assert_eq!(error, S_OK);
+        // SAFETY: a connection from `connect`.
+        assert_eq!(lock(unsafe { &*handle }).spare.len(), 1);
+
+        let again = activate(0, 2, 1.0);
+        let error = run(handle, (&raw const again).cast()).error;
+        assert_eq!(error, S_OK);
+        // SAFETY: as above.
+        assert_eq!(lock(unsafe { &*handle }).spare.len(), 0, "the kept stream was taken");
+        let first = run(handle, (&raw const command).cast());
+        let (given, data) = (first.frames, first.state_data);
+        assert_eq!(given, 0);
+        assert_eq!(data & 0xffff, 199, "as a new stream at pitch 1: nothing from before");
+        assert_eq!(XApuDisconnect(handle), S_OK);
+    }
+
     /// Opus decoded and converted at pitch 2: half the frames, in outputs.
     #[test]
     fn decoded_opus_converts_at_its_pitch() {
diff --git a/crates/larp-hle/src/modules/audio.rs b/crates/larp-hle/src/modules/audio.rs
index 2a7d7f6..75cc33e 100644
--- a/crates/larp-hle/src/modules/audio.rs
+++ b/crates/larp-hle/src/modules/audio.rs
@@ -511,6 +511,13 @@ pub extern "system" fn AcpHalAllocateShapeContexts(contexts: *mut ShapeContexts)
     let mut xma = XMA.write().unwrap_or_else(|e| e.into_inner());
     xma.array = arrays[4] as usize;
     xma.slots = (0..counts[4]).map(|_| Slot::default()).collect();
+    drop(xma);
+    // Every voice's buffers, made now rather than as the voices play.
+    let mut spare = lock(&BUFFERS);
+    spare.reserve(counts[4] as usize);
+    while spare.len() < counts[4] as usize {
+        spare.push((VecDeque::with_capacity(2 * VOICE_SAMPLES), Vec::with_capacity(2 * xma::FRAME_SAMPLES)));
+    }
     S_OK
 }
 
@@ -622,11 +629,41 @@ fn resume_carry(context: ContextWords, channels: usize, rate: u32) -> Option<xma
     decoder.resume(&carry).then_some(decoder)
 }
 
+/// The sample buffers of disabled voices, for the next ones enabled.
+/// Voices are enabled and disabled by the title's audio thread and fed by
+/// the decoder's, both on a deadline: neither allocates or frees for a
+/// voice once there are buffers (the process heap's lock is every
+/// thread's, and a long session makes it slow to get; see `apu`'s
+/// `State`).
+static BUFFERS: Mutex<Vec<(VecDeque<i16>, Vec<i16>)>> = Mutex::new(Vec::new());
+
+/// Room for a frame and a block on their way out, per channel.
+const VOICE_SAMPLES: usize = 2 * (xma::FRAME_SAMPLES + SAMPLES_PER_BLOCK);
+
+fn take_buffers() -> (VecDeque<i16>, Vec<i16>) {
+    lock(&BUFFERS).pop().unwrap_or_else(|| {
+        (VecDeque::with_capacity(2 * VOICE_SAMPLES), Vec::with_capacity(2 * xma::FRAME_SAMPLES))
+    })
+}
+
+fn give_buffers(mut pcm: VecDeque<i16>, mut frame: Vec<i16>) {
+    pcm.clear();
+    frame.clear();
+    let mut spare = lock(&BUFFERS);
+    // (Room for every voice was made with the context array.)
+    if spare.len() < spare.capacity() {
+        spare.push((pcm, frame));
+    } else {
+        drop(spare);
+        drop((pcm, frame));
+    }
+}
+
 struct Voice {
     decoder: Option<xma::Decoder>,
     pcm: VecDeque<i16>,
     /// Persistent scratch buffers reused across decoded frames and flushes.
-    scratch: Vec<i16>,
+    frame: Vec<i16>,
     frame_buf: Vec<u8>,
     /// Samples per channel still to drop (start or loop subframe skips).
     skip: usize,
@@ -832,10 +869,20 @@ impl Xma {
         if decoder.is_some() {
             tracing::debug!(index, "XMA voice goes on from its overlap buffer");
         }
+        // (A voice enabled again without being disabled gives its own.)
+        let (pcm, frame) = match voice.take() {
+            Some(old) => {
+                let (mut pcm, mut frame) = (old.pcm, old.frame);
+                pcm.clear();
+                frame.clear();
+                (pcm, frame)
+            }
+            None => take_buffers(),
+        };
         *voice = Some(Voice {
             decoder,
-            pcm: VecDeque::with_capacity(xma::FRAME_SAMPLES * channels),
-            scratch: Vec::with_capacity(xma::FRAME_SAMPLES * channels),
+            pcm,
+            frame,
             frame_buf: Vec::with_capacity(xma::PACKET_BYTES),
             skip: words.field(1, 24, 3) as usize * xma::SUBFRAME_SAMPLES,
             ended: false,
@@ -883,6 +930,7 @@ impl Xma {
             input_bits = words.field(0, 0, 12) * xma::PACKET_BYTES as u32 * 8,
             "XMA voice disabled"
         );
+        give_buffers(voice.pcm, voice.frame);
     }
 
     /// Moves the title's read block on, which frees output space.
@@ -1048,9 +1096,9 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
             if let Some(decoder) = &mut voice.decoder
                 && !save_carry(context.words, decoder)
             {
-                voice.scratch.clear();
-                decoder.flush(&mut voice.scratch);
-                voice.pcm.extend(&voice.scratch);
+                voice.frame.clear();
+                decoder.flush(&mut voice.frame);
+                voice.pcm.extend(&voice.frame);
             }
             voice.ended = true;
             voice.trace.ended_ms = Some(voice.trace.since.elapsed().as_millis());
@@ -1080,9 +1128,9 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
         return true;
     };
     let decoder = voice.decoder.get_or_insert_with(|| xma::Decoder::new(channels, context.rate()));
-    voice.scratch.clear();
+    voice.frame.clear();
     voice.trace.frames += 1;
-    if let Err(e) = decoder.decode(&voice.frame_buf, frame.bits, &mut voice.scratch) {
+    if let Err(e) = decoder.decode(&voice.frame_buf, frame.bits, &mut voice.frame) {
         voice.trace.bad_frames += 1;
         if voice.trace.bad_frames <= 2 {
             tracing::debug!(
@@ -1103,7 +1151,7 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
     let looping = loops > 0 && ends_loop;
     if looping {
         let keep = (context.field(1, 12, 2) as usize + 1) * xma::SUBFRAME_SAMPLES * channels;
-        voice.scratch.truncate(keep);
+        voice.frame.truncate(keep);
         next = context.field(3, 0, 26) as usize;
         if loops != 255 {
             context.set_field(0, 12, 8, loops - 1);
@@ -1111,9 +1159,9 @@ fn decode(context: &mut DecoderContext<'_>, voice: &mut Voice) -> bool {
     }
     // What is still to skip is this frame's (the stream's first, or a
     // loop's first when it is its last too).
-    let skip = (voice.skip * channels).min(voice.scratch.len());
+    let skip = (voice.skip * channels).min(voice.frame.len());
     voice.skip -= skip / channels;
-    voice.pcm.extend(&voice.scratch[skip..]);
+    voice.pcm.extend(&voice.frame[skip..]);
     if looping {
         // The loop's own skip is of its first frame, decoded next: not of
         // this one, its last.
@@ -1228,6 +1276,8 @@ fn wake_decoder() {
         std::thread::Builder::new()
             .name("larp XMA decoder".into())
             .spawn(move || {
+                // Flush denormals from fading voices.
+                super::float_mode::console_float_mode();
                 #[cfg(windows)]
                 if priority != 0 {
                     use windows_sys::Win32::System::Threading::{GetCurrentThread, SetThreadPriority};
@@ -1776,6 +1826,44 @@ mod tests {
         assert_eq!(live.field(0, 27, 5), 2);
     }
 
+    /// A voice enabled again (without a disable between) starts with its own
+    /// buffers emptied, not new ones; disabled, it gives them back emptied.
+    #[test]
+    fn xma_reenabled_voices_reuse_cleared_buffers() {
+        let _serial = lock(&CONTEXT_TESTS);
+        let mut words = [0u32; 16];
+        let state = Xma { array: words.as_mut_ptr() as usize, slots: vec![Slot::default()] };
+        // 48 kHz mono.
+        state.context(0).unwrap().set(1, 3 << 27);
+        let held = |state: &Xma| {
+            let voice = lock(&state.slots[0].voice);
+            let v = voice.as_ref().unwrap();
+            (v.pcm.len(), v.frame.len(), v.pcm.capacity(), v.frame.as_ptr() as usize)
+        };
+
+        state.enable(0);
+        {
+            let mut voice = lock(&state.slots[0].voice);
+            let v = voice.as_mut().unwrap();
+            v.pcm.extend([1i16; 300]);
+            v.frame.extend([2i16; 300]);
+        }
+        let (_, _, pcm_room, frame_at) = held(&state);
+
+        state.enable(0);
+        let (pcm, frame, room, at) = held(&state);
+        assert_eq!((pcm, frame), (0, 0), "old samples are gone");
+        assert_eq!((room, at), (pcm_room, frame_at), "the same buffers, not new ones");
+
+        // (Room in the pool, as the context array makes it.)
+        lock(&BUFFERS).reserve(1);
+        state.disable(0);
+        assert!(lock(&state.slots[0].voice).is_none());
+        let spare = lock(&BUFFERS);
+        let back = spare.iter().find(|(_, f)| f.as_ptr() as usize == frame_at);
+        assert!(back.is_some_and(|(p, f)| p.is_empty() && f.is_empty()), "given back emptied");
+    }
+
     #[test]
     fn xma_publication_uses_the_live_read_position() {
         let _serial = lock(&CONTEXT_TESTS);
@@ -1833,7 +1921,7 @@ mod tests {
         Voice {
             decoder: None,
             pcm: std::iter::repeat_n(0, blocks * SAMPLES_PER_BLOCK).collect(),
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: true,
@@ -2181,7 +2269,7 @@ mod tests {
         let mut voice = Voice {
             decoder: None,
             pcm: VecDeque::new(),
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: false,
@@ -2253,7 +2341,7 @@ mod tests {
         let mut voice = Voice {
             decoder: None,
             pcm: VecDeque::new(),
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: false,
@@ -2410,7 +2498,7 @@ mod tests {
         let mut voice = Voice {
             decoder: None,
             pcm,
-            scratch: Vec::new(),
+            frame: Vec::new(),
             frame_buf: Vec::new(),
             skip: 0,
             ended: true,
'@
        }
