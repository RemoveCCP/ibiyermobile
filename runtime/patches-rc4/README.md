# DSH 0.3.0-rc.4 mobile patch set

This directory is the active Android + OHOS/iOS patch set for the rc.4 engine.
`runtime/patches` is kept as the previous rc.2 patch archive.

`dsh-go-rc4-android.diff` is a **consolidated** patch derived from the last complete rc.2
mobile state. The rc.2 patched tree and pristine upstream rc.2 were three-way merged
against a pristine lockfile install of upstream npm `@deepseek-ai/dsh@0.3.0-rc.4`; all
205 changed files were reviewed and their resulting hashes recorded in `pins.json`.
The strict hash-checking patcher verifies it on a fresh rc.4 prefix, so the patch is not
simply a permissive `--record` over unreviewed fork output.

Four rc.2→rc.4 conflicts were resolved before recording:

- `@earendil-works/pi-ai` `anthropic-messages.js`: rc.4 dropped the helper definitions
  from the main file into `anthropic-messages.lazy.js`. Keep rc.4's `Anthropic` default
  import and import `usesAdaptiveThinking` / `mapThinkingLevelToEffort` from that lazy
  module, where the migrated mobile helper bodies now live.
- `dsh-tool-bash/lib/index.js`: rc.4 extracts the tool definition to a local `definition`
  and adds a required-parameter wrapper. Preserve the companion result hook and apply
  the rc.4 wrapper to its returned definition.
- `dsh-api-remotes/lib/client.js`: the minified bundle changed on both sides.
  Both bundles were formatted with Prettier and three-way merged without conflict;
  the formatted merged JS (syntax checked with `node --check`) is the patched file.
- `dsh-api-remotes/lib/client.js.map`: the rc.4 map is left untouched; source-map
  fidelity for the browser bundle is not part of runtime behaviour.

`ohos/dsh-go-rc4-ohos.diff` is the rc.4 port of the 32 rc.2 `ohos/` platform patches
(36 files). They were three-way merged with the final rc.4 Android baseline: all 36
files merged cleanly with no conflicts, then recorded on a fresh rc.4 prefix with the
strict patcher. `series` and `pins.json` select only the Android diff for `--target
android`, and both diffs in order for `--target ohos`. The OHOS/iOS input chain was
validated with Node 24.22.1 + npm 11.9.0 at DSH 0.3.0-rc.4. Source provenance and the
full audit are in `docs/mobile-integration/`.
