# rc.4 iPhone runtime feasibility — NodeMobile 24.22.1 vs rebuild

Date: 2026-12-23 02:04 +0800 · task-7 · read-only on product code; all experiments in
`.tmp/ios-rc4-spike/**`.

State audited: `ibiyer-mobile` HEAD **`37a031e`** (`feat(runtime): port rc.4 to OHOS/iOS and
preinstall Oh Story`, 2026-12-23 01:44 +0800), clean worktree. Root's commit ports the 32
OHOS/iOS-specific patches to rc.4 (`runtime/patches-rc4/ohos/dsh-go-rc4-ohos.diff`, 36
files), moves `runtime/ohos/package/composition.json` to DSH rc.4, and wires OhStory into
`prepare-inputs.py`/`compose-runtime.py`. A macOS CI run for this commit was still in
progress when this note was written.

## 0. Bottom line

1. **No concrete rc.4-on-Node-24.22.1 runtime incompatibility was found.** Official
   `@deepseek-ai/dsh@0.3.0-rc.4` ran on official Node **v24.22.1**: `dsh --version`,
   `--dump-config`, a real `dsh web` boot with login token, a `--jitless` + 256 MB heap
   boot (the iOS runner's flags), `dsh plugin add` of `@oh-story/dsh@0.1.35` with the pinned
   pnpm 11.28.5, and a 15-file / 278-test rc.4 suite passed apart from one 10 s timeout that
   also reproduces on 24.22.3.
2. **`engines.node` is advisory here; nothing in DSH enforces it at startup or plugin
   install.** The only occurrences are the metadata field and a diagnostic field in the
   startup-failure report. A Node 24.22.1 `npm ci` emits 5 `EBADENGINE` warnings and exits 0
   (`engine-strict=false` by default). `prepare-inputs.py` separately requires the *host*
   Node to equal `composition.json.nodeVersion`, which is currently `24.22.1`; that check is
   unrelated to the DSH `engines` range and passes.
3. **This is not a new rc.4 regression.** rc.2 had the same `^24.22.3 || >=26.13.1` engines
   field, and dsh-go has been composing the iOS runtime on Node 24.22.1 with it. iPhone
   should keep NodeMobile 24.22.1 for the first rc.4 integration, with the security gap
   explicitly accepted (below). Rebuilding NodeMobile to 24.22.3 is a viable follow-up, not
   a prerequisite for the first boot.
4. **One real iPhone integration gap found (not Node): the OhStory profile seed is removed
   on iOS.** `tooling/ios/specialize-runtime.py:266-276` strips
   `await import('./local-web-preload.mjs');` from the shared preload, so the Android/OHOS
   seed in `runtime/boot/local-web.mjs:79-103` never runs on iPhone. Preinstall/composition
   makes OhStory an installation-owned package, but the `web` profile will not select it
   without a new iOS seed. See §5.

## 1. Actual checks run (official Node 24.22.1 Linux binary)

Downloaded official `node-v24.22.1-linux-x64` from the nodejs.org mirror
(npmmirror) into `.tmp/ios-rc4-spike/node-v24.22.1-linux-x64`; SHA-256 verified against
nodejs.org `SHASUMS256.txt`:
`6c172a9ab6718f7b801fb5a7bd486af2ee5e32758086a04b84fcce2aa77095e6`.
Reported: `node 24.22.1`, `undici 7.30.1`, `sqlite 3.53.4`, `v8 13.6.233.17-node.58`.

All `dsh` runs used the pristine rc.4 prefix
`.tmp/mobile-integration/upstream-rc4-prefix` (npm install of official
`@deepseek-ai/dsh@0.3.0-rc.4`) and isolated ext4-backed `HOME`/`DSH_HOME` (the `/mnt/c`
DrvFs 0777 mode makes rc.4's credentials provider refuse to start; this is an audit-host
artifact, not an engine bug).

| Check | Result on Node 24.22.1 |
|---|---|
| `dsh --version` | `0.3.0-rc.4` |
| `dsh --profile web --dump-config` (fresh home) | exit 0, 51,239 B config, empty stderr; creates default `web` profile (`bundles: dsh-base, dsh-web-app`, `dependencies: {}`) |
| `dsh web --host 127.0.0.1 --port 39123 --no-open` | printed `dsh web: http://127.0.0.1:39123/?token=…`; `GET /?token=…` returned HTTP 303 (login/redirect step), log had 1 line and no warnings |
| same boot on Node 24.22.3 (control) | same: token printed, HTTP 303 |
| `node --jitless --max-old-space-size=256 --max-semi-space-size=4 … dsh web` | **boot OK**, token printed, HTTP 303. This approximates the iOS runner arguments at `runtime/ios/host/node_runner.cc:268` (real NodeMobile remains unverified) |
| `dsh plugin --profile web add runtime/vendor/oh-story/dist/oh-story-dsh-0.1.35.tgz` using pinned `pnpm@11.28.5` (installed from `runtime/locks/pnpm-11.28.5`) | **exit 0**; “Done in 1s using pnpm v11.28.5”; package installed as `@oh-story/dsh 0.1.35`; profile bundles become `[dsh-base, dsh-web-app, @oh-story/dsh]`; `--dump-config` includes `# == @oh-story/dsh` / `id: oh-story`; boot **OK** |
| `npm ci --dry-run …` on the rc.4 lock with Node 24.22.1's npm (11.19.1), default config | **exit 0**, `engine-strict=false`, 5 `EBADENGINE` warnings for `@deepseek-ai/dsh@0.3.0-rc.4` requiring `^24.22.3 || >=26.13.1`, would add 656 packages |
| targeted rc.4 runtime suite under Node 24.22.1 against `upstream-rc4-verify-prefix` (official rc.4 + dsh-go's consolidated Android patch) | **278 tests: 262 pass, 0 fail, 15 skipped, 1 cancelled** (`skill-catalog-remote-change.test.mjs` hit its 10 s timeout) |
| rerun of that single timed-out test on Node 24.22.3 | same 10 s timeout (10.0 s vs 10.1 s) → WSL/`/mnt/c` slowness, not version-specific |

Logs/evidence in scratch: `boot-node-24.22.1/dsh-web.log`,
`boot-node-24.22.3/dsh-web.log`, `boot-jitless-node-24.22.1/dsh-web.log`,
`plugin-node-24.22.1/{plugin-add.log,profile-package.json,dump-after.txt,web-after.log}`,
`tests-node-24.22.1/targeted.tap`, `recheck-skill-24.22.1/tap.txt`,
`recheck-skill-24.22.3/tap.txt`, `npm-ci-probe.log`.
Targeted test files: the 7-file set from `run-rc4-merge-tests.sh` plus pi-ai store/role/usage
tests, `piai-developer-tools`, `plugin-bundle-membership`, `config-editor-async-change`.

Linux-runnable iOS contract checks also ran: `python3 -B tooling/ios/test-channel-contract.py`
→ 12 tests OK; `python3 -B tooling/ios/tests/guest-admission.test.py` → 2 tests OK.

## 2. Where the Node requirement lives

- `@deepseek-ai/dsh@0.3.0-rc.4` `package.json:195`: `"node": "^24.22.3 || >=26.13.1"`.
  Inspecting every `@deepseek-ai/*` JS in the prefix for `engines.node`,
  `process.versions.node`, or a version check found only:
  `dsh/lib/bin-W6I3O0EG.js:167` (`nodeVersion: process.version` inside the startup-failure
  report) and `cordis-plugin-loader/lib/index.js:36` (a `major < 22` guard for an internal
  ESM loader probe). Neither rejects Node 24.22.1.
- Upstream docs in the package (`…/dsh/docs/upgrade-guide/v0.2.3-alpha.1/node-24-22-3/guide.md:11`)
  say the raised floor exists because 24.22.3 / 26.13.1 are the first releases whose
  **bundled undici ships the November 2026 security fixes**. It is a security floor, not an
  API-dependency floor.
- npm itself only warns: the lock install above prints `EBADENGINE` but exits 0 unless
  `engine-strict=true` is set. `dsh plugin add` invokes pnpm; it did not reject
  Node 24.22.1 either.
- `runtime/ohos/package/prepare-inputs.py:88-89` asserts host `node --version == 'v' +
  config['nodeVersion']`; `composition.json:4-5` is now `dshVersion: 0.3.0-rc.4`,
  `nodeVersion: 24.22.1`. With rc.4 + nodeVersion 24.22.1 this build check passes and is
  orthogonal to the DSH engines field. Do **not** flip `nodeVersion` to 24.22.3 without a
  24.22.3 runtime binary.
- `runtime/ohos/package/composition.json:5` and `runtime/ohos/node-version.json:1` both pin
  24.22.1; iOS host code already accounts for this NodeMobile build
  (`runtime/ios/host/node_runner.cc:40`, “NodeMobile 24.22.1-0's inconsistent fd-set hash”).

## 3. 24.22.1 vs 24.22.3 (why functional tests pass but security differs)

From `.tmp/ios-rc4-spike/CHANGELOG_V24.md` (§24.22.3/24.22.2) and `node -p process.versions`:

- v24.22.2 is V8 backports plus a stream async-context fix; no new public JS API is listed.
- v24.22.3 is a **security release**: high/medium fixes in `http2`, `tls` and `http`
  (e.g. CVE-2026-123863/123864/123865/123866/123874, TLS SNI/resumption issues), plus
  dependency bumps **undici 7.30.1 → 7.30.2**, brotli 1.2.0 → 1.2.1, llhttp 9.4.3 → 9.4.4,
  sqlite 3.53.4 → 3.54.1, V8 node.58 → node.63. No new API was required for the paths tested.
- Therefore “Node 24.22.1 works” is a functional-compatibility result, not a security
  endorsement. Release notes should carry the exception; if the risk is unacceptable, use
  Option B.

## 4. Options

| Option | Evidence / cost | Verdict |
|---|---|---|
| **A. Ship first rc.4 iPhone runtime on NodeMobile 24.22.1** | All §1 boots/tests pass; engines check is advisory; iOS already used 24.22.1 under rc.2's identical engines range. **No runtime or engine-check edit is needed**; keep `composition.json.nodeVersion=24.22.1`, do not enable npm `engine-strict`. Security debt: missing 24.22.3 TLS/http2/undici fixes | **Recommended for first integration spike/first release**, explicitly accepting the security exception |
| **B. Rebuild/obtain NodeMobile 24.22.3** | No prebuilt 24.22.3 asset exists: fogtape/nodejs-mobile has 24.22.1-0 / 24.22.0-0 / 24.21.0-0 and 26-line v26.12.1-0 (below `>=26.13.1`). Recipe test on Linux below shows source upgrade is mechanically feasible, but the actual xcframework compile requires macOS/Xcode (`BUILDING.md:92-123`; CI uses `macos-26`) | Viable follow-up; not needed to prove rc.4 iPhone boot; **required before shipping if security sign-off insists on the engine range** |
| **C. Run Alpine Node 24.22.3 under iSH** | iSH is an optional `DshGuest.framework` confined Linux guest for tools (`docs/architecture.md:33,67,93`), not the NodeMobile main-engine path; switching the engine host would require re-architecting the in-process Node host, channels, NAPI addons and lifecycle. No existing integration or test; no evidence it is faster/safer | **Do not use** for first release; only guest python/shell functionality uses it |

### Option B feasibility check (patch-apply only — no compile)

Cloned `fogtape/nodejs-mobile` recipe branch (`d4aedf536d035bf4eeab7a7a6e18b73d154d0ea5`).
Its `upstream-base.txt` pins `v24.22.1`. With `UPSTREAM_REF=v24.22.3 SKIP_VERIFY=1
scripts/prepare.sh` on Linux:

- cloned `nodejs/node` at **v24.22.3** (tag commit `e63cab040c09d43ceef8cb35508c40044614e906`);
- all **20 patches applied** via `git am --3way` with no conflict, and `mobile-src/` overlay applied;
- the only failure was the expected-tree check because `expected-tree.txt` still pins the
  v24.22.1 tree: reconstructed `a8b48b967ef4bd7372a52bb314a1249945c293eb` vs expected
  `59a1f9b50b39080936dc0e78838b3945da83d8e0`; update that pin for an intentional upgrade.
- Log: `.tmp/ios-rc4-spike/nodemobile-prepare-v24.22.3.log`; tree:
  `.tmp/ios-rc4-spike/nodemobile-out-v24.22.3`. **Not compiled**; this only proves the
  patch recipe is clean on 24.22.3 and a macOS runner could build it
  (`./tools/ios_framework_prepare.sh` per `BUILDING.md:103-123`).

Exact edits if Option B is pursued later:

1. Fork recipe: `upstream-base.txt` → `v24.22.3` (and `expected-tree.txt` → reconstructed
   hash), publish a v24.22.3-0 release (or internal artifact) containing
   `nodejs-mobile-ios-24.22.3-0.zip`.
2. `tooling/ios/prepare-engine.sh:16-18`: bump `NODE_VERSION`, `NODE_MOBILE_URL`,
   `NODE_MOBILE_SHA256`; if the host Node used for composition must match, bump its dist
   download/version in the same script.
3. `runtime/ohos/node-version.json` (+ generated `dsh_node_version.h`) and
   `runtime/ohos/package/composition.json:5`. **Careful:** `nodeVersion` is shared with the
   OHOS target and `prepare-inputs.py:88-89` enforces it; changing it to 24.22.3 also moves
   OHOS inputs while OHOS's native libraries, N-API header pins and net shim were built and
   tested against 24.22.1 (`runtime/ohos/native`, `runtime/ohos/image`, `runtime/ohos/net`,
   `runtime/ohos/node`, many explicit `24.22.1` assertions). Either split per-target
   versions or re-pin/revalidate the whole OHOS stack first. Re-run `runtime/ohos/net`
   tests because its shim targets Undici 7.30.1 and 24.22.3 bundles 7.30.2.
4. Recheck `tooling/ios/specialize-runtime.py` exact-match edits and all `runtime/ios`
   compiler assumptions against the rebuilt NodeMobile; `runtime/ios/host/node_runner.cc:40`
   records a NodeMobile 24.22.1 fd-set bug — reassess whether 24.22.3 fixes it.
5. Optionally adapt the nodejs-mobile `build.yml` (macos-26 matrix, optional R2/sccache
   secrets) in a fork and run it from Actions.

## 5. Booking OhStory / VIP UI on iPhone without redoing work

### Current rc.4 wiring (HEAD 37a031e, committed)

- `runtime/ohos/package/prepare-inputs.py:103-110`: after `patch-dsh --target ohos
  --patches runtime/patches-rc4`, runs
  `runtime/vendor/oh-story/preinstall/ohstory_preinstall.py --dsh-prefix output/dsh
  --package …oh-story-dsh-0.1.35.tgz` before the `prepared-inputs.json` receipt; the receipt
  therefore covers the added files and `verify_inputs` accepts them.
- `runtime/vendor/oh-story/preinstall/ohstory_preinstall.py:7-18`: explicitly designed for
  Android and the **OHOS/iOS composed input prefix**. It installs the 646-file package as
  `node_modules/@oh-story/dsh` and adds `dependencies["@oh-story/dsh"]="0.1.35"` to
  `@deepseek-ai/dsh/package.json` (installation-owned bundle; no profile npm install needed
  on iOS). Reference identity and two patched file hashes are pinned at lines 34-47.
- `runtime/ohos/package/compose-runtime.py:356-358` verifies the rc.4 patch report from
  `runtime/patches-rc4`; lines 449-456 add the missing `node_modules/@oh-story/dsh` row to
  the dependency allowlist with its package hash (otherwise the composer drops it as an
  extra package). `composition.json` now `dshVersion=0.3.0-rc.4`,
  `lockSha256=f9bb9ef0…`, `nodeVersion=24.22.1`.
- `runtime/patches-rc4/series`: `dsh-go-rc4-android.diff`, then
  `ohos/dsh-go-rc4-ohos.diff`; pins `targetSets={android:[1 patch], ohos:[2 patches]}`;
  Android consolidated diff 205 files, OHOS/iOS diff 36 files. README states the OHOS/iOS
  chain was validated with Node 24.22.1 + npm 11.9.0 at rc.4.
- My Node 24.22.1 plugin test above used the same tarball and confirms the package installs
  and loads under rc.4 on this Node version. That test used a profile with an explicit
  `dependencies` entry from `dsh plugin add`, not the installation-owned route.

### The missing iOS seed (concrete gap)

- Android local launches (and OHOS, via the shared preload) seed the `web` profile from
  `runtime/boot/local-web.mjs:79-103`: on `dsh web`, if `profiles/web/.bundled-oh-story`
  does not exist, append `@oh-story/dsh` to `dsh.profile.bundles`, then write the 0600 marker.
  Safe profile `dsh-app-safe` is excluded.
- The only importer of `local-web.mjs` is `runtime/ohos/local-web-preload.mjs:8-10`, reached
  from `runtime/ohos/preload.mjs:17`. The iOS runner itself sets
  `process.platform='openharmony'` and deletes `WebAssembly` in `node_runner.cc`'s
  `--import` data URL (coupling iOS to the OHOS runtime path), so its condition **would**
  match — but `tooling/ios/specialize-runtime.py:269-273` intentionally removes
  `await import('./local-web-preload.mjs');` from the specialized preload. `docs/architecture.md:94`
  confirms “iOS 特化移除该启动入口”.
- Consequence: iPhone gets the OhStory package installed and accepted by plugin manager,
  but **the fresh `web` profile's bundles will not include `@oh-story/dsh`**, so it will not
  appear in the web sidebar until a seed path exists. The earlier
  `docs/mobile-integration/ohstory-preinstall-spike.md:185-187` assumption that “iOS preload …
  picks up the same hook” is contradicted by the current `specialize-runtime.py`.
- Smallest proposed fix (not yet tested; needs the macOS simulator CI):
  add an iOS-only main-thread preload module (e.g. `runtime/ios/local-ohstory.mjs`) that
  runs only when `process.argv[1]` is `…/node_modules/@deepseek-ai/dsh/lib/bin.js` and the
  command is `web`, initializes the default profile if absent (using
  `@deepseek-ai/dsh-app-boot`’s `initProfile`/`PROFILE_TEMPLATES`), appends `@oh-story/dsh`
  when `.bundled-oh-story` is absent, writes the marker, and leaves safe mode alone.
  In `specialize-runtime.py`, replace the blank removal at line 273 with an import of that
  module (e.g. `await import('../ios/local-ohstory.mjs');\n`) and add the file to the
  relocation/composer mapping near lines 264-279. Alternatively, if it is acceptable for
  iOS to also get `dsh-client-ui-exec-host`, the existing `./local-web-preload.mjs` /
  `local-web.mjs` path can be retained with a one-line change — but the authors removed it
  deliberately, so a reduced iOS-only seed is safer.
- Acceptance: fresh iOS home boot manifest includes `@oh-story/dsh`; removing it and
  relaunching does not re-add it; `dsh-app-safe` never contains it; an existing profile's
  other fields are preserved.

### VIP UI is reusable as-is

The VIP connector added by `0dc15b5` is cross-platform Flutter/Dart, not Android-only:
`app/lib/state/vip_gateway_state.dart`, `app/lib/ui/providers/vip_gateway_page.dart`,
`packages/dsh_client/lib/src/vip_gateway_api.dart`, `providers_page.dart`. A scan found no
`Platform.isAndroid`/iOS gate in these files. It talks to the active engine through the
shared Dart client and uses `dart:io HttpClient` for HTTPS directory/credential operations
(default gateway `https://api.rongsunai.com`); the key is stored through the engine and
never returned to the UI. On iPhone it should build and ship without a separate VIP UI or
keyring plugin. Remaining work is runtime validation on the iOS simulator (HTTPS network
entitlement/ATS and the DSH settings/credential API round-trip), not a rewrite.

### OhStory execution limit on iPhone

Installing/showing OhStory is one step; its generation skills are Python scripts (Seedream
adapter etc., Python 3.9+). The main iOS NodeMobile runtime has no Python, no WebAssembly and
no child processes (`node_runner.cc` deletes `WebAssembly`; `docs/architecture.md:67`), and
the compose call in `tooling/ios/prepare-engine.sh:105-109` does not pass `--python-bundle`
— `compose-runtime.py:485-486` only includes a Python bundle when explicitly passed. The
iOS design routes `gh`, `python3`, `pip` to the optional iSH Linux guest
(`tooling/ios/guest-specialization.py:10-16`). So without a built/embedded and working
`DshGuest.framework` iSH guest with Python (and ffmpeg/libass for video/subtitle paths),
the OhStory workbench may open while its generation skills fail. Validate this on the
simulator/device before promising full OhStory on iPhone; it is independent of Node 24.22.1.

## 6. Build/test workflow reality

- **Apple compile requires macOS**: `tooling/ios/build-engine-native.sh` needs `xcrun`, Xcode
  SDKs and libc++; `ios-compile.yml` runs `compile` and `engine` on `runs-on: macos-26`
  with `DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer`, Flutter 3.47.7;
  `engine` has a 120-minute timeout and also runs the simulator engine regression.
  `prepare-engine.sh` itself downloads `NodeMobile.xcframework`, NodeMobile headers,
  Node 24.22.1 host Node, and addons; only then can `build-engine-native.sh` run.
- **Existing private Actions repo is available.** `gh auth status` shows the logged-in
  account `PROGRAMNOL` (no token printed). `PROGRAMNOL/ibiyer-mobile` is a private,
  non-fork repo with active workflows including **“iOS compile”** and “iOS guest”.
  Run `51127859056` (workflow “iOS compile”, `createdAt 2026-12-22T17:49:38Z`, head
  `eebb51fe`, snapshot of `feat/ibiyer-rc4-mobile @37a031e`): rechecked at ~02:05 +0800,
  `phone-protocol` succeeded; `compile` was in progress (`Compile for the simulator`
  succeeded, device build in progress). `engine` was still in progress but **not green**:
  “Compile iSH and its N-API owner for the simulator and device” showed `failure`; after
  the native compile steps were skipped, “Check whose file descriptors a stop closes”,
  “Check the engine comes back from the heap limit” and “Check images on Apple's decoder,
  through the real store” also showed `failure`; “Run the engine inside the app” was still
  running. Logs are not available until a job completes, so the cause cannot be attributed
  to Node 24.22.1 vs 24.22.3 from this run alone — inspect the CI logs when complete. The
  workflow states compile needs no secrets; signing/TestFlight is separate. Pushing a
  branch to that repo and running `workflow_dispatch` is the practical Mac route; **nothing
  was pushed or dispatched by this task.**
- Runs on Linux (and were done): Node 24.22.1 behavior checks, rc.4 Node tests with the
  Android-verified prefix, `tooling/ios/test-channel-contract.py`, guest-admission test,
  rc.4 OHOS patch report/compose setup (root reported the real iOS compose succeeded on
  Linux). Not valid on Linux: Swift typecheck, xcodebuild, `build-engine-native.sh`,
  `xcrun simctl` engine smoke, iSH framework builds, device installs, real NodeMobile
  execution. `prepare-engine.sh` can run its download/compose part on Linux x86_64, but its
  output goes to the ignored `app/ios/Engine/` and the rest needs a Mac.
- Do not conflate WSL tests with the phone: our Node binary is Linux x64 glibc with JIT
  optionally off; NodeMobile is an iOS arm64 fork with its own fd-tracking quirks.

## 7. Unknowns / risks / no-go signals

- **No concrete Node 24.22.1 incompatibility found in these checks**, but real NodeMobile
  24.22.1 execution on an iOS simulator/device (with dsh-go's rc.4 OHOS patch set and iOS
  specialization) remains unverified until the macOS CI run passes. If it fails, capture
  the failing module and check whether it is NodeMobile-specific rather than Node-version
  specific.
- Security caveat: Node 24.22.1 lacks the 24.22.3 http2/TLS/http fixes and undici 7.30.2.
  If security cannot accept that, Option B is required before iPhone release; all version
  pins shared with OHOS must be handled (see §4).
- The OhStory seed missing on iOS (§5) is an actual functional blocker for “OhStory in the
  sidebar on first launch” until an iOS seed hook is added; preinstall alone is not enough.
- OhStory generation on iPhone needs iSH/guest Python; ffmpeg/libass still absent from
  Android r19 too. Do not sign off full OhStory flow on iPhone without guest validation.
- NodeMobile 24.22.3 xcframework was not built; only recipe patch-apply tested. Build
  times/compiler cache/resources on private macOS runners unknown. Node 24.22.3's
  `process.versions.node` will satisfy engines; no ABI break expected for N-API (both napi 10)
  but must compile hosts against new headers.
- CI run status may change; re-read `gh run view 51127859056 -R PROGRAMNOL/ibiyer-mobile`
  before acting on it.

### No-go signals for this task

- Treating `engines.node` as a runtime gate on iPhone and blocking the rc.4 build until
  NodeMobile is rebuilt, even though rc.2/iOS has shipped against the same range and all
  rc.4 checks pass on 24.22.1.
- Setting `engine-strict=true` for the DSH lock install (would make npm reject Node 24.22.1),
  or changing `composition.json.nodeVersion` to 24.22.3 while the actual Node/NodeMobile is
  24.22.1 (prepare-inputs will correctly reject it).
- Declaring iPhone OhStory done after only installing the tarball: without an iOS profile
  seed the bundle is not selected; without iSH Python the skills can’t run.
- Treating Linux Node tests as an iOS proof, or treating iSH as a drop-in replacement for
  NodeMobile.

## 8. Scratch evidence index

- `.tmp/ios-rc4-spike/SHASUMS256-v24.22.1.txt`, `index.json`,
  `node-v24.22.1-linux-x64/bin/node`
- `.tmp/ios-rc4-spike/boot-{node-24.22.1,node-24.22.3,jitless-node-24.22.1}/`
- `.tmp/ios-rc4-spike/plugin-node-24.22.1/`
- `.tmp/ios-rc4-spike/tests-node-24.22.1/targeted.tap`,
  `recheck-skill-24.22.1/tap.txt`, `recheck-skill-24.22.3/tap.txt`
- `.tmp/ios-rc4-spike/npm-ci-probe.log`, `pnpm-11.28.5/`
- `.tmp/ios-rc4-spike/CHANGELOG_V24.md`
- `.tmp/ios-rc4-spike/nodejs-mobile-fork/{README.md,BUILDING.md,build.yml,cut-release.yml,verify-patches.yml}`
- `.tmp/ios-rc4-spike/nodejs-mobile-recipe/` (recipe branch) and
  `.tmp/ios-rc4-spike/nodemobile-out-v24.22.3/` (v24.22.3 source, not built),
  `nodemobile-prepare-v24.22.3.log`
- `.tmp/mobile-integration/upstream-rc4-prefix/` (pristine official rc.4),
  `.tmp/mobile-integration/upstream-rc4-verify-prefix/` (official rc.4 + consolidated
  Android patch)

No product source was modified by this task; only this note and files under
`.tmp/ios-rc4-spike/` were written. The ephemeral ext4 test homes were removed.
