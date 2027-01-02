# Paired grass experiment, outside the baseline

[Source](https://git.larpcity.xyz/larpcity/larp/commit/65fe7400988f7f7729c1d4b2ba2a3ad917608cce)
from LarpCity #1837, adapted there from Darner #1386. Review APIs
returned 403/404. Use git apply -C1 source.patch on RecorderMain
3cc683e7b50043a35b94721d375c1344a76bab0e. Only the Safe Mode insertion
needs reduced context. Confirm it precedes LARP_LISTS_IN_AIR in the
overrides. Intermediate tree 3cd74e6340ca7d093221b4b73cdc6ffc7151f01e.
The two test references to super::Term fail. Apply tests.patch, the
[upstream merge correction](https://git.larpcity.xyz/larpcity/larp/commit/d206ecd7240c47cf272e8915ae9f8ea5a42e72db)
for that module only. Result 78f26b806b7c60e3c9ab7b42be8f081c5d76045b.
The correction matches e1b9835a9. Five shader and two manifest tests
passed, as did the release build. No full suite for this rejected probe.

LARP_PACKED_GRASS=1 in the private user.env selects two mesh/pixel
pairs on native NVIDIA with barycentrics. Both were created. The change
moves interpolation to the pixel shader using the original packed halves.
No new unsafe code. Different interpolation arithmetic needs image review.
Separate shader forms, translation fingerprint and manifest. Keep the
control cache intact. The primer is excluded. Copy the pilot shader
and blob caches over a private seed, retaining identical 1588 draw history.
The pilot loaded 83655 entries versus 83679 for the previous control,
both built 83652 pipelines with zero failed binds. Compare 3–300 s
using the even pacing section in docs/Performance.md. Different binaries
and warm identities, one screen only. No claim of statistical significance.

| Metric | Even B | Packed |
|---|---:|---:|
| Entry ms |647.0|629.3|
| All >35/40/50 ms |5/2/1|6/3/1|
| Gameplay >35/40/50 ms |1/0/0|2/1/0|
| Gameplay FPS |56.89|56.70|
| 1% / 0.1% / 0.01% |40.51 / 32.89 / 28.37|40.81 / 32.23 / 25.38|
| P95/P99 ms |21.29/22.92|21.29/22.74|
| Worst ms |35.566|43.245|
| In band % |45.93|46.29|
| 195–251 s FPS |52.10|51.83|

One indirect drop warning in each. No errors or obvious persistent
corruption in sampled images. Visual equivalence remains unproven.
No clear boat gain. Restore control and leave switch unset.
