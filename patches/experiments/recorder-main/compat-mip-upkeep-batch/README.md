# Mip residency worker wake experiment

Experimental only. Apply integration.patch to RecorderMain tree
c5d291f8c3d271cd9a138fefc3e56ba25d4b5230 to obtain
f4e76b7868dfa97b111b73156fe2ec565ee89696. Based on
[upstream slot upkeep](https://git.larpcity.xyz/larpcity/larp/commit/81733f2fd267c84ea66c157edcfe9fa432a2f493).
The review API returned 404. The worker queue and mandatory drain remain
unchanged. A thread-local counter defers the speculative wake until the
sixteenth accepted write or the outer job returns. No renderer setting
changes. The descriptor source participates in warm manifest identity.

Locked release and eight focused tests passed, including nested writes,
thread isolation and the existing loom sleep test. Full regression deferred
after a failed warm screen. Private source and executables restored.
Identical user.env, 4K DLSS Performance M, cap 60, no FG, presentation only,
D3D12 background work disabled. Both made 83,652 pipelines. Prime each
manifest independently. Score 3–140 s excluding [120.85,121.05).

| Metric | Immediate | Batch |
|---|---:|---:|
| Entry ms | 480.9 | 507.0 |
| All >35/40/50 ms | 7/3/1 | 8/5/3 |
| Gameplay >35/40/50 ms | 5/2/0 | 6/3/2 |
| FPS | 58.28 | 58.04 |
| Lows 1% / 0.1% / 0.01% | 35.88/27.07/24.07 | 34.41/23.71/15.64 |
| P95/99 ms | 20.36/23.88 | 20.43/25.70 |
| Worst ms | 41.548 | 63.931 |
| 54–60 FPS share | 48.34% | 48.43% |

No logged errors or obvious persistent visual corruption in sampled images.
The pilot logged one indirect drop. No reverse pair. The first-use period
at 122.25–122.65 s peaked at 35.219 ms on control and 63.931 ms on pilot.

## Diagnostic evidence on the control

A separate 119–129 s full capture recorded 7,040,586 events with no loss.
Seven non-transition frames exceeded 35 ms. All seven longest title waits
ended within 7–12 us of signals from one worker. Four intervals contained
mip reads. During the 16.904 ms wait in frame 8201, 11 completed jobs
reported 11.589 ms in loads with 1,081 read issues during the wait. These
sums include nested activity and may cross boundaries. No PSO wait overlapped
that frame. The sole PSO wait was 6.690 ms at capture time 6.329 s.

The other three waits included nested waits on recording threads. In
frames 8198 and 8314, those threads recorded 694 and 742 indirect calls
before signaling. Inspect the gaps between calls as well as call durations.
Do not treat the call count as measured cost or add nested times.
