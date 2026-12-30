# Join large write-backs at overlap or consumption

Experimental local patch on [LarpCity](https://git.larpcity.xyz/larpcity/larp/commit/01d42d501e2310af5358f2f4069841a8da525b05). Apply integration.patch with git apply after the upload timing probe (9d4d225c8bd049fef694064c31696919bfb677de to 8fd903c3af45858b267693c8b7302e9f94d4cecd). Also applies to plain RecorderMain (result c6e46274c1ac8ae2fdbdf1eca9f1b82cb0125f0e) and heldinfo without the probe (296c615ecd5d07465a9962c4f43f25d542072113).

The two controls attributed 316/376 and 296/378 sampled long holds to written_back. Unlike [3859](https://git.larpcity.xyz/larpcity/larp/pulls/3859), this keeps one ordered queue and the small-write packer. Only a whole direct write-back of at least 64 KiB may copy outside FEED. Each gets a shared completion cell. Announcements scan outstanding ranges and join overlaps. Drain, reset and ownership changes join all. Trim skips busy batches. No new unsafe code, switch or cache change. The probe no longer includes unlocked copying in hold time, so compare contention and frame times.

Locked release and targeted heapfeed, staging and safecopy tests (114 passed, 7 ignored). Warm 3–140 s screen against control B reduced frames over 35 ms from 15 to 9 and late contention from 1476 to 1037 ns per acquisition. Worst frame rose from 58.88 to 72.70 ms. Pending confirmation, outside default replay.
