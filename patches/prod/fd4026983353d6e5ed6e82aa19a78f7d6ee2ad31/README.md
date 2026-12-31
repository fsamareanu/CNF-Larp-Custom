# Shared table resolution baseline

Source [fd402698](https://git.larpcity.xyz/larpcity/larp/commit/fd4026983353d6e5ed6e82aa19a78f7d6ee2ad31)
by gamingwithhomie, integrated through 3f17d6bd. Use the commit because
the current pull ref with the same number points to a different change.
The review endpoints were unavailable. The original export is source.patch.

Apply only compat-01d42d5/integration.patch to the isolated RecorderMain
experiment after the indirect recorder overlay. The input tree is
9bbbd9cc9fda7686e3aeeadc7619a4fe73ff970f and the output is
0dce4ff72edc3df04f3196b36946edde78bee130. The rendering and mock test
hunks apply directly. Only the Safe Mode overrides, runtime classification
and environment documentation needed new context.

A stage reading all its inline words from one slot resolves the current
list once per bind. Mixed slots retain individual lookup. No list or
borrow crosses the bind. The new unsafe callback is confined to the
upstream mock test. The change does not remove SetPipelineState or
alter its first-bind guard. The switch is runtime-only. Warm the new
build's manifest independently. Use LARP_SINGLE_WORD_TABLE=0 in private
user.env for the control, 1 for the candidate (implicit on). Safe Mode
sets 0. The RecorderMain benchmark includes it by default. See [matched results](../../../docs/Performance.md#shared-table-lookup-on-recordermain).

Validation on the isolated tree used cargo test --locked -p larp-gpu
--lib with filters runtime_knobs, pipeline::host::user_data and
single_word_table_tests (seven passed, two component timings ignored).
Both Safe Mode tests strict_alone_is_safe_too and
the_banner_lists_every_override_budget_and_console passed. The locked
release build succeeded. No full regression or deployment.
