# dsh-go → Ibiyer Harness 0.3.0-rc.4 mobile runtime rebase audit

Date: 2026-12-22 · Task: shared `task-1` (engine-audit) · Scope: read-only analysis of dsh-go / DSH / Ibiyer sources.

**Nothing in this document was executed: no runtime build, APK build, npm install, patch record or device run was
performed.** Patch-application counts below come from in-memory probes that re-implement `rtbuild.py`'s hunk
matcher; they are evidence about likely conflicts, not build results. All source reads were read-only.

Working copies used:

- `ibiyer-mobile/` — extracted dsh-go `main` snapshot at
  `1476978dae1708bf97ce7c4e4b461b11deaa5e94` (confirmed by `.git` HEAD there).
- `C:/Users/zzj20/dsh030-merged` — Ibiyer fork worktree, branch `build/ibiyer-macos`, HEAD
  `be561049fcec1e1bf17083a1d60ca00b0185ca32`.

---

## 0. Bottom line

1. **The first version cannot stay on rc.2.** `@oh-story/dsh@0.1.35` declares
   `engines.dsh: ">=0.3.0-rc.4 <0.3.1-0"` and DSH's plugin manager enforces that range. VIP discovery is also
   not a standalone plugin: it depends on Ibiyer's host-side "client directory" feature spread over
   `llm-pi-ai`, `llm`, `api-settings-controller`, `api-session-controller`, client model UI and a credential
   provider (see the parallel `task-2` [delta audit](ibiyer-delta-audit.md)).
2. **A clean official rc.2→rc.4 rebase is mostly mechanical, but not conflict-free.** My 15-package npm spot
   check found two first-layer patches failing their first hunk on pristine official rc.4 package files:
   `dsh-api-remotes.diff` and `companion/dsh-tool-bash.diff`. A separate empirical clean-install check by the
   lead (WSL, 2026-12-22) then failed **earlier** in the chain at `pi-ai.diff` hunk 1: fresh
   `@deepseek-ai/dsh@0.3.0-rc.4` resolves `@earendil-works/pi-ai@1.11.0`, whose
   `anthropic-messages.js` import (`import Anthropic from "@anthropic-ai/sdk";`) no longer matches the
   patch's rc.2-era import form. So **at least three upstream conflicts are known and the full official
   rc.4 conflict list is not yet enumerated** (the lead's 3-way merge is still in progress). The rc.1→rc.2
   upgrade was a pins/lock/tests bump with only the two `dsh-app-boot` patch bodies re-authored.
3. **Ibiyer's rc.4 tree is not a thin feature toggle on official rc.4.** Its built `lib/*.js`,
   `src/*.ts` and types differ materially from official npm rc.4 in core engine packages (VIP model
   directory, model catalog metadata, config-editor cancellation, `excludedBundles`, etc.). Ibiyer also pins
   different dependency versions (e.g. `@earendil-works/pi-ai@1.9.0` with its own pnpm patch, vs dsh-go's
   rc.2 lock at `1.10.0` and a fresh official rc.4 install at `1.11.0`). A hunk-only probe of the current
   dsh-go chain against Ibiyer's build artifacts
   gives **102/119 Android patches passing hunks (17 failed)** and **130/151 OHOS/iOS patches passing
   (21 failed)**; those numbers are lower bounds on the pin/review work because exact SHA-256 pin preflight
   would also reject every pinned file whose bytes Ibiyer changed.
4. **Recommended path: a two-layer hybrid, not one big-bang rebase.**
   - **L1 (generic):** rebase dsh-go to official rc.4 first: new lockfile, new rc.4 pins, port the confirmed
     upstream conflicts, keep the upstream patch chain independently re-recordable and testable.
   - **L2 (Ibiyer overlay):** apply only the first-version must-have Ibiyer host delta as a separate,
     clearly-owned overlay (ideally its own directory/manifest, applied after L1); port the dsh-go mobile
     hunks that overlap Ibiyer-modified packages at source level, not by blindly `--record`-ing over fork
     build output.
   - Keep Oh Story 0.1.35 + the Seedream URL fix as plugin assets (they do not need an engine-patch rebase,
     only rc.4); trim desktop-only parts (React gateway settings UI, `@napi-rs/keyring`) from the phone build.
5. **iOS is a separate gate.** iOS/OHOS apply the same `ohos` target set (151 patches). The shared
   composition pins DSH rc.2 and Node **24.22.1**, while upstream rc.4 declares Node `^24.22.3 || >=26.13.1`;
   the iOS NodeMobile is 24.22.1. Resolve that before treating iPhone as release-ready.

---

## 1. Exact baselines and source identities

| Component | Identity observed | Evidence |
|---|---|---|
| dsh-go `main` (audited tree) | `1476978dae1708bf97ce7c4e4b461b11deaa5e94`, 2026-12-22 21:32:34 +0800, “feat(hive): 接入 WebDSH 与官方 DSH Desktop，修复托管探测和 ACP 历史” | `git -C ibiyer-mobile rev-parse HEAD`; GitHub commit link below |
| dsh-go earlier metadata | `db668794916f8852d4c9555960cbd4a49a4ad49d` (blobless clone in `.tmp/reviews/dsh-go`; 2026-12-22 20:40:26 +0800) | GitHub compare API: `1476978` is 1 commit ahead, 62 files changed (52 modified, 10 added); none under `runtime/patches/**`, `runtime/build-runtime.sh`, `runtime/lib/rtbuild.py`. Patch evidence fetched at `db66879` was re-checked against the extracted tree. |
| Official upstream DSH | tag `dsh-v0.3.0-rc.4` → `22a53e17f6b4c38096bfa655da76c46f2f9887b3`; npm `@deepseek-ai/dsh@0.3.0-rc.4`, published 2026-12-17, integrity `sha512-oFCpk2UMNSwwVECCq7HIbOD7zwg7z9CXkaDKXhUd00AdsE7fG6WFd4P32AN+qmO+uwvloK5QqHMReu1823p37Q==`, 843 files, unpacked 10,885,572 B | `git ls-remote --tags https://github.com/deepseek-ai/deepseek-harness.git`; npm registry metadata for `@deepseek-ai/dsh` |
| Official rc.2 / rc.3 | rc.2 tag `3c8592f5417a5cb74e52832ac656260f3a3b58ee`; rc.3 tag `181d6850adc0aee018af2e4d66def7f42f23e3be` | same `git ls-remote`; npm publish times 2026-12-14 and 2026-12-16 |
| Upstream rc.4 Node engine | `"node": "^24.22.3 || >=26.13.1"` | Ibiyer root `package.json:9` (same package manifest copied from rc.4); npm manifest for `@deepseek-ai/dsh@0.3.0-rc.4` |
| Ibiyer fork local worktree | `C:/Users/zzj20/dsh030-merged`; branch `build/ibiyer-macos`, HEAD `be561049fcec1e1bf17083a1d60ca00b0185ca32`, 2026-12-22 16:23:58 +0800, “fix(desktop): approve darwin ffmpeg packages in generated runtime profile”; root `@deepseek-ai/dsh-root` version `0.3.0-rc.4`; packageManager `pnpm@11.28.5` | `git -C C:/Users/zzj20/dsh030-merged rev-parse HEAD`; `package.json:3` |
| Ibiyer remote | origin `https://github.com/PROGRAMNOL/ibiyer-harness.git`; `git ls-remote` shows `build/ibiyer-macos` = `be561049…` (so blob URLs at that SHA are citable). Remote `upgrade/dsh-0.3.0-rc.4` = `faab11e6…`, older than the local branch. | `git remote -v`, `git ls-remote` |
| Ibiyer history | shallow/grafted at `4ca52c435b2acd2885c8e4e68e818339138b6116`; the rc.4 import is snapshot commit `8e1e71731490b5f65aa6f9a04973db88aa2f9d8c` (2026-12-22 01:17 +0800, “升级 DSH 至 0.3.0-rc.4，移除 our-free-model，接入 continuous-mode”), parent `4ca52c43…`; 14,885 files changed | `.git/shallow`; `git show --stat 8e1e7173` |

**Provenance gap:** the Ibiyer repo contains no upstream commit ancestry and no upstream SHA recorded in the
rc.4 snapshot commit; “以 0.3.0-rc.4 上游快照为基线” is a commit-message claim. Treat the exact upstream
tag (`22a53e17…`) vs Ibiyer tree as an equivalence that still needs an automated diff/check. The root
manifest’s version, the `@oh-story/dsh` engines range and the delta-audit findings all confirm the tree is
rc.4-based, not rc.2.

### Ibiyer commits relevant to the first release

| Commit | Subject | What it means for the runtime |
|---|---|---|
| `bc6c0718` | fix(desktop): replace bundled manju workbench with Oh Story DSH | Adds `apps/desktop/vendor/ibiyer-plugins/oh-story` (`@oh-story/dsh@0.1.35`, 654 files changed with other bundled assets) |
| `936898aa` | fix(desktop): accept RongSun Seedream image URL results in Oh Story | `apps/desktop/vendor/ibiyer-plugins/oh-story/lib/drama/skills/short-drama-produce/scripts/provider_adapters.py:1835-1847`: accepts a single `data[0].url` for `openai-image` and routes it through `_download(...)`; upstream `b64_json` path remains below |
| `895bff24` | fix(desktop): retire market and WorkBuddy preview; pin Oh Story in sidebar | Desktop product/UI cut; not required for engine rebase |
| `b46bbb49` | feat(gateway): discover VIP overseas chat models without capability metadata | Adds endpoint-type fallback in `packages/llm/llm-pi-ai/src/discovery.ts:516-571` (`supported_endpoint_types` type at :117); **depends on the much larger pre-existing Ibiyer model-directory host delta** |
| `33003ef6` | 升级随包 ds-bot 至 0.4.15 并适配 DSH 0.3 | Desktop bundled plugin; out of runtime patch chain |
| `8e1e7173` | rc.4 snapshot + remove our-free-model + continuous-mode | The main rc.4 import; Ibiyer branding/gateway/model-catalog code carried inside the snapshot |

Order on `build/ibiyer-macos`: `4ca52c43` ← `8e1e7173` ← `33003ef6` ← `faab11e6` ← `bc6c0718` ←
`936898aa` ← `895bff24` ← `b46bbb49` ← CI commits ← `be561049`.

### `@oh-story/dsh 0.1.35` (first-release must-have)

- Ibiyer copy: `C:/Users/zzj20/dsh030-merged/apps/desktop/vendor/ibiyer-plugins/oh-story/package.json:2-3`:
  `"name": "@oh-story/dsh"`, `"version": "0.1.35"`;
  `:34-36` engines `node >=24.0.0`, `dsh >=0.3.0-rc.4 <0.3.1-0`.
- `apps/desktop/vendor/ibiyer-plugins/README.md:11` records the upstream npm tarball SHA-256
  `f14a4029befd80e5939cfbc21715e310b53d7cf0132bd5b111dde69da95161cf` and says only two files differ from the
  published package (sidebar `lib/client.js`, and the Seedream adapter). So the plugin is rc.4-only; it does
  not drag in an engine patch conflict by itself.

### dsh-go runtime constants in the audited tree

`runtime/build-runtime.sh:44-62`:

```
RUNTIME_REVISION=r17      # DSH 0.3.0-rc.2 and Node 24.22.3
DSH_VERSION=0.3.0-rc.2
NODE_VERSION=24.22.3
PNPM_VERSION=11.28.5
UBUNTU_VERSION=24.04.5
PYTHON_VERSION=3.12.15
SOURCE_DATE_EPOCH=1767225600
```

The Android engine is an Ubuntu 24.04.5 rootfs run through Termux proot on the phone; the build host is
x86_64 Linux (`runtime/build-runtime.sh:2-5,383-387`). iOS is different: same-process NodeMobile
(`docs/architecture.md:33,55,67`), with the runtime composed through `runtime/ohos/package` and
`--target ohos` (`tooling/ios/prepare-engine.sh:79,105`). Both Android and OHOS/iOS read the **same**
DSH patch pins currently.

---

## 2. The dsh-go runtime patch chain: shape, counts, semantics

### Pipeline

`runtime/build-runtime.sh` installs `@deepseek-ai/dsh@$DSH_VERSION` from npm into a prefix, applies
`runtime/patches` through `rtbuild.py patch-dsh --target android` (`:464-465`), stages the `dsh-go-bridge`
plugin, then assembles the ABI rootfs and manifest. `pins.json` is tied to the exact DSH version; the script
refuses an unpinned version. iOS does not call `build-runtime.sh`; its shared composition calls
`prepare-inputs.py --target ohos` then `compose-runtime.py --target ohos`
(`tooling/ios/prepare-engine.sh:79,105`), so `pins.json`’s `ohos` target is the iOS-relevant set too.

### Counts (computed from the extracted tree, `pins.json` schema 2 + `series`)

| Set | Selection rule | Patches | File-pin entries | Unique target files | Hunks |
|---|---|---:|---:|---:|---:|
| common (top-level `.diff`) | always | 99 | 195 entries before companion (shares files) | — | 734 |
| companion (`companion/*.diff`) | always, after common | 20 | — | — | 153 |
| platform (`ohos/*.diff`) | only `--target ohos` (OHOS **and iOS**) | 32 | — | — | 177 |
| **Android** (`targetSets.android`) | top-level + companion | **119** | **221** | **205** | **887** |
| **OHOS/iOS** (`targetSets.ohos`) | all three, `series` order | **151** | **257** | **220** | **1,064** |

- `runtime/patches/series` has 151 non-comment entries; all 151 `.diff` files and `pins.json` keys match
  one-to-one, no duplicates (`series:1-154` incl. comments; `pins.json` keys).
- Android targets 107 distinct npm packages, including 8 non-`@deepseek-ai` packages:
  `@earendil-works/pi-ai`, `brotli`, `@google/genai`, `rrule`, and four `@opentelemetry/*` packages.
- Chain size is 9.2 MB of diff text; `dsh-api-remotes.diff` alone is 5.46 MB (it patches the browser
  `client.js` bundle and its source map).
- `pins.json` contains only `0.3.0-rc.2` before/after SHA-256 entries (`TARGETS.md:5`). No rc.3/rc.4 data.

### Semantics that govern every rebase

- `series` is the only application order (top-level → companion → ohos/); directory decides target
  (`TARGETS.md:3`, `rtbuild.py:399-410`). `ohos/` is explicitly documented as “鸿蒙与 iOS 特化”
  (`TARGETS.md:3`); the `series:122` comment still says “HarmonyOS-only overlays”, which is stale for iOS.
- **No fuzz, any offset:** each hunk's old block (context + removed lines) must occur **exactly once** as an
  exact substring; then it is replaced (`rtbuild.py:371-379`). Hunk header line numbers are not used — that
  is why the rc.2 upgrade could carry huge offset changes in the same patch body.
- **Exact SHA-256 pin preflight before any write** (`rtbuild.py:448-477`): every pinned file's original hash
  must be the `before` value and the chain of patches must form a single ordered hash chain. After applying,
  the result must equal `after` (`:521-524`). “Already patched” inputs are accepted only when the hash is a
  later state in that same chain.
- **`--record` is a review tool, not a test pass.** With `--record`, pin checks are skipped and the observed
  before/after hashes are written; running it on a fork build accepts whatever bytes are there. `--record`
  also rewrites `pins["targetSets"]` from the series directory order (`rtbuild.py:539-547`). Use fresh
  pristine prefixes, one per target, exactly as `TARGETS.md:7` says.
- The JSONL session-deletion module is installed alongside its patch from `runtime/session-deletion/core.mjs`
  (`rtbuild.py:548-558`); its content is also part of the build target-report hash.
- The chain is **not** the whole port. Other version-bound pieces include the `dsh-go-bridge` plugin, Android’s
  native runtime/launcher, Flutter’s `slotSet` catalog (rc.1→rc.2 changed 151→152 slots and added
  `plugins.item.control`: `app/test/plugins/seams/slot_catalog_test.dart:9-10,73-77`), prune lists and
  generated modules (`runtime/provider-discovery/generate.py`, `runtime/session-deletion/generate.py`).

---

## 3. What the recent rc.1→rc.2 upgrade commit teaches (`a2fb8bf48`)

Commit: `a2fb8bf4857440ba1d730ca225f0d62fecc5adbc` (2026-12-15T18:37:20Z), parent
`99185ce486ff4355028d2a95a45f3be674660885`, 71 files changed, +11,207-line new lockfile. It is the best
precedent for what “bump DSH in dsh-go” really entails.

**Changed:**

- `runtime/build-runtime.sh`: only `RUNTIME_REVISION r16→r17` and `DSH_VERSION 0.3.0-rc.1→0.3.0-rc.2`
  (current values at `runtime/build-runtime.sh:44-45`); the new
  `runtime/locks/dsh-0.3.0-rc.2/{package.json,package-lock.json}` was added.
- **Exactly two patch files changed content:** `runtime/patches/dsh-app-boot.diff` (+3/−3) and
  `runtime/patches/ohos/dsh-app-boot.diff` (+2/−2). Only those two needed semantic re-authoring.
  The rc.2 version of the common patch (`runtime/patches/dsh-app-boot.diff:108-121`) now patches
  `dropRetiredBundles(dir, migrateCuaBundle(dir, manifest, () => resolveBundleDir(binName,
  "@deepseek-ai/dsh-web-app", installAnchor, dir)))` and adds `bundle !== retired` to the readOnly filter;
  the hunk header jumped from `@@ -9601…` to `@@ -3037…` without mattering because matching is substring
  based. `ohos/dsh-app-boot.diff` got the matching update around its `recoverProfile` hunk.
- `runtime/lib/rtbuild.py` prune policy changed: `ANDROID_DESKTOP_PACKAGES` no longer drops
  `@deepseek-ai/dsh-cua` (only `dsh-cua-animations/macos/mcp/windows`) because `dsh-web-app`’s
  `cua.patch.yml` mounts its runtime group on every platform; `dsh-cua/lib/runtime-group.js` must stay
  (`rtbuild.py:889-899`; test `test_runtime_layers.py` updated accordingly). This is an upstream structure
  change that a pure patch re-record would not surface.
- Version-labelled tests/docs/app seams were bumped: `app/ios/Runner/EngineRuntime.swift`,
  `app/ohos/.../RuntimeCore.ets`, `ProfilePatchMigration.kt` comments/semantics, Dart slot catalog
  (`slot_catalog.dart` + fixture; see `app/test/plugins/seams/slot_catalog_test.dart:9-10,73-77`), plugin
  compatibility tests, media tests, `runtime/provider-discovery/generate.py` and
  `runtime/session-deletion/generate.py` (`DSH_VERSION` constants), docs/notices (mostly mechanical).
- `runtime/patches/pins.json` was re-keyed from `0.3.0-rc.1` to `0.3.0-rc.2` for all 151 patches (the
  diff is 181 changed lines: the version label per patch plus hashes only for files whose bytes changed).

**Lessons for the rc.4 port:**

1. Most patch bodies survive a release unchanged; the rare semantic conflicts cluster in engine seams
   (`dsh-app-boot` profile bundle loading, runtime pruning lists) and must be reviewed by a human. Do not
   assume every patch needs rewriting.
2. Hunk line-number shifts are irrelevant; **context changes and exact hash pins are everything**.
3. A version bump is a full-tree re-record + lock + test/fixture pass, not a version string edit. `--record`
   must be run on fresh clean prefixes for both targets.
4. Prune lists, generated scripts, slot catalogs and compatibility assertions are hidden coupling; a green
   `patch-dsh` run alone is not a successful upgrade.
5. rc.1→rc.2 was mostly an official-upstream-only move. Ibiyer adds a second dimension: fork-modified bytes
   in pinned files, which is why rc.4 is much larger than the rc.2 precedent.

---

## 4. rc.4 conflict assessment

### 4.1 Method and limits

- **Probe A (Ibiyer-local hunk probe):** Read all 151 `.diff` files from the extracted dsh-go tree, parsed them
  with the same structure as `rtbuild.py`, mapped each `node_modules/...` target to Ibiyer’s built artifacts
  (`packages/*/*/lib`, `apps/cli/lib`, and pnpm-resolved third-party packages under
  `node_modules/.pnpm`), and applied the complete Android and OHOS file hunk chains **in memory** with the
  same `data.count(old) == 1` rule. No `before/after` pin hashes were tested; no files were written.
  The only Android target not resolvable was `node_modules/@deepseek-ai/dsh-mcp-client/lib/phone-runs.js`,
  which the patch creates (`/dev/null`).
- **Probe B (official rc.4 spot check):** For the 15 `@deepseek-ai` packages implicated by Probe A’s failures,
  downloaded the official `@deepseek-ai/<pkg>@0.3.0-rc.2` and `@0.3.0-rc.4` npm tarballs into memory, checked
  the npm SHA-512 integrity, and tested the failing patches’ hunks against pristine official rc.4 files.
  This distinguishes “upstream rc.4 changed the bytes” from “Ibiyer fork changed the bytes”.
  It covers the implicated packages only, not a full clean-npm rc.4 chain record.

### 4.2 Confirmed upstream rc.4 breaks (official npm; minimum known)

| Patch | Target | First conflict on pristine official rc.4 | Upstream evidence | Impact |
|---|---|---|---|---|
| `dsh-api-remotes.diff` | `node_modules/@deepseek-ai/dsh-api-remotes/lib/client.js` (and `.map`) | hunk 1 → 0 matches | rc.2→rc.4 changed `lib/client.js` and `.map`; package unpacked size 2,813,140→2,827,739 B | **P0/VIP:** carries discovery headers, skills/change forwarding and default-save receipts (`dsh-api-remotes.diff:1-3`); needed for VIP model directory and model defaults |
| `companion/dsh-tool-bash.diff` | `node_modules/@deepseek-ai/dsh-tool-bash/lib/index.js` | hunk 2 of 3 → 0 matches | rc.2→rc.4 changed `lib/index.js`; unpacked size 241,554→242,713 B | **P0 companion:** adds native producer identity for trusted companion outcomes (`companion/dsh-tool-bash.diff:1`) |
| `pi-ai.diff` | `node_modules/@earendil-works/pi-ai/dist/api/anthropic-messages.js` | **hunk 1 → mismatch** (lead's clean-install record run) | Fresh official rc.4 install resolves `@earendil-works/pi-ai@1.11.0`; rc.4 has `import Anthropic from "@anthropic-ai/sdk";` while the patch expects the old `import Anthropic, {} ...` import form. dsh-go's rc.2 lock had `1.10.0` (`runtime/locks/dsh-0.3.0-rc.2/package-lock.json:7269`) | **P0 transport:** 29 hunks / 7 files of pi-ai fixes written against 1.10.0; all need re-vetting against 1.11.0 |

**Empirical clean-install update (reported by the lead; not re-run by this subagent):** after installing
pristine official npm `@deepseek-ai/dsh@0.3.0-rc.4` in WSL (Node 24 environment; `node_modules/@earendil-works/pi-ai`
resolved to `1.11.0`), `python3 -I runtime/lib/rtbuild.py patch-dsh --record --target android` ran on a fresh
hardlink copy, passed the patches before it and **stopped at `pi-ai.diff` hunk 1** because of the changed
`@anthropic-ai/sdk` import. This is more authoritative than my package spot check for the chain's stopping
point and supersedes any reading of “only two upstream conflicts”. The rest of the official rc.4 conflict
list is pending the lead's rc.2-patched→rc.4 3-way merge.

Within the 15-package spot-check:

- `@deepseek-ai/dsh-client-ui-settings-general` `lib/client.js` also changed rc.2→rc.4, but
  `dsh-client-ui-settings-general.diff` hunk 1 still matches official rc.4 (non-breaking upstream change).
- Every other checked package’s target files are byte-identical between official rc.2 and rc.4
  (`dsh-plugin-manager`, `dsh-client-ui-conversation`, `dsh-api-session-controller`, `dsh-config-editor`,
  `dsh-llm-pi-ai`, `dsh-llm`, `dsh-api-settings-controller`, `dsh-client-ui-input-trigger`,
  `dsh-client-ui-agent-preset`, `dsh-client-ui-settings-web-search`, `dsh-client-ui-chat`,
  `dsh-client-ui-sidebar-documentpreview`; `dsh-tool-bash` handled above).
- Caveat: `companion/*` patches that are overlays over a common patch were tested in isolation on official
  rc.4 only for the packages above; `companion/dsh-llm-pi-ai` is expected to fail an unpatched base and is
  not an upstream conflict. A full clean-npm rc.4 record run is still required to enumerate any additional
  upstream conflicts outside these 15 packages.
- **The `@earendil-works/pi-ai` external dependency is outside that 15-package spot check.** Its failure is
  caused by dependency re-resolution (rc.2 lock 1.10.0 → fresh rc.4 install 1.11.0) and is the first blocker
  in the actual clean-install run. Third-party dependency inputs must be pinned from rc.4's resolved tree,
  not inherited from the rc.2 lock.

### 4.3 Probe A — patches that fail on Ibiyer rc.4 build artifacts

Android run: **102/119 pass, 17 fail** (15 top-level common + 2 companion); 16 distinct target files.
OHOS/iOS run: **130/151 pass, 21 fail** (15 common + 2 companion + 4 ohos); 18 distinct target files.
The first blocking hunk (1-based within that file) is shown; “official rc.4” column says whether Probe B
passed that same patch on pristine official artifacts.

| # | Patch | First blocking target : hunk | Patch size | Official rc.4 result | Feature / likely cause |
|---:|---|---|---:|---|---|
| 1 | `dsh-plugin-manager.diff` | `.../dsh-plugin-manager/lib/index.js` hunk 20 | 50 hunks / 2 files | passes | plugin inventory/metadata/UTF-8/lock fixes. Ibiyer inserts an `excludedBundles` guard before the patched `for (const name of names)` context (observed in local build vs rc.4) → conflict is Ibiyer delta |
| 2 | `pi-ai.diff` | `node_modules/@earendil-works/pi-ai/dist/api/anthropic-messages.js` hunk 5 in Probe A; **hunk 1 on official rc.4** (lead's clean install) | 29 hunks / 7 files | **fails** (lead's clean install; §4.2) | dsh-go lock has `@earendil-works/pi-ai@1.10.0` (`runtime/locks/dsh-0.3.0-rc.2/package-lock.json:7269`); fresh official rc.4 resolves **1.11.0**; Ibiyer pnpm has **1.9.0 + pnpm patch** (`pnpm-lock.yaml:17,26347`; `patches/@earendil-works__pi-ai@1.9.0.patch`). Patch header says fixes are for 1.10.0; three pi-ai versions are in play |
| 3 | `dsh-client-ui-conversation.diff` | `.../dsh-client-ui-conversation/lib/client.js` hunk 1 | 5 / 2 | passes | P0 mobile: Lexical plain-Enter newline (`web-composer-mobile-newline`). Official matches; local Ibiyer artifact diverges → isolate the Ibiyer/build delta |
| 4 | `dsh-api-session-controller.diff` | `.../dsh-api-session-controller/lib/index.js` hunk 5 | 36 / 14 | passes | session model selection/defaults, Direct create, titles. Ibiyer adds model-catalog/gateway logic in this package (`src/catalog.ts` delta confirmed by delta-audit) → VIP overlap |
| 5 | `dsh-config-editor.diff` | `.../dsh-config-editor/lib/index.js` hunk 5 | 12 / 2 | passes | config authorizer/lock fixes. Local Ibiyer build adds a `signal` cancellation parameter through `edit`/`replaceConfig`/`exclusive` (observed against official diff) → Ibiyer delta |
| 6 | `dsh-llm-pi-ai.diff` | `.../dsh-llm-pi-ai/lib/index.js` hunk 15 | 29 / 10 | passes | provider discovery/usage-evidence fixes; Ibiyer includes `modelDirectoryURL`/client-directory schema and many discovery changes (327 diff lines local vs official in `lib/index.js`) → **VIP host delta** |
| 7 | `dsh-llm.diff` | `.../dsh-llm/lib/index.js` hunk 5 | 34 / 13 | passes | discovery headers, reasoning minimum metadata; Ibiyer changes `llm` types/source (delta-audit) → VIP overlap |
| 8 | `dsh-api-remotes.diff` | `.../dsh-api-remotes/lib/client.js` hunk 1 | 8 / 6 | **fails** | upstream rc.4 change **plus** Ibiyer delta; P0/VIP discovery headers + default-save receipts |
| 9 | `dsh-api-settings-controller.diff` | `.../dsh-api-settings-controller/lib/typert.host.js` hunk 1 | 27 / 12 | passes | preserves reasoning minimum / defaults / startup selection; Ibiyer settings-controller metadata+credentials delta → VIP overlap |
| 10 | `dsh-client-ui-input-trigger.diff` | `.../dsh-client-ui-input-trigger/lib/client.js` hunk 1 | 2 / 2 | passes | retry failed candidate sources; local UI artifact diverges from official rc.4 |
| 11 | `dsh-client-ui-agent-preset.diff` | `.../dsh-client-ui-agent-preset/lib/client.js` hunk 1 | 2 / 2 | passes | preset save freshness; local artifact diverges |
| 12 | `dsh-client-ui-settings-web-search.diff` | `.../dsh-client-ui-settings-web-search/lib/client.js` hunk 1 | 2 / 2 | passes | key-write acknowledgement; local artifact diverges |
| 13 | `dsh-client-ui-chat.diff` | `.../dsh-client-ui-chat/lib/client.js` hunk 1 | 13 / 4 | passes | empty-reply tail/status; local artifact diverges |
| 14 | `dsh-client-ui-settings-general.diff` | `.../dsh-client-ui-settings-general/lib/client.js` hunk 1 | 1 / 1 | passes (upstream changed, context survives) | **P0 mobile:** narrow-WebView container-query compatibility (`settings-media-compat.test.mjs`); Ibiyer local diverges |
| 15 | `dsh-client-ui-sidebar-documentpreview.diff` | `.../dsh-client-ui-sidebar-documentpreview/lib/client.pdf.js` hunk 1 | 3 / 2 | passes | **P0 mobile:** PDF worker `Promise.try` / `Uint8Array.toHex` shims (`pdf-worker-compat.test.mjs`); Ibiyer local diverges |
| 16 | `companion/dsh-tool-bash.diff` | `.../dsh-tool-bash/lib/index.js` hunk 2 | 3 / 1 | **fails** | confirmed upstream conflict; P0 companion producer identity |
| 17 | `companion/dsh-llm-pi-ai.diff` | `.../dsh-llm-pi-ai/lib/index.js` hunk 2 | 14 / 1 | overlay (needs common) | cascade: common `dsh-llm-pi-ai.diff` blocked first; companion image/streaming evidence patch. Resolve together with #6 |

OHOS/iOS-only first failures from the same Probe A (not in Android):

| Patch | First blocking target : hunk | Notes |
|---|---|---|
| `ohos/node-addon-system.diff` | `node_modules/@deepseek-ai/node-addon-system/lib/flock.js` (file absent) | platform-specific addon package is not in the workspace; **not** evidence of a real conflict — verify in the OHOS/iOS input tree |
| `ohos/dsh-tool-bash.diff` | `.../dsh-tool-bash/lib/index.js` hunk 1 | cascade after `companion/dsh-tool-bash.diff` blocked; re-check after fixing #16 |
| `ohos/dsh.diff` | `node_modules/@deepseek-ai/dsh/lib/profile-boot-CNviJeja.js` (file absent) | Ibiyer local build has `apps/cli/lib/profile-boot-BGFSSnZz.js`; hashed chunk names differ from the official/npm build. Real issue only for OHOS/iOS and shows why re-recording for fork builds is brittle |
| `ohos/dsh-plugin-manager.diff` | `.../dsh-plugin-manager/lib/index.js` hunk 12 | cascade after common `dsh-plugin-manager.diff` blocked; re-check after #1 |

### 4.4 Pin-hash consequence (larger than the hunk-failure count)

Probe A only tested hunk context. Real `rtbuild.py` first checks SHA-256 pins. Ibiyer’s artifacts differ from
official rc.4 in many pinned files; per-package equality of pinned target files that were in the failing-patch
set (official rc.4 bytes vs Ibiyer local build):

| Package | equal / total target files | Package | equal / total target files |
|---|---:|---|---:|
| `@deepseek-ai/dsh-plugin-manager` | 1 / 2 | `@deepseek-ai/dsh-api-settings-controller` | 1 / 12 |
| `@deepseek-ai/dsh-client-ui-conversation` | 1 / 2 | `@deepseek-ai/dsh-client-ui-input-trigger` | 1 / 2 |
| `@deepseek-ai/dsh-api-session-controller` | 0 / 14 | `@deepseek-ai/dsh-client-ui-agent-preset` | 1 / 2 |
| `@deepseek-ai/dsh-config-editor` | 0 / 2 | `@deepseek-ai/dsh-client-ui-settings-web-search` | 1 / 2 |
| `@deepseek-ai/dsh-llm-pi-ai` | 0 / 10 | `@deepseek-ai/dsh-client-ui-chat` | 1 / 4 |
| `@deepseek-ai/dsh-llm` | 2 / 13 | `@deepseek-ai/dsh-client-ui-settings-general` | 0 / 1 |
| `@deepseek-ai/dsh-api-remotes` | 4 / 6 | `@deepseek-ai/dsh-client-ui-sidebar-documentpreview` | 1 / 2 |
| `@deepseek-ai/dsh-tool-bash` | 1 / 1 | | |

These counts include `.d.ts`, `.map` and `src/*.ts` entries that are part of the pin set. Even where a hunk
still applies, a changed `before` hash makes normal `patch-dsh` exit before any write. Examples already
confirmed as real Ibiyer source deltas:

- `packages/llm/llm-pi-ai/src/discovery.ts` (VIP) is one of the 10 pinned files of `dsh-llm-pi-ai.diff`
  (`pins.json` → `dsh-llm-pi-ai.diff`); its `lib/index.js`, `.map`s, `src/*.ts` all differ from official rc.4.
- `packages/llm/llm/src/types.ts` / `index.ts` and `packages/api/settings-controller/src/*` and
  `packages/api/session-controller/src/*` are pinned by their diffs and are changed by Ibiyer’s gateway work.
- The Ibiyer lock uses older/different third-party versions in places (`pi-ai 1.9.0` vs dsh-go rc.2 lock’s
  1.10.0 and fresh official rc.4’s 1.11.0); the blend is not simply “official rc.4 packages plus a few files”.

### 4.5 Why Ibiyer artifacts fail where official rc.4 passes

This is not merely build noise. Direct official-vs-Ibiyer comparisons showed actual feature code:

- `dsh-config-editor/lib/index.js`: Ibiyer `edit(entry, change, signal)`, `replaceConfig(..., signal)`,
  aborted checks before atomic writes;
- `dsh-plugin-manager/lib/index.js`: Ibiyer `excludedBundles` checks in bundle listing and selection;
- `dsh-api-session-controller/lib/index.js`: Ibiyer adds `buildModelCatalog(ctx, defaultSelection, providerIds)`
  and related catalog/session types;
- `dsh-llm-pi-ai/lib/index.js`: Ibiyer adds `modelDirectoryURL`, `modelDirectoryVersion`, directory-owned model
  resolution, `recommended`, `supportsTools`, default reasoning, etc.

Combine this with the delta audit’s finding that VIP is a multi-package host feature. **Treating the fork as
only `b46bbb49` + Oh Story + Seedream would be wrong.**

---

## 5. Recommended minimal strategy

### 5.1 Alternatives ruled out

| Option | Verdict | Reason |
|---|---|---|
| Stay rc.2, add VIP/Oh Story/Seedream as plugins | **No-go** | `@oh-story/dsh@0.1.35` hard-requires rc.4; VIP needs host package changes, not just config |
| Big-bang: record the 151-patch chain on the whole Ibiyer fork build | **Not first choice** | 17 Android / 21 OHOS hunk failures incl. P0 mobile fixes; pins re-recorded over unreviewed fork bytes; hash chunk filenames and dependency skew make it fragile; loses clean separation for future upstream bumps |
| Full source rebase of all 151 dsh-go patches onto Ibiyer source | **Too large for first version** | 1,064 hunks over 220 files incl. 5.46 MB browser bundle; most patches work unchanged on official npm artifacts. Only overlapping patches need source-level care |
| **Two-layer hybrid (L1 official rc.4 mobile base + L2 narrow Ibiyer overlay)** | **Recommended** | Proves mobile plumbing independently; keeps generic chain re-recordable; isolates Ibiyer feature work to the packages it actually needs |

### 5.2 Layer model and fork boundaries

**L1 — generic upstream mobile base**

- Target is the official npm `@deepseek-ai/dsh@0.3.0-rc.4` installation (not Ibiyer output): new lockfile via
  the same pinned `npm install/ci` flow, `DSH_VERSION=0.3.0-rc.4`, new `RUNTIME_REVISION` (e.g. r18) and
  matching `runtime/ohos/package/composition.json` for OHOS/iOS later.
- Re-run `patch-dsh --record` on fresh clean prefixes for `--target android` and `--target ohos`; review the
  pins diff like commit `a2fb8bf48` did. Update `build-runtime.sh`, prune lists, provider-discovery and
  session-deletion version constants, tests/fixtures, slot catalogs, docs.
- Resolve the known upstream conflicts first — `pi-ai.diff` (dependency now resolves pi-ai 1.11.0; re-vet
  its 29 hunks), `dsh-api-remotes.diff`, `companion/dsh-tool-bash.diff` and the dependent
  `ohos/dsh-tool-bash.diff` — then let the fresh full record / 3-way merge enumerate anything else. The
  lead's clean-install run stops at `pi-ai.diff`, so later patches remain unverified by a real record run.
- This L1 branch is the control spike target: it should boot, patch, guard and build an APK before any
  Ibiyer code is mixed in.

**L2 — Ibiyer first-version overlay (separate ownership)**

- Keep Ibiyer changes out of the generic `runtime/patches/` version pins. Recommended shape: a separate
  overlay directory/manifest (e.g. `runtime/overlays/ibiyer/…`, applied by its own deterministic applier or
  post-build install) with its own hashes. Do not add the Ibiyer overlay into `series` or share rc.4 pins
  with upstream-only changes; an upstream bump must not inherit Ibiyer edits implicitly. If extending
  `rtbuild.py`, add an explicit fourth “ibiyer” phase rather than hiding entries in the existing target
  sets.
- **Minimum required overlay for rc.4 first version** (from delta-audit task-2; verify against its note):
  1. **VIP gateway/model-directory host delta** in `packages/llm/llm-pi-ai`,
     `packages/llm/llm`, `packages/api/settings-controller`, `packages/api/session-controller`, plus the
     client model UI (`client/ui-settings-models`, `client/ui-model-selection`, optional picker shell in
     `ui-chat`/`ui-conversation`). For phone release, prefer replacing the desktop React gateway settings
     flow with a native/simpler VIP connect flow that calls the same host discovery and writes the three
     provider profiles; then most desktop-only UI files can stay out of the overlay. The host
     `llm-pi-ai`/`llm`/session-controller metadata delta is still required.
  2. **Credential provider gap:** Ibiyer’s new `credentials-keyring` uses `@napi-rs/keyring` (desktop);
     Android PRoot/iOS NodeMobile need their own secure storage provider or a changed connect flow.
     Do not ship the desktop module.
  3. **`@oh-story/dsh@0.1.35`** as a trusted plugin asset (Ibiyer vendor copy is the published npm tarball
     with two local files: sidebar pin, Seedream fix). No engine patch rebase needed; needs rc.4 host and
     `engines.dsh` acceptance. It brings large Python/ffmpeg-oriented skill content — assess payload size,
     license, Node/Python availability on phone (delta-audit).
  4. **Seedream URL result fix** in the Oh Story plugin’s
     `lib/drama/skills/short-drama-produce/scripts/provider_adapters.py:1835-1847`; keep upstream
     `b64_json` path. Independent of engine fork deltas.
- **Conflict handling inside L2:** for the overlapping packages (rows #1–#9, #14–#17 above), port the dsh-go
  mobile hunks onto Ibiyer’s source/types at source level (3-way merge), rebuild that package, tests from
  the patch headers, then re-record/accept the overlay’s bytes only after diff review. Do not simply run
  `--record` on the fork’s output. Prefer porting exact dsh-go hunks for P0 mobile behavior and validate
  with the named tests. For packages Ibiyer did not change, keep L1 compiled-npm patches untouched.
- **Do not drag into the runtime overlay unless required:** Ibiyer branding, market/WorkBuddy retirement,
  ds-bot 0.4.15, continuous-mode, desktop ffmpeg approvals — those are product/desktop concerns and cost
  patch surface without helping Android/iOS engine boot.
- **Two-tier acceptance:** any L2 package swap invalidates the L1 “all pins green” property. After building
  the blend, run the normal (non-`--record`) patcher on a fresh prefix and require exact pin success — if
  using L1 patches on Ibiyer-built files, the pins for those files must be the reviewed Ibiyer hashes, kept
  in the overlay manifest rather than silently overwriting generic rc.4 pins.

### 5.3 Rough effort signal (not a commitment)

- L1 official rc.4 control + lock + pins + tests: small-to-medium, mostly mechanical, precedent rc.1→rc.2.
- L2 VIP host overlay: the bulk of the work and risk; multi-package source port, credential redesign,
  rebuild/integration, device tests. Do not schedule it as a “copy a few diffs” task.
- Oh Story + Seedream: medium mostly for phone-native dependencies/size/licensing; low engine conflict risk.
- iPhone: separate gate after Android; needs NodeMobile rc.4-compatible Node version and macOS/Xcode/CoreDevice work.

---

## 6. Concrete first Android build spike

Not executed here. Run on x86_64 Linux (an ext4 WSL2 distro is fine); the build script rejects non-x86_64
for `test-host.sh`/bwrap. Use a **copy/branch**, never the shared audited tree.

### 6.0 Baseline / toolchain control (current rc.2 main)

Purpose: prove the Android rootfs pipeline end-to-end before mixing rc.4 or Ibiyer code.

```bash
# On Linux (path below is an example; the repo root contains runtime/ and tooling/)
cd ~/work/dsh-go-mobile

git rev-parse HEAD          # expect 1476978dae1708bf97ce7c4e4b461b11deaa5e94 for this audit
sed -n '44,46p' runtime/build-runtime.sh   # expect r17 / 0.3.0-rc.2 / 24.22.3

# Static pin/patch unit tests (CI runs test_patch_dsh.py in ci.yml:551)
python3 -I runtime/tests/test_patch_dsh.py
python3 -I runtime/tests/test_runtime_layers.py
python3 -I runtime/tests/test_android_recipe.py

# x86_64 rootfs first: host-testable with bwrap; build-runtime.sh header recommends x86_64 first
command -v bwrap xz curl sha256sum python3 tar   # required by test-host.sh / build script
bash runtime/build-runtime.sh x86_64
bash runtime/test-host.sh
bash runtime/tests/run-guard-tests.sh runtime/.work/x86_64/dsh-prefix

# arm64 phone rootfs + APK. No companion pack & no star prompt for a bare spike.
bash runtime/build-runtime.sh arm64-v8a
tooling/build-apk.sh --release -f arm64 --no-companion --no-star --keep-daemon
adb install -r app/build/app/outputs/flutter-apk/app-arm64-release.apk
```

Notes:

- `build-runtime.sh` outputs go to `runtime/out/<abi>/...`; `RUNTIME_OUT=/path` stages them elsewhere.
  `build-apk.sh` checks the per-flavour bundle before release builds (`tooling/check_runtime_bundle.py`,
  called at `tooling/build-apk.sh:174-176`); `--debug` does **not** bundle/exercise the runtime.
- `tooling/build-apk.sh:7-20,167-176,185-195`: default is release arm64; `--no-companion` avoids needing
  `~/keys/dsh-go/companion-pack-whale-girl.zip`; local release without `key.properties` falls back to debug
  signing (`app/android/app/build.gradle.kts:218-222`). Flutter/JDK/Android SDK must be on PATH (or
  gitignored `tooling/env.sh`).
- CI equivalents: `release-apk.yml:129,141` and `.github/workflows/ci.yml:497,551,575-576`.

### 6.1 L1 rc.4 official control spike (after the mechanical rc.4 bump)

Do this before any Ibiyer overlay is present, on a clean branch where the lockfile/pins are being
re-recorded from official rc.4 packages.

```bash
V=0.3.0-rc.4

# One-time rootfs build with an updated DSH_VERSION/lock: it installs the prefix and stops at the
# missing pins (expected). The freshly installed prefix is the clean input for recording.
bash runtime/build-runtime.sh x86_64     # generates runtime/locks/dsh-$V/package-lock.json first

# Fresh, independent prefixes are mandatory: one for Android, one for OHOS/iOS (TARGETS.md:7).
# (Check the prefix paths from runtime/.work or create via the ci.yml:491-497 recipe.)
python3 -I runtime/lib/rtbuild.py patch-dsh --prefix "$ANDROID_PREFIX" \
  --dsh-version "$V" --target android --record \
  --out runtime/.work/rc4-applied-android.json \
  --target-report runtime/.work/rc4-target-android.json
python3 -I runtime/lib/rtbuild.py patch-dsh --prefix "$OHOS_PREFIX" \
  --dsh-version "$V" --target ohos --record \
  --out runtime/.work/rc4-applied-ohos.json \
  --target-report runtime/.work/rc4-target-ohos.json

# Review the pins diff. Then prove normal (strict hash) application on fresh again:
python3 -I runtime/lib/rtbuild.py patch-dsh --prefix "$FRESH_ANDROID_PREFIX" \
  --dsh-version "$V" --target android
python3 -I runtime/lib/rtbuild.py patch-dsh --prefix "$FRESH_OHOS_PREFIX" \
  --dsh-version "$V" --target ohos

# Back to the normal build/test spine:
bash runtime/build-runtime.sh x86_64
bash runtime/test-host.sh
bash runtime/tests/run-guard-tests.sh runtime/.work/x86_64/dsh-prefix
bash runtime/tests/run-native-tests.sh runtime/.work/x86_64/dsh-prefix
bash runtime/build-runtime.sh arm64-v8a
tooling/build-apk.sh --release -f arm64 --no-companion --no-star --keep-daemon
```

The build script itself creates a lock when none exists (`runtime/build-runtime.sh:300-328`); a throwaway
clean npm prefix recipe is in `.github/workflows/ci.yml:491-497` (replace `version` with rc.4). Do not
record from a prefix that contains Ibiyer files.

### 6.2 L2 Ibiyer overlay spike (after L1 is green)

```bash
# Apply the separate Ibiyer overlay, then rebuild the affected packages / stage the overlay.
# Exact overlay commands belong to the L2 implementation; they were not written or run in this audit.

# Re-run the same gates; any failing patch now points at an Ibiyer-overlap conflict.
bash runtime/build-runtime.sh x86_64
bash runtime/test-host.sh
bash runtime/tests/run-guard-tests.sh runtime/.work/x86_64/dsh-prefix
bash runtime/tests/run-native-tests.sh runtime/.work/x86_64/dsh-prefix
bash runtime/build-runtime.sh arm64-v8a
tooling/build-apk.sh --release -f arm64 --no-companion --no-star --keep-daemon
adb install -r app/build/app/outputs/flutter-apk/app-arm64-release.apk
```

### 6.3 Targeted tests tied to the conflict rows

Run with the CI environment (`DSH_PREFIX`, `DSH_TEST_PREFIX`, companion harness vars, etc. from
`.github/workflows/ci.yml:518-550`). The full unit command is `node --test runtime/tests/*.test.mjs
app/tool/engine_auth/*.test.mjs` (`ci.yml:542-544`). Minimum targeted set for the conflicts above:

- mobile/WebView: `runtime/tests/web-composer-mobile-newline.test.mjs`,
  `runtime/tests/settings-media-compat.test.mjs`, `runtime/tests/pdf-worker-compat.test.mjs`;
- VIP/discovery/defaults: `provider-discovery-headers.test.mjs`, `piai-anthropic-thinking.test.mjs`,
  `model-defaults.test.mjs`, `skill-catalog-remote-change.test.mjs`, `piai-usage-evidence.test.mjs`,
  `piai-developer-tools.test.mjs`;
- companion bridge: `companion-tools-runtime.test.mjs`, `companion-piai-runtime.test.mjs`;
- other conflict-patch tests: `plugin-bundle-membership.test.mjs`, `config-editor-async-change.test.mjs`,
  `direct-session-create.test.mjs`, `input-trigger-source-recovery.test.mjs`,
  `web-preset-save-freshness.test.mjs`, `web-search-key-write-result.test.mjs`,
  `web-empty-reply-notice.test.mjs`, `piai-google-store.test.mjs`,
  `piai-mistral-openai-store.test.mjs`, `piai-dashscope-system-role.test.mjs`,
  `piai-context-overflow.test.mjs`, `piai-partial-openai-usage.test.mjs`;
- if pi-ai stays at 1.9.0: expect `pi-ai.diff` tests to fail their preconditions; decide whether to move
  dsh-go’s 1.10.0 fixes or Ibiyer’s 1.9.0 Gemini-thought-signature pnpm patch forward. They overlap in
  purpose (both add Google `extra_content`/thought-signature replay in different pi-ai versions).

### 6.4 On-device acceptance (first release, PC off)

With the phone’s engine fully local (proot/direct/tawcroot on Android; NodeMobile on iPhone later), PC
powered off / airplane mode on:

1. App releases/installs and launches a local runtime without a desktop/remote host; no dependency on the
   Ibiyer desktop app or its Electron keyring process.
2. A configured model responds to a chat turn from the phone-local engine.
3. VIP gateway flow completes on the phone; VIP overseas models appear in the selector (declared metadata
   present: recommended/supportsTools/reasoning as required) and a test turn succeeds. If the flow requires
   the desktop gateway UI / system keyring, acceptance fails.
4. Oh Story 0.1.35 appears in the DSH Web client sidebar, pinned entry opens, `/short-drama` starts; plugin
   manager accepts its `engines.dsh` range.
5. A RongSun Seedream image generation through Oh Story whose API returns a single result `url` renders the
   image (and the upstream `b64_json` path still works).
6. `runtime/test-host.sh`, route-guard/native tests and targeted unit tests all green on the same build
   identified in the APK manifest.

---

## 7. Unknowns, risks, no-go signals

### Unknowns / unverified hypotheses (explicit)

- **Full clean official rc.4 conflict set is not yet enumerated.** Probe B covered only the 15 packages
  implicated by Probe A. The lead's empirical clean-install run got as far as `pi-ai.diff` hunk 1 and
  stopped; their rc.2-patched→rc.4 3-way merge was still in progress at the time this note was finalised.
  I did not run any install/record myself; the pi-ai result is reported second-hand in §4.2.
- **Exact upstream equivalence of Ibiyer’s rc.4 snapshot** is a commit-message claim; no upstream SHA in
  git history (`8e1e7173` is a standalone snapshot, repo is shallow). Need a mechanical diff against
  upstream tag `22a53e17…`.
- **Which local mismatches are deliberate Ibiyer source deltas vs rebuild output drift** is not fully
  isolated for the client UI packages (#3, #10–#15), but for core packages (`dsh-llm-pi-ai`, `dsh-llm`,
  `dsh-api-session-controller`, `dsh-config-editor`, `dsh-plugin-manager`, `dsh-api-remotes`, settings-controller)
  the code differences were observed directly and are not mere formatting.
- **NodeMobile 24.22.3 availability/validation** for rc.4’s `^24.22.3 || >=26.13.1` engine constraint:
  current iOS pins 24.22.1. Hypothesis: a newer NodeMobile build is required; verify upstream releases and
  Foundation/JS compatibility before scheduling iPhone work.
- **Phone credential storage equivalence** to `@napi-rs/keyring` / Ibiyer gateway connect is unknown; it is
  a product-affecting gap for VIP on mobile.
- **Hashed chunk names**: `profile-boot-CNviJeja.js` (official rc.2 transform target) vs Ibiyer local
  `profile-boot-BGFSSnZz.js`; `shared-DQyaYz78.js` currently matches locally. Any fork rebuild can rename
  chunks, so any patch path containing a hash must be re-derived from the actual build manifest.
- **Ibiyer build reproduceability**: whether rebuilding the affected Ibiyer packages produces artifacts
  stable enough to pin; if not, pin source-tree hashes + build recipe instead of raw lib bytes.
- Exact upstream rc.4 change that broke `dsh-api-remotes.diff` / `companion/dsh-tool-bash.diff` was not
  semantically reviewed beyond hash/byte evidence; the patch headers’ purposes are from comments.
- Build/test commands in §6 are the repo’s documented/CI commands but were **not executed** in this audit;
  WSL2/Android toolchain/network availability on this machine is unverified.
- Ibiyer licenses/third-party payload size on phones (Oh Story, NodeMobile, Python/ffmpeg for skills) are
  delta-audit/open items.

### Risks to manage

- `--record` turning a fork blend into “vetted” pins without semantic review; review every patch whose
  context/hash changed. `pins.json` hash-chain preflight will otherwise fail en masse on the fork tree.
- Hidden semantic conflicts on patches whose hunks still apply (pin-only differences); run the dedicated
  tests after L2.
- Dependency skew: three `@earendil-works/pi-ai` versions are in play — Ibiyer pnpm lock 1.9.0 + pnpm patch,
  dsh-go rc.2 lock 1.10.0, fresh official rc.4 install 1.11.0 (which already breaks `pi-ai.diff` hunk 1).
  Node is 24.22.1 on iOS vs 24.22.3 in rc.4's engine range. Mixing artifact trees can produce runtime
  type/behaviour drift invisible to patch checks.
- Hashed chunk names and source maps inflate pin failures; pin paths can vanish after a rebuild.
- Scope injection from Ibiyer desktop features into the phone runtime (React gateway settings, native
  keyring, ds-bot, branding) raises test/build cost and could block Android/iOS builds.
- First-version VIP is the largest risk; it is a host feature across many packages and a credential
  subsystem, not a 45-line discovery patch.
- rc.4 may have other upstream patch conflicts outside the spot-checked set; budget for a second record
  iteration.

### No-go signals (stop and escalate if any appears)

- Trying to pass `@oh-story/dsh@0.1.35` compatibility on a rc.2 runtime, or claiming the plugin works
  without satisfying its `engines.dsh` range.
- Running `patch-dsh --record` directly on the Ibiyer `dsh030-merged` workspace/prefix and treating the
  resulting pins as reviewed; or shipping a blend whose normal non-`--record` patcher does not pass.
- Claiming VIP model discovery is delivered when only `b46bbb49` is ported without the host directory /
  settings / session-controller / credential-provider deltas.
- Attempting a phone release where the VIP connect flow depends on the desktop Electron gateway settings
  UI or `@napi-rs/keyring`.
- Starting iPhone release work with NodeMobile 24.22.1 against rc.4’s Node engine floor, or without a macOS
  build/test path for `tooling/ios/prepare-engine.sh` and the `ohos` 151-patch set.
- Copying the dsh-go rc.2 pins/lockfile into a rc.4 build, or leaving `DSH_VERSION=0.3.0-rc.2` in
  `build-runtime.sh` / `composition.json` while claiming rc.4.
- Assuming the Ibiyer fork tree equals official npm rc.4 or that the two can be blended without re-testing
  the pinned files.

---

## 8. Source map / citation index

- dsh-go main commit:
  https://github.com/ccch1mneyyy/dsh-go/commit/1476978dae1708bf97ce7c4e4b461b11deaa5e94
- dsh-go rc.1→rc.2 upgrade commit:
  https://github.com/ccch1mneyyy/dsh-go/commit/a2fb8bf4857440ba1d730ca225f0d62fecc5adbc
- dsh-go blob examples (same tree as `ibiyer-mobile/`):
  - https://github.com/ccch1mneyyy/dsh-go/blob/1476978dae1708bf97ce7c4e4b461b11deaa5e94/runtime/build-runtime.sh#L44-L46
  - https://github.com/ccch1mneyyy/dsh-go/blob/1476978dae1708bf97ce7c4e4b461b11deaa5e94/runtime/patches/TARGETS.md
  - https://github.com/ccch1mneyyy/dsh-go/blob/1476978dae1708bf97ce7c4e4b461b11deaa5e94/runtime/lib/rtbuild.py#L371-L379
  - https://github.com/ccch1mneyyy/dsh-go/blob/1476978dae1708bf97ce7c4e4b461b11deaa5e94/runtime/patches/series
- Official upstream DSH tags: https://github.com/deepseek-ai/deepseek-harness/releases/tag/dsh-v0.3.0-rc.4
  (tag commit `22a53e17…` from `git ls-remote`; rc.2 tag commit `3c8592f5…`).
- Ibiyer fork (public origin, `build/ibiyer-macos` = `be561049…`):
  - https://github.com/PROGRAMNOL/ibiyer-harness/blob/be561049fcec1e1bf17083a1d60ca00b0185ca32/package.json#L3
  - https://github.com/PROGRAMNOL/ibiyer-harness/blob/be561049fcec1e1bf17083a1d60ca00b0185ca32/packages/llm/llm-pi-ai/src/discovery.ts#L532-L571
  - https://github.com/PROGRAMNOL/ibiyer-harness/blob/be561049fcec1e1bf17083a1d60ca00b0185ca32/apps/desktop/vendor/ibiyer-plugins/oh-story/package.json#L1-L5
  - https://github.com/PROGRAMNOL/ibiyer-harness/blob/be561049fcec1e1bf17083a1d60ca00b0185ca32/apps/desktop/vendor/ibiyer-plugins/oh-story/lib/drama/skills/short-drama-produce/scripts/provider_adapters.py#L1835-L1847
  - Ibiyer local git references: HEAD `be561049…`, rc.4 snapshot `8e1e7173…`, VIP `b46bbb49…`, Seedream
    `936898aa…`, Oh Story `bc6c0718…`, long lock references `pnpm-lock.yaml:17,26347`,
    `patches/@earendil-works__pi-ai@1.9.0.patch`.
- Local paths (this workspace): `ibiyer-mobile/runtime/build-runtime.sh:44-62`,
  `ibiyer-mobile/runtime/patches/pins.json`, `ibiyer-mobile/runtime/tests/test_patch_dsh.py`,
  `ibiyer-mobile/.github/workflows/ci.yml:491-576`,
  `ibiyer-mobile/.github/workflows/release-apk.yml:129-141`,
  `ibiyer-mobile/tooling/build-apk.sh:7-20,167-176,185-195`,
  `ibiyer-mobile/app/android/app/build.gradle.kts:218-222`,
  `ibiyer-mobile/tooling/ios/prepare-engine.sh:16-18,79,105`,
  `ibiyer-mobile/runtime/ohos/package/composition.json:4-7`,
  `ibiyer-mobile/runtime/patches/TARGETS.md:3,5,7`.

No runtime source file was modified in producing this note. The only file written for this task is this
document (plus the `docs/mobile-integration` directory).
