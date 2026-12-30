# Graphics heap announcement waits

[Recorder instructions](../../../../docs/Recorder.md#shared-graphics-heap-announcements-on-recordermain)
and [source](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05).
Related work [#3568](https://git.larpcity.xyz/larpcity/larp/pulls/3568)
addresses coalescing. This local diagnostic preserves the source copy
policy and records mutex 65 only in the queued announcement path.

On the heldinfo control 7e6ab229a90b680076cb203f86d3c2cd4d1bcbc2,
replay yields 9d4d225c8bd049fef694064c31696919bfb677de.
Locked release built. 67 heapfeed tests passed, 4 ignored. 48 inspector
tests passed. A warm 4K DLSS Performance capture, FG off, had 22/12/3
frames over 35/40/50 ms and an 84 ms peak. This is instrumented evidence,
not a performance comparison. During a 4.759 ms job wait the signaling
worker recorded 518 contended upload acquisitions totaling 2.3087 ms
and seven contended material acquisitions totaling 0.0014 ms. The full
frame included 520 contended uploads on that worker, 2.3093 ms in
both HTML and JSON. Preserve the distinction between wait and frame.
