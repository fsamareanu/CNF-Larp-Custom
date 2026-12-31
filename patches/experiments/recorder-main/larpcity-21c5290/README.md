# Combined resource-binding screen

Experimental only. After larpcity-1372 (tree b17ea48f64d8561abbe118045a01e49a3f4c3e05)
apply each source.patch with git apply --index in this order.

| Folder | Output tree |
| --- | --- |
| larpcity-21c5290 | 5d42fa7277ecfc98a454e471a483276f9c080a0f |
| larpcity-fe60c0c | d9a7760650491546d60c3220ad9d33baae28b242 |
| larpcity-1e8512e | 47e4bd1d4e126afbfd3fca0e81495dad3f38df62 |

The diagnostic build preserves the extra bind timer immediately inside the stage loop
on both sides. Apply these changes before that instrumentation. Stage-note reuse
defaults on in the experiment and safe mode disables it. Regenerate the build-specific
manifest for each executable. No production default changes.

Adaptive lists on both sides, same recorder groups and warm seed. 4K DLSS Performance,
60 cap, frame generation off. One 3–140 s screen. Candidate ran first.

| Metric | Adaptive control | Combined |
| --- | ---: | ---: |
| Frames over 35 / 40 / 50 ms | 10 / 5 / 2 | 15 / 9 / 3 |
| Mean FPS | 57.13 | 56.88 |
| P95 / P99 ms | 21.63 / 26.45 | 21.68 / 26.11 |
| Worst ms | 54.172 | 90.568 |
| Time above 35 ms summed as excess ms | 79.174 | 175.418 |
| Manifest / warmup / retained graphics | 83652 / 84461 / 3930 | 83652 / 83652 / 3909 |

In 15–17 and 120–122 s, sampled bind P95 fell from 9.5 to 8.1 microseconds.
The longest candidate frame included a 42.586 ms gap between the preceding signal
return and execution of 33 lists, then 40.410 ms in the combined execute-and-signal
stage. Direct presentation took 0.342 ms. No unique cause for the gap was recorded.
The warmup totals differed despite identical manifest counts. Do not infer causality
from one pair. Failed initial screen. No promotion or reverse confirmation.
