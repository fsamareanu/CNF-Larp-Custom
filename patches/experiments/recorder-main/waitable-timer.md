# Windows waitable timer screen

The RecorderMain upload-lock control has an existing LARP_FRAME_WAITABLE_TIMER switch. Use 1 in the isolated user.env for the candidate only. Keep presentation-only timing, FG off, the same warm seed, 4K DLSS Performance and 60 FPS. Score 3–140 seconds. Both timer logs confirmed timer selection. No change to defaults or runtime code.

| Metric | Control C | Timer A | Timer B | Control D |
|---|---:|---:|---:|---:|
| Over 35 / 40 / 50 ms | 14 / 8 / 1 | 8 / 3 / 1 | 10 / 5 / 1 | 8 / 3 / 1 |
| Excess over 35 ms (ms) | 99.491 | 52.994 | 63.469 | 45.953 |
| Average FPS | 58.00 | 58.03 | 58.22 | 58.42 |
| 1% / 0.1% lows | 33.21 / 22.26 | 34.67 / 24.02 | 33.77 / 23.42 | 34.79 / 24.96 |
| P95 / P99 ms | 20.55 / 24.91 | 20.68 / 24.65 | 20.41 / 24.50 | 20.21 / 24.65 |
| In band (%) | 45.76 | 45.45 | 47.18 | 48.14 |
| Worst ms | 54.05 | 50.99 | 52.37 | 53.74 |
| Peak near 121 s (ms) | 44.73 | 50.99 | 44.95 | 53.74 |
| Entry log window max ms | 536.6 | 495.7 | 492.3 | 501.6 |
| Resident graphics at warmup | 3908 | 4083 | 4083 | 4083 |

Control C was reused from a prior comparison with different startup residency. The reversed pair with equal residency favored the control on both lows, count and excess. Keep the switch off. No five-minute qualification.
