# Outstanding-list admission experiment

Apply compat-01d42d5/integration.patch instead of source.patch to RecorderMain
tree 968b24bc54caf8d52287fc0f93c875dd0ec80a4a. Only the context at the
recorder export differs. Result b17ea48f64d8561abbe118045a01e49a3f4c3e05.
Source https://git.larpcity.xyz/larpcity/larp/commit/0f272a66fa7685acb069f69023a29b8c670000fc

Default 256. LARP_LISTS_IN_AIR=auto permits up to 512 when resources allow.
Use the same diagnostic overlays on both sides. Two counterbalanced 3–140 s
screens gave 9 vs 7 and 14 vs 16 intervals over 35 ms (control vs adaptive).
List-limit waits fell from 335 to zero, counts over 40 ms from 15 to 8.
Counts over 50 ms remained 5. Keep experimental. No deployment or cache change.
