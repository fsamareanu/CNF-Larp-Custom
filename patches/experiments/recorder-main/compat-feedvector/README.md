# Direct upload SSE2 experiment — rejected

Apply integration.patch with git apply to RecorderMain plus the upload lock probe (tree 9d4d225c8bd049fef694064c31696919bfb677de). The resulting tree is 7c161352b77939940ae0d9ccefbfeab167285e89. This local experiment reuses the protected short-copy loop for large mapped pieces and gaps. It changes neither ownership nor cache identity. Related work [3568](https://git.larpcity.xyz/larpcity/larp/pulls/3568) uses a different copy policy.

Locked release built. Targeted heapfeed and safecopy tests passed (70 passed, 5 ignored). Same warm route, 3–140 s after DLSS, controls A/B then candidate. Frames over 35 ms were 22/15/20, worst frames 84.00/58.88/71.03 ms. In the final 25 seconds mean hold was 598/570/585 ns and contention per acquisition was 1543/1476/1495 ns. Copy samples moved to the SSE2 loop without a clear contention reduction. Exclude from baseline.

In the controls, 316/376 and 296/378 sampled lock 65 holds of at least 100 microseconds during recorder seconds 110–140 showed written_back in the stack. These are overlapping samples, not percentages of total frame time.
