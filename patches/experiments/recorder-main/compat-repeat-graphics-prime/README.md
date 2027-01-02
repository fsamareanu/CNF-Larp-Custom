# Repeated startup recording experiment

Apply integration.patch after 3cc683e7b50043a35b94721d375c1344a76bab0e.
Patch SHA-256 9461AAA50E8B491D300D14AB456B11C7A4D9EEB0520F6B049ECC9CBF554484C7.
Tree 5cd5f179fcec6b4c98bbf7848e3222c6a85c3829. Extends the local
[graphics prime](../../../../patches/prod/594bcb97f9373eb38404d11cf30affcb318b5ff0/compat-recorder-main/integration.patch)
for diagnosis only. LARP_REPEAT_PRIME=1 in isolated user.env records
32 independent private lists instead of one per eligible pipeline before
publication. No GPU submission, no new unsafe code, no per-draw changes.
The gameplay first-bind guard remains. slow_repeat_lists counts extra
lists taking at least 1 ms including allocator creation and close.
Stop at the first failure. Default off. Remove the experiment after use.

In a previous control many slow driver calls had prior counts between
18 and 27 inclusive. This probe tests whether a count alone moves
that work into startup. Scored runs used the same 83,656-entry manifest
after an initial unscored creation, 4K DLSS Performance M, 60 FPS cap,
FG off. Short A on/off and B off/on include presentation and psouse.
Long off/on uses presentation alone. Use the documented reset-relative
cuts on gameplay from 3 s. Inclusive counts retain all scene changes.

| Metric | Off A | On A | Off B | On B | Off long | On long |
|---|---:|---:|---:|---:|---:|---:|
| Manifest load to warmup complete s |20.24|24.50|17.99|23.50|18.24|24.24|
| Entry ms |607.7|594.4|606.8|613.1|557.5|626.1|
| Inclusive >35/40/50 |5/1/1|3/1/1|7/1/1|4/3/1|7/2/1|7/4/1|
| Gameplay >35/40/50 |2/0/0|1/0/0|4/0/0|2/2/0|3/0/0|4/2/0|
| Gameplay FPS |58.68|58.77|58.71|58.75|56.93|56.52|
| 1% FPS |37.10|38.12|36.94|37.71|40.23|39.23|
| 0.1% FPS |29.68|30.77|29.03|28.51|31.94|29.48|
| 0.01% FPS |28.10|27.68|26.16|22.82|26.23|22.90|
| P95/P99 ms |19.74/24.28|19.51/23.69|19.59/24.29|19.61/23.50|21.42/22.86|21.61/23.14|
| Worst gameplay ms |35.589|36.131|38.221|43.817|38.829|46.853|
| In band % |46.90|47.88|47.86|47.49|44.39|43.16|
| Repeated slow binds 3–7 s |106|100|101|106|unmeasured|unmeasured|

The 0.01% low regressed in all three pairs. The long pilot also missed
both other low targets and added six seconds of startup. Do not promote.
Locked release build, replay and three targeted tests passed (eligibility,
bound and failure, manifest). No failed binds or logged errors. One dropped
indirect warning on control A and long control. No persistent visual issue
in sampled images. Full regression suite deferred for this isolated probe.
