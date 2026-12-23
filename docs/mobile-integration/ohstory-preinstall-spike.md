# Oh Story 0.1.35 + Ibiyer Seedream preinstall for dsh-go mobile rc.4

**Task-5 spike (2026-12-22).** Scope: a concrete, reproducible way to preinstall and auto-enable
Ibiyer's patched `@oh-story/dsh@0.1.35` on the validated DSH `0.3.0-rc.4` phone engine for both Android
and iOS/OHOS. No product code or committed baseline was modified. Staged artifacts live in
`.tmp/ohstory-spike/**` (workspace-relative, **not tracked** in `ibiyer-mobile`); this note is the only
file written under `ibiyer-mobile`.

## Verdict

Ship Ibiyer's patched package as an **installation-owned built-in bundle** inside the phone runtime and
seed it once into the normal `web` profile:

1. Copy the package to `/opt/dsh/node_modules/@oh-story/dsh` and add
   `"@oh-story/dsh": "0.1.35"` to `/opt/dsh/node_modules/@deepseek-ai/dsh/package.json`'s
   `dependencies`.
2. Apply the one-file hook to `runtime/boot/local-web.mjs` so profile `web` gets `@oh-story/dsh`
   appended to `dsh.profile.bundles` the first time that profile is used in a home, then records
   `<profile>/.bundled-oh-story`.

No CPack, no profile `dependencies` entry, no pnpm/network at runtime, no iOS local-tarball import, no
`cordis.patch.yml` edit, no plug-in config row. This was exercised end-to-end on the rc.4 prefix:
rc.4's own profile resolver lists the package in installation scope, the patched `local-web.mjs`
auto-seeds a fresh profile, `dsh web` boots with it, the web boot manifest advertises it, and the served
browser bundle renders the Oh Story welcome workbench and sidebar entry (screenshots below).

## Staged artifacts

All under `.tmp/ohstory-spike/`. `manifest.json` carries sizes, SHA-256s and the evidence index.

| Artifact | Size | Role |
| --- | ---: | --- |
| `dist/oh-story-dsh-0.1.35.tgz` | 2,815,697 B | npm-style pack of Ibiyer's vendor tree, 646 files, sha256 `e079df1c6286faf5578eade2fcddf279e4c98930e050b9d9fd2da79feeea4232` |
| `preinstall/ohstory_preinstall.py` | 9,404 B | apply to a prepared rc.4 npm prefix: verify tarball/patch hashes, copy tree, add installation dependency; `--check-only`, `--replace`, `--report` |
| `preinstall/local-web.ohstory.mjs` | 5,263 B | full patched `runtime/boot/local-web.mjs` |
| `preinstall/runtime-boot-local-web.ohstory.patch` | 2,115 B | unified diff vs committed `ibiyer-mobile/runtime/boot/local-web.mjs` |
| `preinstall/ohos-hook-snippet.md` | — | exact minimal edits for `prepare-inputs.py` / `compose-runtime.py` (OHOS + iOS) |
| `patches/ibiyer-0.1.35-vs-npm.patch` | 89,259 B | diff of Ibiyer vendor tree vs official npm 0.1.35 (2 files only) |
| `scripts/00_pack.sh` … `10_save_scans.sh`, `scripts/analyze_package.py`, `scan_python.py`, `test_seedream_url_fix.py`, `make_local_web_patch.py`, `make_manifest.py`, `probe_resolution.mjs` | — | every reproducible step, reusable as-is |
| `logs/` | — | evidence listed throughout this note |

Package inside the tarball = stock npm `@oh-story/dsh@0.1.35` with exactly the two Ibiyer changes
(`01_compare.sh` → `logs/diff-npm-vendor.txt`):

- `lib/client.js` — Ibiyer sidebar entry (`oh-story-sidebar-entry` / `startSession(..., prompt:
  "/short-drama")`); vendor sha256 `5fcc8f33…2ddd98`, npm sha256 `3f4e5bbc…8f441a`.
- `lib/drama/skills/short-drama-produce/scripts/provider_adapters.py` — accepts a single Seedream URL
  result (`data[0].url`) in `_run_openai`; vendor sha256 `df037735…58112`, npm sha256 `6c22e078…a7dc37`.

The official npm tarball was re-downloaded in WSL to confirm the audit's sha256
`f14a4029befd80e5939cfbc21715e310b53d7cf0132bd5b111dde69da95161cf`; our repacked patched tarball is
necessarily a different hash (`e079df1c…`). `scripts/00_pack.sh` rebuilds it from the vendor tree.

## Why this mechanism (and what was rejected)

rc.4's loading contracts make the installation-owned route the deterministic one:

- `resolveBundleDir` tries the installation anchor before the profile directory
  (`@deepseek-ai/dsh-app-boot/src/profile.ts:754-765`).
- `collectInstallationScopePackages` BFS-walks `@deepseek-ai/dsh`'s `dependencies`/peer graph and puts
  every reachable package into the immutable runtime resolution handed to every profile
  (`profile.ts:348-398`, `:416-451`). Adding the dependency entry is therefore what makes
  `@oh-story/dsh` importable by the bundle's own `oh-story` row (`name: '@oh-story/dsh'` in its
  `cordis.patch.yml`).
- `PluginManager.readBundles` enumerates `installation.dependencies` too; a selected package present
  there is reported as `availability: 'installation'`, `enabled: true`, `removable: false`
  (`dsh-plugin-manager/src/index.ts:567-580`, `:600-611`). It is managed as a built-in bundle, not as a
  profile npm dependency.
- `loadProfileDirectory` reads bundle packages, checks `engines.dsh` (0.1.35 declares
  `>=0.3.0-rc.4 <0.3.1-0`) and composes their patch layers (`profile.ts:793-807`).

The phone launch path creates profile `web` at runtime from `PROFILE_TEMPLATES.web.bundles`
(`['@deepseek-ai/dsh-base','@deepseek-ai/dsh-web-app']`) inside `runtime/boot/local-web.mjs` and then
adds the exec-host bundle (`local-web.mjs:74-91`). That file is the existing, sanctioned "add an
installation-owned bundle to the local web profile" hook (it is already how
`@deepseek-ai/dsh-client-ui-exec-host` is auto-selected).

Rejected alternatives:

| Alternative | Why not |
| --- | --- |
| CPack / a `.tgz` the user imports | Android has a local `.tgz` import, but it is a user action and runs pnpm; **iOS has no import entry**. Good as a dev fallback only (it does work on rc.4, T2). |
| Profile dependency (`dsh plugin --profile web add @oh-story/dsh`) at build time | Needs pnpm at runtime or a pre-seeded profile `node_modules`; reset wipes the profile; iOS cannot import; profile dependency is a user-visible/installable "third-party" entry. |
| Edit `PROFILE_TEMPLATES.web.bundles` | Safe profile is created via `--from-default-profile web` (`runtime/boot/local-web.mjs:66-70`); it would inherit Oh Story. Also does not migrate existing `web` profiles. |
| Add it to `/etc/dsh-app/dsh-web.patch.yml` | The overlay is regenerated on every runtime upgrade (`rtbuild.py:1095-1122`) and bypasses bundle/plugin-manager visibility, disable, and compatibility admission. |
| Pre-seed `root/.dsh/profiles/web/package.json` in the rootfs | `/root/.dsh` is user data: existing installs keep their own profile, reset deletes the home, and it breaks "reset reinstalls" semantics. |
| Market install | Requires network at first run and a patched-package distribution; not offline-deterministic on iOS. |

## The local-web hook and its lifecycle (T5)

`preinstall/runtime-boot-local-web.ohstory.patch` replaces only the manifest-write block. It keeps the
existing exec-host addition, and in addition:

- on `name === 'web'` only, if `<profile>/.bundled-oh-story` does not exist and the bundle is not already
  selected, appends `@oh-story/dsh` **after** existing selections (order preserved);
- writes the marker `<profile>/.bundled-oh-story` (`oh-story@0.1.35`, mode 0600) once the manifest write
  succeeds;
- never touches `dependencies`, `cordis.patch.yml`, or any other manifest field; never runs for the
  isolated `dsh-app-safe` profile.

Why a marker inside the profile directory: the app already stores import state in
`profiles/web/.dsh-go-imports`, and a runtime reset removes the profile directory, so a re-install (or a
reset) starts from a fresh profile and re-seeds. Because the marker survives ordinary disabling, a
user's or safe-mode's removal is not undone on the next launch.

Observed behaviour (`scripts/08_rootfs_sim.sh`, a simulated `/opt` rootfs with `opt/dsh` →
prepared prefix and the patched local-web source):

| Launch | Result |
| --- | --- |
| fresh home, `dsh web` | manifest becomes `[@deepseek-ai/dsh-base, @deepseek-ai/dsh-web-app, @deepseek-ai/dsh-client-ui-exec-host, @oh-story/dsh]`, `dependencies: {}`; marker written; boot manifest includes `@oh-story/dsh` (`logs/t5-fresh-index.html`) |
| remove `@oh-story/dsh` from `bundles` (what `setBundleEnabled(false)` / safe-mode disable does), relaunch | stays removed (`logs/t5-removed-index.html`, no Oh Story entry) |
| re-add the bundle, launch `--profile dsh-app-safe --from-default-profile web` | safe profile has `[@deepseek-ai/dsh-base, @deepseek-ai/dsh-web-app, @deepseek-ai/dsh-client-ui-exec-host]` only, no marker; the normal `web` manifest is byte-identical before/after |

Consequences worth knowing:

- Existing rc.4 homes without a marker get Oh Story once on the first launch after this runtime ships
  (migration is covered); later user disabling sticks.
- Runtime upgrade: marker/profile stay, so nothing is re-added if the user removed it.
- Runtime reset removes the profile directory incl. marker; the next fresh launch re-seeds it. This is
  the intended behaviour for a built-in capability.
- The Android/iOS app's "disable third-party plugins" recovery (`runtime_bridge.dart:687-705`,
  `EngineRuntime.swift:864-895`) treats `@oh-story/dsh` as third-party (not `@deepseek-ai/*`), so that
  action removes it from `bundles`. It will stay removed thanks to the marker until re-enabled from the
  Plugins page. If the product wants Oh Story classified as an official/core plugin in the Flutter
  plugin list, that is an app-side classification decision outside this spike (not exercised through
  the Flutter UI).
- No `short-drama` route or config exists to register: `/short-drama` is a bundled skill command and the
  sidebar entry only pre-fills it. No dsh settings are required. Session mode must stay Standard/PTC
  (Minimal does not load plugin skills; README:84). The fresh web profile screenshot shows the default
  `标准模式`.

## Integration recipe

### A. Common step — `preinstall/ohstory_preinstall.py`

Run against a prepared `0.3.0-rc.4` npm prefix (directory containing `node_modules/@deepseek-ai/dsh`):

```bash
python3 .tmp/ohstory-spike/preinstall/ohstory_preinstall.py \
  --dsh-prefix <prepared-prefix> \
  --package .tmp/ohstory-spike/dist/oh-story-dsh-0.1.35.tgz \
  --report <build-dir>/oh-story-preinstall.json
python3 …/ohstory_preinstall.py --dsh-prefix <prepared-prefix> --check-only   # optional gate
```

It fails closed unless: prefix is `@deepseek-ai/dsh@0.3.0-rc.4`; tarball sha256 is `e079df1c…`; the
tree is 646 files; `lib/client.js` and `provider_adapters.py` match the Ibiyer-vendor hashes; the
bundle manifest exists. It copies the tree fresh (files have link count 1, required by the OHOS
`prefix_files` check), then writes the dependency entry. Resulting package tree hash:
`c6560a7ee5939be54c150dae19bea251eee96988b21cda7f7de8b739c0a0c62c`.

**Move these files into a tracked location when implementing** (suggested
`ibiyer-mobile/runtime/vendor/oh-story/{preinstall,dist}/…`); `.tmp` is scratch and will not survive a
clean checkout.

### B. Android (`runtime/build-runtime.sh` → `rtbuild.py`)

- After `patch-dsh` on `$work/dsh-prefix`, before computing `inputs_sha`/`runtimeVersion`
  (`build-runtime.sh:462-466`), run the preinstall script on `$work/dsh-prefix` and add the Oh Story
  tarball hash to the runtime inputs hash so `runtimeVersion` changes.
- `rtbuild.py` copies the whole prefix with `add_tree` (`rtbuild.py:1629`); `@deepseek-ai/dsh/package.json`
  is preserved except that removed desktop-only deps are filtered (`:1614-1618`) — the new dependency
  entry survives. `--prune-dev-metadata` drops `.d.ts`/`.map` (`:926-941`), leaving **516 files /
  7,591,919 B** from 646 files / 9,777,177 B (130 dropped files = 2,185,258 B). No native addon, no
  extra npm package.
- Commit the local-web patch to `runtime/boot/local-web.mjs`; `overlay_entries()` copies that file to
  `/opt/dsh-go/local-web.mjs` and the `dsh` shim preloads it for `dsh web` (`rtbuild.py:1074-1075`,
  `:1082-1090`). `dsh_drop_reason` does not match `@oh-story/dsh`.
- Existing runtime slices: Android ships Node `24.22.3`, pnpm `11.28.5` and Python `3.12.15`
  (`build-runtime.sh:44-58`); the built-in route needs none of pnpm/network at runtime.

### C. iOS/OHOS (`runtime/ohos/package/compose-runtime.py` path)

- `prepare-inputs.py` creates `output/dsh` via `npm ci` + `patch-dsh` (lines 92-105) and then hashes
  every file into `prepared-inputs.json` (`prefix_files` 24-43, receipt 111-113). Call the preinstall
  script **after `patch-dsh` and before that receipt**; `verify_inputs` (46-56) rejects any change made
  later ("Prepared dsh input bytes/file set changed after its recipe ran").
- `compose-runtime.py` only includes `node_modules` paths whose package root is in the lock-derived
  allowlist (`composer.dependencies` 254-269). Add `node_modules/@oh-story/dsh` to `packages['dsh']`
  after line 448 (snippet in `preinstall/ohos-hook-snippet.md`). Without that, every Oh Story file is
  silently dropped as "an extra package not in the fixed npm lock". The patched
  `@deepseek-ai/dsh/package.json` is copied at line 469.
- `local_web_variant()` (416-426) asserts exactly five `../dsh/node_modules/` occurrences and one
  boot-cache import in local-web; our patch keeps those counts (checked in
  `scripts/make_local_web_patch.py`). The iOS preload chain
  (`specialize-runtime.py:31` → `runtime/ohos/local-web-preload.mjs:5-10` → `local-web.mjs`) picks up
  the same hook, so no separate iOS file is needed.
- **Prerequisite, not done here:** the committed `runtime/ohos/package/composition.json` still says
  `dshVersion: 0.3.0-rc.2` and expects rc.2 lock hashes. This spike validates the engine behaviour on
  the rc.4 prefix; the OHOS composer hook must be carried into lead's rc.4 composition update and
  re-run. It was not run end-to-end.

### D. No dsh config/settings beyond the bundle seed

Concretely, on a fresh `web` profile the composed tree (`--dump-config`, `logs/t4-dump-config.log`)
shows the Oh Story layer and its row:

```
# == @oh-story/dsh
- id: oh-story
  name: '@oh-story/dsh'
```

The plugin's own `cordis.patch.yml` is only `insert: [{id: oh-story, name: '@oh-story/dsh'}]`. Nothing is
added to `cordis.patch.yml` (profile or home), and the existing `/etc/dsh-app/dsh-web.patch.yml` overlay
(plugin-manager fallback registries + dsh-go-bridge rows) must stay untouched. The web boot manifest's
`entries[]` configuration came through unchanged, including the plugin's `welcomeGuide` flag.

## What users see (web UI evidence)

The workbench is the plugin's official DSH Web client bundle (`dsh.client.platform: "web"`, 7 injected
client packages, all present in rc.4). It loads only in the official DSH Web UI — i.e. dsh-go's **web
mode** (the official DSH Web page in the app's WebView; `phoneLayout` is the app-side re-layout switch,
`app/lib/ui/web/local_web_screen.dart:46-57`, `docs/guide/zh/05-web.md`); Flutter-native chat gets
skills/tools only. The bundle is served unchanged by rc.4:

- T3 (profile-installed plugin): web index contains
  `"id":"@oh-story/dsh","url":"plugins/??@oh-story/dsh/client.js&rev=7a4352ab2d1c"`, plus its config and
  injections; fetching that URL returned HTTP 200 (453,718 B; wrapper adds ~35 B around the package's
  453,683 B `lib/client.js`) and the served bundle contains `oh-story-sidebar-entry`, `startSession`,
  `whenDraftExists` (`logs/t3-index.html`, `logs/t3b-index.html`, `logs/t3b-served-client.js`).
- T4/T5 (installation-owned + local-web seed): same boot-manifest entry appears with the bundle selected
  only from installation scope (`logs/t4-index.html`, `logs/t5-fresh-index.html`).
- T6 headless Chrome against the simulated rootfs server:
  - `logs/t6-desktop.png` (1280×900): official DSH Web UI with sidebar **Oh Story** entry and the
    "Oh Story 创作工作台" hero/welcome cards (`/story`, `/short-drama`, interactive game, video recap)
    and the input's `标准模式` selector. A first-run "预览版说明" overlay (DSH's own) is up.
  - `logs/t6-phone.png` (390×844): the Oh Story hero still renders, but its content is clipped
    horizontally at the right edge (desktop-oriented welcome card) and the same DSH first-run overlay
    covers the centre. This is plain Chrome at phone width, **not** dsh-go's injected phone layout or a
    device WebView.

Open UI items for real-device acceptance: whether dsh-go's phone layout's collapsed menu exposes the
sidebar Oh Story entry accessibly; whether the 390 px clipping extends into the four workbench views;
and the interactive-game iframe/CSP path. The plugin client is desktop-oriented; do not claim it is
mobile-ready from this smoke alone.

## Runtime requirements

**Package/deps:** `package.json` declares **no runtime `dependencies`** and only rc.4 peerDependencies.
All 10 peers are present in the rc.4 prefix (`@deepseek-ai/dsh-fs`, `-llm`, `-scope`, `-session`,
`-skill`, `-subagent`, `-subprocess`, `-system-prompt`, `-tools`, `@deepseek-ai/schemastery`). Every
non-`node:` static import of `lib/index.js` is one of those ten; no dynamic imports, no native addon,
bundled JS (`lib/index.js` 537 KB; `lib/client.js` 454 KB) plus Python skills/assets. There is nothing
extra to npm install at runtime.

**Python (Seedream images):** Python is already bundled on Android (3.12.15, `build-runtime.sh:57-58`,
`rtbuild.py:1131-1135` symlinks `python3`/`pip3` into `/usr/local/bin`). iOS has no Python by default; use the
optional iSH Alpine guest: `apk add python3 py3-pip` (then restart the engine). A 30-file AST scan of
the package found all short-drama/Seedream scripts **stdlib-only** (`provider_adapters.py` docs say
"Stdlib-only"; stop at Python 3.9+ per its SKILL.md:17, video-recap SKILL says 3.10+). Non-stdlib
imports appear only in optional video-recap extras (`cv2`, `numpy`, `scipy`, `onnxruntime`, `PIL`) and
one novel chart script (`matplotlib`); do not package those for first release. No additional pip
packages are needed for Seedream image generation.

**ffmpeg/libass:** Needed only for editing/rendering, not for Seedream generation. Not bundled on
Android: `apt-get update && apt-get install -y ffmpeg` inside PRoot (Ubuntu 24.04). Default subtitles
and plain 字卡 burn-in use `--subtitles ffmpeg` + ASS/`libass` without Node/Remotion
(`short-drama-edit/SKILL.md:19,57-68`); verify on-device with `ffmpeg -hide_banner -filters` containing
`ass`/`subtitles`, and `ffprobe --version`. On iSH: `apk add ffmpeg`; Alpine's build may lack libass —
if so, fall back explicitly (`--screen-text-mode off` / `--no-subtitles`, or external editor) rather than
claiming subtitle support. `--subtitles remotion` is not a phone path. Remotion is optional; it needs
Node/npm + a headless browser and is not viable on iPhone iSH and should not gate the release on Android
either.

**Seedream config:** the workbench stores media keys via the plugin's config form (backed by DSH
credential store) or they can come from environment: `OPENAI_API_KEY`, `OPENAI_IMAGE_MODEL`,
`OPENAI_BASE_URL=https://…/v1` (HTTPS enforced by `_base_url`). No key was available or used in this
spike; no live RongSun/Seedream request was made.

| Requirement | Android PRoot | iOS (NodeMobile + optional iSH) |
| --- | --- | --- |
| Plugin host + browser bundle | packaged in `/opt/dsh/node_modules/@oh-story/dsh` (auto-seeded) | same composed payload (auto-seeded) |
| Python for Seedream | bundled 3.12.15 — nothing to do | `apk add python3 py3-pip` in iSH, restart engine |
| ffmpeg/ffprobe for edit | `apt-get install -y ffmpeg`; verify `ass`/`subtitles` filters | `apk add ffmpeg`; verify libass or use documented fallback |
| Optional video-recap extras | pip extras, later | pip extras heavy; not first release |
| Remotion | optional, not supported baseline | not viable (Node/Chromium), skip |

## Tests actually attempted

All tests ran in WSL Ubuntu 24.04 as user `dsh`: Node `v24.22.3` (satisfies rc.4's
`^24.22.3 || >=26.13.1`), host pnpm `12.18.0`, with the read-only rc.4 prefix
`.tmp/mobile-integration/rc4-patch-try` or an ext4 copy. Logs under `.tmp/ohstory-spike/logs/`.

| # | Test | Result | Evidence |
| --- | --- | --- | --- |
| T1 | `npm pack` of vendor tree (`00_pack.sh`); unpack + compare to official npm tarball (`01_compare.sh`) | 646 files, 2,815,697 B, sha256 `e079df1c…`; official npm sha `f14a4029…` matches audit; **only** `lib/client.js` + `provider_adapters.py` differ; 34-line diff | `dist/`, `logs/npm-pack.log`, `logs/diff-npm-vendor.txt`, `patches/ibiyer-0.1.35-vs-npm.patch` |
| T2 | rc.4 `dsh plugin --profile web add <patched tgz>` in a scratch `DSH_HOME` | exit 0; pnpm added `@oh-story/dsh 0.1.35`; profile manifest got bundle + dependency; only peer-pin warnings (harmless) | `logs/t2-plugin-add.out.log` |
| T3 | Boot rc.4 `dsh web` with the T2 profile; fetch index + client bundle | index `__DSH_BOOT__` has `@oh-story/dsh` entry; bundle URL HTTP 200; 453,718 B; sidebar/session markers present | `logs/t3-index.html`, `logs/t3b-index.html`, `logs/t3b-served-client.js`, `logs/t3b-bundle.headers` |
| T4 | Installation-owned bundle: preinstalled hybrid prefix, **no profile dependency**, bundles only; `createRuntimeResolution`; `--dump-config`; `dsh web` boot | resolution entry `@oh-story/dsh@0.1.35`, `scope: installation`, declarer `@deepseek-ai/dsh/package.json`; dump has `id: oh-story`; index advertises the bundle; profile manifest unchanged (`dependencies: {}`) | `logs/t4-preinstall-hybrid-report.json`, `logs/t4-dump-config.log`, `logs/t4-index.html` |
| T5 | Simulated rootfs with patched `local-web.mjs` + full preinstalled prefix copy: fresh web, removal + relaunch, safe-profile launch | all as expected — see lifecycle table; fresh index has Oh Story entry, removed/safe indices do not; safe profile untouched | `scripts/08_rootfs_sim.sh`, `logs/t5-*.{log,index.html}` |
| T6 | Headless Chrome 1280×900 and 390×844 screenshots of the T5 server via Windows localhost | desktop: sidebar **Oh Story** + workbench hero; 390 px: hero clipped horizontally; DSH first-run preview overlay present. DOM dump did not capture (stdout empty); no device WebView/phone layout | `logs/t6-desktop.png`, `logs/t6-phone.png` |
| T7 | Offline Seedream test: stub `_request_json` to return `data:[{url:https://…/out.png}]` and `urlopen` to return a valid PNG; run patched vs stock `_run_openai`; also b64_json path | patched URL result: OK, downloaded via `https://cdn.example.test/out.png`, 208 B saved; stock: `AdapterFailure missing_image`; patched b64 path: OK | `scripts/test_seedream_url_fix.py`, `logs/test-seedream-url-fix.log` |
| T8 | Python AST scan + syntax parse of all 30 `.py` files; import classification | 0 syntax errors; non-stdlib only optional recap/chart extras; short-drama/Seedream stdlib-only | `scripts/scan_python.py`, `logs/python-import-scan.json` |
| T9 | Package size/pruning/peer analysis | 646 files/9,777,177 B → after `.d.ts`/`.map` prune 516 files/7,591,919 B; no runtime deps; all peers present at 0.3.0-rc.4 (schemastery 3.20.1) | `scripts/analyze_package.py`, `logs/package-analysis.json`; `manifest.json` |

Not attempted / negative results to be explicit about: no real RongSun or other Seedream call (no key,
and paid/network calls are out of scope); no real Android/iOS device, PRoot, WKWebView, or dsh-go phone
layout run; no `pnpm` run inside the packed Android runtime (T2 used host pnpm 12.18.0, not the
runtime's 11.28.5); no live `pluginManager.listBundles` RPC (its reported fields are inferred from rc.4
source; the UI screenshot proves the plugin is mounted and its sidebar entry renders); no OHOS/iOS
composer run (blocked on rc.4 composition update, see below).

## Remaining risks / decisions for the lead

1. **rc.4 OHOS composition is not updated in this tree.** `runtime/ohos/package/composition.json` is
   still rc.2; the hooks above must be integrated into the rc.4 compose work and the composed
   payload/import audit run. The engine behaviour itself (installation resolution, seed, boot) is
   proven on rc.4.
2. **iOS rc.4 engine baseline / NodeMobile 24.22.1** is the separately-audited G2 blocker
   (`dsh` root engines vs NodeMobile). Our preinstall does not change it; the package itself only
   declares Node `>=24.0.0`.
3. **Phone-width UI.** 390 px leaves the Oh Story welcome board clipped in plain Chrome; dsh-go's
   injected phone layout plus the real WebView (fonts, safe-area, CSP for game preview) are untested.
   Check sidebar menu access to "Oh Story", the four workbench views, and the game preview on device;
   consider landscape/zoom guidance or an upstream layout follow-up.
4. **Third-party classification.** The app-side recovery paths will list/treat `@oh-story/dsh` as a
   third-party bundle (it is not in `@deepseek-ai/*` and not in `dependencies`). Safe-mode removal
   sticks (tested via marker). If the product wants it presented as an official built-in or protected
   from that recovery action, adjust the native/app classification (not changed here).
5. **Runtime inputs identity.** Add the Oh Story tarball (and preinstall script hash) to the Android
   runtime inputs hash and the OHOS receipt so a runtime update that changes the plugin is detected.
   Skipping that could serve a cached old runtime for a new build.
6. **Marker semantics.** First normal launch after upgrade auto-enables Oh Story even for users who
   didn't ask for it (decision required: intended built-in default). If a user had deliberately removed
   it before this runtime upgrade (no marker yet), it is re-added once; after that removal sticks. A
   manual `setBundleEnabled(false)` after marker creation is stable.
7. **Live media.** Real Seedream URL downloads (short-lived public HTTPS URLs), credentials UI through
   the workbench's `plugins.bundle.config` slot, iSH Python subprocess timeouts/memory (256 MB Node cap),
   and ffmpeg/libass presence in Alpine must be checked on device. The offline test only proves the
   patched branch selects `_download` for `data[0].url` with existing checks; it does not prove gateway
   behaviour.
8. **Licensing.** Oh Story is MIT; keep `LICENSE` and its README with the package; no new third-party
   code was added beyond the pinned Ibiyer-patched package. The tarball's public npm twin carries
   provenance metadata, but the patched tarball is rebuilt locally and its hash pinned above — record
   that in the license/provenance inventory when moving the artifacts into the repo.