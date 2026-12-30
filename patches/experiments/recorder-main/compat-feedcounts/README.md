# Queued upload accounting outside the mutex (experimental)

On [01d42d5](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05),
count successful pieces under the queue lock and publish totals after
unlock, including partial retries. Frame counters can cross a sampling
boundary. No change to actual copying, memory ownership or shader identity.
Related [#1309](https://git.larpcity.xyz/larpcity/larp/pulls/1309) and
[#3859](https://git.larpcity.xyz/larpcity/larp/pulls/3859) address queue
reuse and unlocked copying. No external changes imported.

Apply integration.patch to RecorderMain ea358b217efc2bccdfdb56046d177e74e6f5b72f
for c2fd9e80d7c38d8ce4c49dee15471eb74d741f7f or heldinfo
7e6ab229a90b680076cb203f86d3c2cd4d1bcbc2 for 201c20917da24288dbcc9ad4f3491034245605a3.
With [upload probes](../compat-feedlock/README.md) on heldinfo,
9d4d225c8bd049fef694064c31696919bfb677de gives b2a1e0e20bd1d6e397b2e0c69bfaa1b0be6ed6a7.
Locked release built. 68 heapfeed tests passed, 4 ignored.

## Matched screen

Same 83,652-entry manifest, 4K DLSS Performance, FG and debug off,
60 cap, seconds 3–140. No dropped recorder events. Lock metric is
summed contention time divided by all recorded lock 65 acquisitions
from 115 to 140 seconds. Parallel waits overlap.

| Arm | >35/40/50 ms | Excess >35 ms | FPS | 1%/0.1% | P95/P99 ms | Worst ms | Entry ms | Lock ns |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Control A | 22/12/3 | 191.93 | 56.36 | 29.08/18.82 | 22.76/28.54 | 84.00 | 562.26 | 1543 |
| Patch A | 20/12/4 | 161.23 | 56.33 | 29.20/19.87 | 22.87/29.34 | 60.05 | 524.85 | 1219 |
| Patch B | 21/10/3 | 135.76 | 56.43 | 29.47/20.71 | 22.75/28.64 | 57.30 | 595.03 | 1163 |
| Control B | 15/8/2 | 122.43 | 56.27 | 30.69/20.53 | 22.73/27.79 | 58.88 | 493.16 | 1476 |

Keep as an experiment. Both pairs cut lock contention by 21%, but
the reversed pair lost on slow frames. Across both pairs 37 became 41
over 35 ms and P99 worsened in both. Two late pipeline jobs appeared
in Control A alone near the hitch, so the lower peak is not attributable
to this change. Restored the instrumented control.
