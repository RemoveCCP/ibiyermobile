# Ibiyer mobile delta audit (task-2)

- **Audit date:** 2026-12-22 (UTC+8)
- **Owner:** `delta-audit` (shared task task-2)
- **Deliverable status:** static, read-only audit of product source. **No Android or iPhone test was executed for this note.** Everything in the acceptance section is a test *to run*, not a result.
- **Output rule respected:** only this file was written. Product trees (`ibiyer-mobile/` except this file, and `C:\Users\zzj20\dsh030-merged`) were treated as read-only.

## 0. Snapshot pins, method and caveats

| Name | Exact pin | Use here |
|---|---|---|
| **DSHGO** | `ibiyer-mobile/` = `ccch1mneyyy/dsh-go` **main `1476978dae1708bf97ce7c4e4b461b11deaa5e94`** (2026-12-22T13:32:34Z, "feat(hive): 接入 WebDSH 与官方 DSH Desktop…") | Phone-side source of truth for paths/line numbers. |
| **IBIYER** | `C:\Users\zzj20\dsh030-merged`, branch `build/ibiyer-macos`, HEAD **`be561049fcec1e1bf17083a1d60ca00b0185ca32`** | Ibiyer 0.3.0-rc.4 fork, custom overlays and vendored plugins. |
| **UPSTREAM-RC4** | `deepseek-ai/deepseek-harness` tag `dsh-v0.3.0-rc.4` = **`22a53e17f6b4c38096bfa655da76c46f2f9887b3`** | Baseline for the overlay delta. |
| Oh Story tarball | npm `@oh-story/dsh@0.1.35` tarball SHA-256 **`f14a4029befd80e5939cfbc21715e310b53d7cf0132bd5b111dde69da95161cf`** (downloaded/checked during this audit) | Matches `IBIYER/apps/desktop/vendor/ibiyer-plugins/README.md:11`. |

Method: (1) read source/tests/docs; (2) compare IBIYER's git tree with UPSTREAM-RC4's git tree by blob OID (`git ls-tree -r`), giving a content-hash delta list; (3) unpack the official npm Oh Story tarball and diff it byte-wise against the vendored copy; (4) fetch GitHub metadata (tags, release list) where version facts mattered. `git` line endings produce CRLF warnings only in the temp diff; no source was replaced.

**Version-drift note.** The reviews under `.tmp/reviews/dsh-go-fetch` were fetched at the older `db66879` snapshot. The lead then supplied the extracted 1476978 tree. All DSHGO citations below were re-taken from that 1476978 working tree. I checked the version-critical places and they did **not** drift: `runtime/build-runtime.sh` still pins DSH `0.3.0-rc.2`, Node `24.22.3`; `runtime/ohos/package/composition.json` still pins DSH `0.3.0-rc.2` / Node `24.22.1`; `tooling/ios/prepare-engine.sh` still pins NodeMobile `24.22.1`. The new commit's diff is hive / agent-host / WebDSH integration, not an engine upgrade. Do not use the old `.tmp` file for line numbers; use the paths below.

Path abbreviation used below: `DSHGO/…` = `C:\Users\zzj20\Documents\deepseek-harness\default-workspace\ibiyer-mobile\…`; `IBIYER/…` = `C:\Users\zzj20\dsh030-merged\…`.

---

## 1. Bottom line (the things that decide the release)

| # | Finding | Consequence |
|---|---|---|
| **G1** | **dsh-go is still on DSH 0.3.0-rc.2, Ibiyer is on 0.3.0-rc.4.** `DSHGO/runtime/build-runtime.sh:44-46` and `DSHGO/runtime/ohos/package/composition.json:4-5`; Ibiyer `IBIYER/package.json:3`. Oh Story `0.1.35` requires `engines.dsh: >=0.3.0-rc.4 <0.3.1-0` (`IBIYER/apps/desktop/vendor/ibiyer-plugins/oh-story/package.json:34-37`), and DSH's plugin manager checks that range before install/activation (UPSTREAM-RC4 `packages/boot/plugin-manager/src/versions.ts`, `tools.ts:89`; DSHGO tests `plugin-compatibility-*.test.mjs`). | **Hard blocker for the first release.** The embedded engine must become rc.4 (or a verified rc.4-based Ibiyer build) on **both** Android and iOS. This is an engine migration plus a rebase of dsh-go's 151-entry patch chain, not a version-string bump. |
| **G2** | **iPhone NodeMobile is below rc.4's declared Node range.** iOS uses NodeMobile `24.22.1` (`DSHGO/tooling/ios/prepare-engine.sh:16-18`, `DSHGO/runtime/ohos/node-version.json`, `app/ios/README.md:45`), while Ibiyer rc.4 root requires `^24.22.3 || >=26.13.1` (`IBIYER/package.json:9`). Lead-verified: the latest 24.x release is `v24.22.1-0`, the latest 26.x is `v26.12.1-0`, no NodeMobile `24.22.3` package exists, and the presumed `v24.22.3-0` URL is 404 (https://github.com/fogtape/nodejs-mobile/releases). Note: Oh Story's own `engines.node` is only `>=24.0.0` (`oh-story/package.json:35`); its README's 24.22.3+/26.13.1+ line (`oh-story/README.md:16`) aligns with DSH root, not with a stricter plugin range. | **Blocker for iOS** unless a NodeMobile rebuild reaches ≥24.22.3 / ≥26.13.1, or an explicit tested engine-relaxation/compat argument is accepted. **Do not assume 24.22.3 can simply be downloaded.** NodeMobile is also `--jitless` with a 256 MB old-space cap (`app/ios/README.md:45-46`). |
| **G3** | **"VIP model discovery" is a gateway feature, not just commit `b46bbb49`.** The 45-line commit is the last fallback inside a custom client-model-directory subsystem (`modelDirectoryURL`, `/v1/client/models`, declared metadata, three protocol routes, gateway settings UI). See §2.4. | Must port the host + client pieces together (or build an equivalent native connect flow). A stock rc.4 install will not call `/v1/client/models`, and its picker does not know the fork's model metadata fields. |
| **G4** | **Ibiyer's gateway UI requires a "system" credential store.** `gateway-connection.ts:39-41` refuses unless `describeCredential(...).storage === 'system'`; Ibiyer adds `dsh-credentials-keyring`, which uses native `@napi-rs/keyring` (`IBIYER/packages/credentials/credentials-keyring/src/index.ts:7`). DSHGO has **no** `systemStorage` provider (`systemStorage`/`credentials-keyring` absent from `DSHGO/runtime`, `app`). | On Android PRoot and iOS NodeMobile the gateway connect screen will fail with "secure storage required" unless a phone-backed provider with `systemStorage = true` is added (Keystore/Keychain bridge) **or** the flow is changed. This is a real porting item, not configuration. |
| **G5** | **Oh Story's four workbenches are an official DSH Web client plugin** (`package.json` `dsh.client.platform: "web"`, `:67`; README `:38`: "四个工作台都跑在官方 DSH Web 会话里"). | They surface in **dsh-go's web mode** (official DSH Web inside the app WebView, with phone layout), **not** in dsh-go's Flutter-native chat. Native mode can still use Oh Story's skills/tools by typing `/short-drama` etc., but has no canvas/editor/game views. |
| **G6** | **Media pipeline prerequisites are platform-specific.** Short-drama scripts are Python 3.9+; final edit needs `ffmpeg`/`ffprobe` + libass. Android bundles Python 3.12.15 but **not** ffmpeg (`build-runtime.sh:55-56, 500-503`); iOS has **no Python/ffmpeg by default** — it needs the optional iSH Alpine guest and `apk add` (`docs/guide/zh/03-engine-hosts.md:13-30`). | iPhone Seedream/short-drama work requires iSH + Python + ffmpeg installed on-device; Android requires `apt-get install ffmpeg` once. Verify `ass`/`subtitles` filters on each distro. |
| **G7** | **Remotion is optional, not part of the baseline.** `short-drama-edit/SKILL.md:57-70` and `assets/remotion/README.md:5-13`: default hard-subtitles/cards use `ffmpeg + libass` without Node/Remotion; Remotion is only for complex overlays/dynamic subtitle layout and needs `npm install` + a headless browser download. | Do not gate first release on Remotion, especially on iPhone. Force/accept `--screen-text-mode ffmpeg` or `off` as the supported phone path. |
| **G8** | **The patched Oh Story is not the npm tarball.** Only two files differ from official 0.1.35: `lib/client.js` (Ibiyer sidebar entry) and `provider_adapters.py` (Seedream URL). | On Android it fits the local `.tgz` import limits (32 MB packed/128 MB unpacked; `08-plugins.md:31-38`). **iOS has no local import entry** (`08-plugins.md:38`), so for a deterministic iPhone release it must be pre-bundled into the phone profile/runtime, or a distribution of the patched package must be made available through the plugin market route. |

---

## 2. Exact overlay inventory

### 2.1 Ibiyer fork vs upstream rc.4 — whole delta

Content-hash tree comparison (IBIYER `be561049` vs UPSTREAM-RC4 `22a53e17`): **3,527 changed paths: 3,217 added, 305 modified, 5 deleted** (26,020 upstream files vs 29,232 Ibiyer files). Area counts:

| Area | Changed paths |
|---|---:|
| `apps/desktop/vendor/**` (vendored plugins and assets) | 3,104 |
| `packages/client/**` (mostly custom React client packages) | 133 |
| `apps/desktop/**` non-vendor (desktop shell, packaging, installer, tests) | 118 |
| `packages/llm/**` | 31 |
| root / scripts / release / misc | 26 |
| `packages/boot/**` | 16 |
| `packages/credentials/**` | 16 |
| `packages/api/**` | 15 |
| `docs/**` | 13 |
| `apps/web/**` | 12 |
| `packages/sandbox/**` (Windows ACL fix) | 7 |
| `packages/session/**` | 6 |
| `packages/host/**`, `apps/desktop-host/**` | 5 each |
| everything else (`settings`, `test-support`, `core`, `bundle`, `.agents/notes`, `cli`, `preset`, `extensions`, `experimental`, root files) | smaller counts |

This is **not a small overlay**. The desktop shell is only one part; the fork also edits the shared DSH host and client packages. Appendix A lists the 81 non-test/non-doc `packages/**` source files and the app-level source files; everything else in those packages is tests, docs, locales, expected snapshots, or package metadata.

### 2.2 Vendored plugins — what Ibiyer ships, and what the phone needs

`IBIYER/apps/desktop/vendor/ibiyer-plugins/README.md:7-15` lists the delivered plugins; `IBIYER/apps/desktop/scripts/prepare-package-set.ts:222-226` and `IBIYER/apps/desktop/src/project-manager.ts:90, 190-207` are the desktop delivery mechanism. Current local directory sizes/counts:

| Directory | Version | Files / size | First mobile release |
|---|---|---:|---|
| `oh-story` | `@oh-story/dsh@0.1.35` | 646 files, 9.32 MiB | **Must ship** |
| `hyperframes` | `0.8.0-ibiyer.2` | 942 / 15.84 MiB | Not in this task's must-have list |
| `industry-research` | `0.3.29` | 131 / 1.32 MiB | Out of scope |
| `market-dashboard` | `1.4.0-ibiyer.1` | 195 / 3.57 MiB | Out of scope |
| `continuous-mode` | `1.13.2` | 48 / 0.92 MiB | Out of scope |
| `dsh-im` | `5.11.0` | 532 / 28.00 MiB | Out of scope |
| `ds-bot` | `0.4.15` | 443 / 26.44 MiB | Out of scope |
| `dsh-market`, `manju`, `workbuddy-preview` | legacy | 169 / 16 / 11 files | **Not delivered any more** (`vendor/.../README.md:19`) |

Desktop delivery facts that are **not** phone code: `README.md:11-15` records local patches/guides; `prepare-package-set.ts:171-185` re-packs `@deepseek-ai/dsh` to advertise bundled plugins as dependencies; `project-manager.ts:178-211` creates the desktop profile, appends bundles once and remembers them in `ibiyerBundledPlugins`; `bundledPluginDirectories()` (`prepare-package-set.ts:222-226`) applies only to desktop build profile `ibiyer`. The **idea** (pre-installed, user-disableable bundles recorded in the profile) is reusable; the Electron code is not.

### 2.3 `@oh-story/dsh@0.1.35` exact contents and local changes

- Package identity: `IBIYER/apps/desktop/vendor/ibiyer-plugins/oh-story/package.json:2-4` (`@oh-story/dsh`, `0.1.35`); `engines`: `node >=24.0.0`, `dsh >=0.3.0-rc.4 <0.3.1-0` (`:34-37`); `dsh.bundle.patch: ./cordis.patch.yml`, `dsh.client.inject` 7 official client packages, `dsh.client.platform: "web"` (`:53-68`). `cordis.patch.yml` is only an `insert` of row `oh-story`.
- Official tarball SHA-256 matches the vendor README. Byte diff vendor vs official tarball = **exactly 2 modified files, 14 insertions / 1 deletion** (checked with `git diff --no-index`), so no hidden third patch:
  1. `lib/drama/skills/short-drama-produce/scripts/provider_adapters.py` — Seedream URL-result acceptance (§2.4).
  2. `lib/client.js` — added Ibiyer sidebar entry (commits `bc6c0718`, `895bff24`).
- Sidebar entry behaviour (read from the minified `lib/client.js`): injects `uiWorkspace`, calls `startSession(undefined, { prompt: "/short-drama", whenDraftExists: "append" })`, registers `main` and `sidebar.panellist` id `oh-story-sidebar-entry`, **order 60**, label `Oh Story`. The required upstream rc.4 services exist in UPSTREAM-RC4: `packages/client/ui-workspace/src/client/contract/slots.ts:309` (`startSession(workspaceId?, options?: StartSessionOptions)`), `packages/client/ui-workspace/README.md:126` (prompt / whenDraftExists semantics), and the `sidebar.panellist` slot (`packages/client/ui-plugin-manager/src/client/index.ts:186-198`). **No further Ibiyer host patch is required for the sidebar entry.**
- Four workbenches and bundled skill versions (`oh-story/README.md:7-12`): Oh Story 0.13.4 (14 skills), Drama Skills 0.14.2 (12 skills), NovelToGame 0.10.0 (5 skills), video-recap-skills 1.1.0 (2 skills). README:38 says they run inside official DSH Web and depend on native DSH sessions/models/permissions.
- Dependencies: `oh-story`'s `package.json` has no runtime `dependencies`, only peer deps on DSH packages; the vendor directory is entirely prebuilt npm output. No native Node addon is in this package; its Python is stdlib-only for the short-drama scripts (static import scan: `edit_tool.py` and `provider_adapters.py` import only stdlib).
- Local dependency on skills: `/short-drama` etc. only appear in a session mode that loads plugin skills (`Standard` / `PTC`; **not** `Minimal`) — `oh-story/README.md:84`.
- Desktop pinning of sidebar order lives in `IBIYER/packages/client/ui-sidebar/src/client/index.ts:56-69` and only activates when `DSH_CLIENT_BUILD_PROFILE === 'ibiyer'`; it pins `plugins`/`schedules` ahead of other entries but does not gate Oh Story's own entry.

### 2.4 Seedream URL-result support (independent of the DSH fork)

File: `IBIYER/apps/desktop/vendor/ibiyer-plugins/oh-story/lib/drama/skills/short-drama-produce/scripts/provider_adapters.py`.

- Commit `936898aa` ("fix(desktop): accept RongSun Seedream image URL results in Oh Story").
- The `openai-image` request posts to `${OPENAI_BASE_URL}/images/generations` (`:1822-1834`; env defaults at `:32` `OPENAI_BASE_URL=https://api.openai.com/v1`, `:1781-1783`; model from `OPENAI_IMAGE_MODEL` at `:908`).
- Patch (`:1835-1847`): if the response has exactly one `data[]` item, exactly one expected output, and `data[0].url` is a string, it returns `_download(job, data[0]["url"], targets[0], provider="openai-image")` instead of failing. Upstream's `b64_json` branch remains immediately below (`:1848-1860`).
- `_download` (`:1535-1582`) enforces `https` only, streams with a 180 s timeout, caps at `MAX_OUTPUT_BYTES`, rejects empty output, and validates magic/type via `_validate_media_content`. No new dependencies. Note that `url`-only is accepted only for one output; multi-image URL responses still fail upstream's shape check.
- This patch is **portable verbatim** to any platform that can run the plugin's Python worker (Android bundled Python; iPhone via iSH). It does not depend on the DSH gateway fork at all.

### 2.5 "VIP model discovery" — actual dependency set

`b46bbb49` ("feat(gateway): discover VIP overseas chat models without capability metadata") changes only `packages/llm/llm-pi-ai/src/discovery.ts` and its test, and it is a fallback *inside* the fork's custom `clientDirectory` discovery. That discovery itself is part of the gateway/model-directory work across the fork. Key facts:

- `IBIYER/packages/llm/llm-pi-ai/src/discovery.ts` differs from upstream rc.4 by **+174/−19**. It adds `clientDirectory` mode, same-origin `modelDirectoryURL`, bounded error mapping (`KEY_EXPIRED`, `KEY_REVOKED`, `AUTH`, `QUOTA`, `PERMISSION`, `RATE_LIMIT`, `NETWORK`, `DISCOVERY_UNAVAILABLE`), directory schema `{schema_version: 1, version, data:[...]}` with `enabled`, declared `capabilities`, directory version persisted, plus the VIP fallback at **`:516-571`**. The fallback:
  - only for enabled entries with no `capabilities` at all and an array `supported_endpoint_types` (`:533-543`);
  - only ids matching `^(claude|gpt)([-_.]|$)` (`:548`); Seedream/media ids are deliberately excluded;
  - maps `openai` → `openai-completions`, else `openai-response` → `openai-responses` (`:549-550`);
  - synthesizes declared `capabilities`: api, text+image input, effort levels low/medium/high, default high (`:557-569`).
- Same host feature also touches `IBIYER/packages/llm/llm-pi-ai/src/{config,catalog,adapter,index,stream}.ts` + `package.json` (e.g. `config.ts` profile fields `modelDirectoryURL`/`modelDirectoryVersion` with same-origin HTTPS validation; `catalog.ts` explicit directory snapshot ownership; adapter/stream metadata carrying), and `IBIYER/packages/llm/llm/src/{types,index,error}.ts` (new model facts `recommended`/`supportsTools`/reasoning defaults + failure codes).
- Metadata travels to the picker via `IBIYER/packages/api/settings-controller/src/{models,types}.ts`, `IBIYER/packages/api/session-controller/src/{catalog,types}.ts`, and `packages/core/agent` model-selection edits; the design is recorded in `IBIYER/.agents/notes/implemented/feature/2026-10-27-gateway-model-picker.md`.
- **Client/UI and wiring** (new files unless noted):
  - `IBIYER/packages/client/ui-settings-models/src/gateway-catalog.ts` — constants `GATEWAY_PROVIDER = 'ibiyer-gateway'`, routes `ibiyer-gateway` (openai-completions, baseURL `${origin}/v1`), `ibiyer-gateway-responses` (openai-responses, `${origin}/v1`), `ibiyer-gateway-messages` (anthropic-messages, `${origin}`), env ref `IBIYER_GATEWAY_API_KEY`, `modelDirectoryURL = ${origin}/v1/client/models`, and materializes each discovered `models[]` entry (`:6-61`).
  - `.../src/client/gateway-connection.ts` — `connectGateway`: checks key format, requires `describeCredential(IBIYER_GATEWAY_API_KEY)` with `storage === 'system'` (`:39-41`), calls `operations.discoverModels(ns, { clientDirectory: true, baseURL: `${origin}/v1/client`, api: 'openai-completions', ... })` (or existing route; `:45-53`), stores the credential (`:78-87`), writes the three provider routes (`gateway-catalog.ts:24-63`). Empty directory/existing route/key errors are handled.
  - `.../src/gateway-refresh.ts` — startup refresh reads `IBIYER_GATEWAY_API_KEY` from system storage and re-discovers when gateway routes already exist (`:24-53`).
  - `.../src/index.ts:30-51` — host Loader entry reads `gateway: { origin, displayName }`, validates origin (HTTPS or loopback, no path/query/credentials; `:15-27`), and runs the refresh; `.../src/client/GatewaySection.tsx`, `ModelsSection.tsx`, `operations.ts`, locales, etc. render the gateway settings section.
  - `IBIYER/packages/client/ui-model-selection/src/client/{directory.ts,service.ts,ModelSelect.tsx,locales.ts,ModelSelect.module.css}` — Recommended/All/Recents filters, metadata, recovery row; other UI files in `ui-chat`/`ui-conversation` mix gateway wiring with unrelated brand/compliance changes (e.g. `GeneratedContentNotice.tsx`), so do not blindly copy whole packages without auditing.
  - `IBIYER/packages/api/settings-controller/src/credentials.ts` — credential `describe`/storage plumbing used by the gateway flow.
- **Credential provider**: `IBIYER/packages/credentials/credentials-keyring/` is a new package (`systemStorage = true`, uses `@napi-rs/keyring`; `src/index.ts:7, 52-56`), plus `packages/credentials/credentials/src/{index,types}.ts` changes for `systemStorage`. Not usable on iOS NodeMobile; PRoot Linux has no desktop secret-service in the phone runtime.
- **Desktop-only wiring**: `IBIYER/apps/desktop-host/gateway.patch.yml:15-27` (replaces credentials with `@deepseek-ai/dsh-credentials-keyring`, sets `ui-settings-models.config.gateway = {origin: env DSH_DESKTOP_GATEWAY_ORIGIN, displayName: '榕晟 AI (rongsunai)'}`, disables telemetry/feedback), `apps/desktop-host/src/gateway-deployment.ts:5-12` (needs `DSH_DESKTOP_PUBLIC=1`, `DSH_DESKTOP_GATEWAY_ORIGIN`, `DSH_DESKTOP_GATEWAY_MODEL`), and `apps/cli/src/profile-boot.ts` + `packages/boot/plugin-manager/src/index.ts` (excluded-bundle policy). These env names are Electron-host conventions, not a dsh-go interface.
- **Account is separate**: the Hangzhou/RongSun account login (`apps/desktop/src/hangzhou-account.ts`, `hangzhou-deployment.ts`, Tauri/Electron welcome code) does not create the gateway API key or model profiles. The user enters a key in "设置 → 模型"; account and model keys are deliberately separate (`IBIYER/apps/desktop/README.zh.md:46-54`). Therefore the phone does **not** need the Electron account login just to get VIP discovery; it **does** need a way to enter and store an `IBIYER_GATEWAY_API_KEY` (or equivalent) and configure `{origin, displayName}`.

**Minimal viable first-release reading.** Two viable shapes:
- **A — full gateway feature:** carry the fork's host packages (`llm`, `llm-pi-ai`, `settings-controller`, `session-controller`, `core/agent`) and client bundles (`ui-settings-models`, `ui-model-selection`, picker shell), plus a phone credential provider, then let web mode show the Ibiyer gateway settings section. Highest fidelity, largest package/build effort.
- **B — native VIP connect:** port only the host directory discovery (the subset of `llm-pi-ai`/`llm` plus settings/session metadata if needed) and add a dsh-go-native "VIP gateway" connect screen that calls discovery with `clientDirectory: true` and writes the same three provider routes + credential. Fewer UI packages; still requires host schema/dependency work and a careful model-metadata mapping, and stock DSH Web's picker will not show all Ibiyer metadata unless the client packages are built too.

Either way, **the 45-line fallback alone is insufficient**.

### 2.6 Other fork changes — classify before copying

- **Brand / compliance / telemetry / account UI** (not needed for the three must-haves): `packages/client/ui-brand-ibiyer/**` (new), `ui-chat` `GeneratedContentNotice.tsx` and related, `ui-settings-account/**`, `ui-settings-session-log/**`, `session-log-deepseek/**`, `product-analytics`, `product-telemetry-otel`, `ui-plugin-manager` branding, `web/src/boot-page.ts`, `apps/desktop` welcome/login UI/installer assets. Many branches are compile-time gated by `DSH_CLIENT_BUILD_PROFILE === 'ibiyer'` (e.g. `IBIYER/packages/client/ui-sidebar/src/client/index.ts:58`, `web/src/boot-page.ts:37`, `ui-settings-session-log/src/client/index.ts:26`). If the Ibiyer client packages are rebuilt for the phone, decide whether to build with that profile; otherwise these conditionals take the upstream path.
- **Official DeepSeek provider tweaks**: `llm-deepseek/src/{listed-catalog,listing}.ts`, tests — unrelated to VIP gateway but touch model listing; not required for VIP but likely shipped in a fork build.
- **Desktop/Windows-only**: `packages/sandbox/sandbox-windows-acl/**`; Electron `apps/desktop/src/**` (main/preload/welcome/update); installer/graphics; `apps/desktop-host` gateway patch. Do not port.
- **Profile/plugin-manager deltas**: `apps/cli/src/profile-boot.ts` and `packages/boot/plugin-manager/src/index.ts` add `excludedBundles` (so a distribution can hard-disable specific bundle layers). Not needed for Oh Story; may be useful for product policy. `plugin-manager` also has unrelated robustness fixes; not evaluated for mobile.
- **Architecture note:** dsh-go's runtime is built from **published npm** `@deepseek-ai/dsh@<version>` plus pinned per-file patches (`DSHGO/runtime/patches/series` has 151 entries: 99 common + 20 companion + 32 ohos/iOS; `pins.json` is only for `0.3.0-rc.2` — `TARGETS.md:5-7`), with strict byte hashes. Ibiyer's runtime is built from its **workspace packages** (`IBIYER/apps/desktop/scripts/pack-local-packages.ts` + `prepare-package-set.ts`) because its client changes are built React bundles, not tiny patches. Expect to either build the phone engine from Ibiyer's packed package family (then rebase dsh-go's mobile patches on top) or rebuild/mirror the needed Ibiyer packages. Copying source files over an upstream npm prefix is not sufficient for the client UI.

---

## 3. Reuse vs port matrix

| Item | Can reuse unchanged | Needs porting / change |
|---|---|---|
| Oh Story text/UI/skills and its 9.3 MB package | **Yes** — official 0.1.35 + two local file patches are self-contained once the engine is rc.4 | Install/bundle mechanism for phone; verify narrow WebView layout |
| Ibiyer sidebar entry (`lib/client.js`) | **Yes** — depends only on upstream rc.4 `uiWorkspace.startSession` + `sidebar.panellist` | Make sure the visible entry is reachable from dsh-go's collapsed "phone layout" sidebar |
| Seedream URL patch | **Yes** — one Python function/branch, stdlib-only | Place inside the installed plugin; verify on both platforms with real HTTPS URL |
| Ibiyer gateway discovery algorithm | **Yes as logic**, if built with its host packages | Host package build + client UI/metadata dependencies + credential system + profile config |
| Gateway settings React section | Only if the Ibiyer client packages are built and shipped | Phone credential provider (`storage:'system'`) or flow change; layout check in WebView; account login not needed |
| Android PRoot Ubuntu runtime, Node 24.22.3, bundled Python 3.12.15, pnpm 11.28.5, apt | **Yes** | Upgrade DSH from rc.2 to rc.4 + rebase patches; install ffmpeg; add plugin/profile |
| iOS NodeMobile shell, iSH Alpine guest, 256 MB heap, background model | Architecture is reusable | **NodeMobile version must rise to ≥24.22.3 or ≥26.13.1**; install Python/ffmpeg in iSH; iOS plugin bundle story |
| Desktop `credentials-keyring` | No — Electron `@napi-rs/keyring` dependency | Replace with Android Keystore/iOS Keychain backed provider or accept a different flow |
| Desktop Hangzhou account / login (`apps/desktop/src/hangzhou-*.ts`, welcome UI) | Not required for VIP discovery; separate feature | Only if mobile also needs RongSun account sign-in (out of scope of this audit) |
| Desktop packaging/profile (`project-manager.ts`, `prepare-package-set.ts`) | Concept only | dsh-go profile/engine packaging differs; adapt |
| Other 6 vendor plugins | Out of first-release scope | — |
| dsh-go Flutter-native UI | Existing native chat/providers | Cannot render Oh Story client plugin; optional native shortcut + `/short-drama` prompt only |

---

## 4. Platform prerequisites (verified vs to-verify)

### 4.1 Version matrix

| Need | Android (PRoot by default; direct/tawcroot variants exist) | iPhone |
|---|---|---|
| DSH engine | **rc.4 required** (Ibiyer `package.json:3`); DSHGO `build-runtime.sh:45` currently rc.2; DSHGO `README.zh.md:112` says rc.2 | same; DSHGO `composition.json:4` rc.2 — must become rc.4 |
| Node | `24.22.3` bundled (`build-runtime.sh:44-46`) — satisfies rc.4 `^24.22.3 || >=26.13.1` | NodeMobile `24.22.1 --jitless` (`prepare-engine.sh:16-18`, `runtime/ohos/node-version.json`, `app/ios/README.md:45`) — **below** rc.4 range; latest available NodeMobile releases are `v24.22.1-0` (24.x) and `v26.12.1-0` (26.x), so no simple download satisfies rc.4; heap cap 256 MB (`README:46`) |
| pnpm | `11.28.5` bundled (`build-runtime.sh:47-48`) for plugin installs | not a prerequisite for running the engine; plugin install is app/market mediated |
| Python | **3.12.15 bundled** via python-build-standalone (`build-runtime.sh:56-57, 500-503`; `rtbuild.py:1131-1139`); satisfies 3.9+ / 3.10+ | **none by default**; optional iSH Alpine guest: `apk add python3 py3-pip` (`03-engine-hosts.md:13-30`); guest must be installed + engine restarted |
| ffmpeg / ffprobe | **not bundled** — `UBUNTU_EXTRA` is only `tzdata ca-certificates git` (`build-runtime.sh:55`); install with `apt-get install -y ffmpeg`; needs network + storage | not bundled; inside iSH: `apk add ffmpeg` (verify availability/libass); Alpine guest is optional and must be installed |
| libass | required for default subtitles/text-card path (`short-drama-edit/SKILL.md:19, 57`); verify `ffmpeg -hide_banner -filters` contains `ass`/`subtitles` after install | same; if Alpine ffmpeg lacks libass, default subtitle/subtitle-only path must be disabled or Remotion used (not recommended on phone) |
| Python extras | short-drama scripts: stdlib only (scan of `edit_tool.py`, `provider_adapters.py`); video-recap advanced features need upstream pip packages / model weights (`oh-story/README.md:68-69`) | iSH `apk add python3 py3-pip`; same extras caveat |
| GUI | dsh-go Android WebView (official DSH Web) | dsh-go iOS WKWebView (official DSH Web) |

### 4.2 Android PRoot / Ubuntu specifics

- DSHGO runtime is Ubuntu Base 24.04.5 + bundled Node 24.22.3 + DSH prefix + pnpm + relocatable CPython, launched under PRoot (or direct/tawcroot) with `dsh web --patch /etc/dsh-app/dsh-web.patch.yml` (`build-runtime.sh:44-57, 500-503`; `rtbuild.py:1095-1122, 1781-1808`). `DSH_HOME=/root/.dsh` (`rtbuild.py:1052`), workspace `/root/workspace` (`:1125`).
- The profile overlay replaces `plugin-manager`'s whole config and sets `fallbackRegistries` [npmmirror, npmjs] (`rtbuild.py:1098-1110`). This does **not** prevent profile bundles such as Oh Story; it only means a custom `plugin-manager` config row in the profile is ignored while the overlay is used (`:1104-1106`). Oh Story's patch is an `insert`, so it composes.
- Python symlinks `/usr/local/bin/python3 -> /opt/python/bin/python3` when runtime includes Python (`rtbuild.py:1131-1135`). No additional pip install is needed for short-drama scripts; `py3-pip` is only for video-recap extras.
- ffmpeg is an Ubuntu package: `apt-get update && apt-get install -y ffmpeg` inside the guest. **Do not assume libass without checking.** The code path explicitly checks/uses `ass` filters (`short-drama-edit/SKILL.md:19`). If the installed ffmpeg has no `ass`/`subtitles`, default hard-subtitles cannot work; options are `--subtitles remotion`, `--overlay-renderer`, `--no-subtitles`, or `--screen-text-mode off` (`SKILL.md:19, 65-69`) — the first is not suitable for phone.
- PRoot vs direct/tawcroot can alter process/subprocess behavior; ffmpeg/Python subprocess spawning under the default active mode must be part of device acceptance (not tested here).

### 4.3 iPhone NodeMobile + iSH specifics

- iOS local engine: same-process NodeMobile 24.22.1 `--jitless`, first load lazily starts, ~160 MB uncompressed; stop→restart in place supported; heap `--max-old-space-size=256 --max-semi-space-size=4`; reaching the cap exits with code 70 while the app stays alive (`app/ios/README.md:45-46`). Background quickly pauses the engine; iOS 26+ can extend a running turn with `BGContinuedProcessingTask`; no APNs (`:47`). Long generations/renders must be done in foreground.
- Without optional iSH Linux: commands are handled by `just-bash` + engine Node Worker; **no Python/ffmpeg**. With iSH (`DshGuest.framework` built from `OpenMinis/ish-arm64`; `app/ios/README.md:27`) the shell is Alpine ash; only `/workspace` and private `/tmp` are mounted; "ordinary scripts" are handed to the guest, static `node script.mjs` still goes to the Node Worker, mixed guest commands or dynamically executed scripts are rejected (`app/ios/README.md:31-32`). Package availability is whatever is actually installed in the guest.
- Install recipe from dsh-go guide (`03-engine-hosts.md:13-30`): Settings → 本机引擎 → Linux 环境 → install → restart engine; then in local chat:
  ```sh
  apk add python3 py3-pip
  python3 --version
  python3 -m pip --version
  ```
  For Oh Story add ffmpeg/ffprobe: `apk add ffmpeg` (expected Alpine package; verify on the shipped iSH image). Installing modifies the Linux guest and requires a system-write approval (`:30`). Runtime does not include Python by default; absence or suspension changes what ordinary commands can do (`:20`).
- **No local `.tgz` plugin import on iOS** (`08-plugins.md:31-38`). For first release, pre-bundle patched Oh Story into the app's web profile (like Ibiyer desktop's bundled-plugin delivery). If using the catalog path, note dsh-go hides "web-only" plugins by default behind "显示网页版插件"; the heuristic is category/name based (`app/lib/state/plugins/plugin_market.dart:772-796, 1002`), and whether `@oh-story/dsh` is flagged is unknown. Android also has the 32 MB `.tgz` import, which would carry Ibiyer's patched package if published under a distinct file (import rejects same-name existing packages).

### 4.4 Browser / WebView / Remotion caveats

- Oh Story's client code runs in the **official DSH Web page**. DSHGO web mode embeds that page in the app's WebView, passes a launch token, and applies the "phone layout" by rebuilding on the setting (`app/lib/ui/web/local_web_screen.dart:23-57`; `docs/guide/zh/05-web.md:22-27`). This is the only place the workbench UI can appear.
- Game workbench preview: plugin host serves `/oh-story/game-preview/` with a CSP `sandbox allow-scripts allow-forms allow-modals allow-downloads` (+`allow-same-origin` when isolated), `'wasm-unsafe-eval'`, blob workers, and `frame-ancestors` limited to self/loopback (`oh-story/lib/index.js`, inspected strings `previewContentSecurityPolicy`). It needs WebView iframe/CSP/worker support; older Android WebViews or iOS content blockers may interfere. No static test substitutes for opening a real interactive-game project's `build/app/index.html` in the phone WebView.
- Video player uses `requestFullscreen` with a fallback notice; localStorage is used for workbench panel and welcome-guide persistence (`oh-story/lib/client.js`). Both are supported by modern WebViews; verify behavior in the in-app WebView.
- **Remotion is optional**: `short-drama-edit/assets/remotion/README.md:5-13` says regular editing/color/mix/default subtitle burn-in does not depend on Node/Remotion; fallback modes are `--screen-text-mode ffmpeg` (only simple 字卡), `--screen-text-mode off` (skip complex panel overlays), external `--overlay-renderer`, or export to an external NLE. If used, Remotion needs `npm install` (Node/npm; code already ships in the skill), downloads a headless browser/compositor, uses `--concurrency=2` by default, and has its own license (`README.md:19-49`). On iPhone it would need Node/npm + Chromium inside iSH, which is not supported by dsh-go's NodeMobile path and is outside a sane first-release scope. On Android PRoot it is an optional experiment at best; do not gate acceptance on it.
- HyperFrames (the other Ibiyer bundled plugin) also has browser/FFmpeg download prerequisites; it is **not** part of this release's must-have set.

---

## 5. How Oh Story should surface on the phone

1. **Primary surface: dsh-go web mode** (official DSH Web UI in the in-app WebView) with **手机布局 enabled** (default per `05-web.md:22-27`). The four workbenches, Markdown editor, canvas, game preview, right-hand chat, model switcher and approvals are all native DSH Web components; they will show only there. Keep native Flutter chat as the normal entry for speed.
2. **Make the workbench entry obvious on a narrow screen.** Ibiyer added the pinned `Oh Story` sidebar entry precisely because upstream Oh Story only auto-opens a workbench when an existing project is opened. In web mode, the sidebar becomes a header menu button (`05-web.md:27`); the acceptance test must confirm "menu → Oh Story" is visible and clickable, opens/reuses a blank session, and pre-fills `/short-drama` without sending. If the phone layout hides it, add a native "Oh Story" entry that switches to web mode (or injects the prompt).
3. **Default session mode must be Standard or PTC** (not Minimal) so plugin skills load (`oh-story/README.md:84`). The Oh Story sidebar click fills the draft `/short-drama`; the user sends it. From an empty session, README says `/story`, `/short-drama`, `/novel-to-game quick`, `/video-recap` are the ways to create the first project file (`:84`).
4. **Bundle the patched package; don't rely on stock npm.** The upstream npm 0.1.35 lacks both Ibiyer patches. Recommended: pre-install Ibiyer's built tarball into the phone's `web` profile at image build time on Android and iOS, enabled by default and user-disableable (the desktop pattern). Keep MIT license/NOTICE; keep version pinned. If publishing a patched package instead, use a new name/version while preserving the `engines.dsh` contract and keep a single canonical source to avoid two `@oh-story/dsh` packages in one profile.
5. **Native surface limits (be explicit in product copy):** dsh-go Flutter UI does not host DSH web client plugins. In native chat, a user can still type `/short-drama` / `/story` and have the agent create files, because skills/tools are host-side. There is no native Markdown workbench, infinite drama canvas, game preview pane, or video workbench; those require web mode. Optional native entry can jump to web mode for the full workbench. Do not promise native parity.
6. **iPhone media work needs a preflight/guidance card.** Since iSH is optional and Python/ffmpeg are not there by default, Oh Story media tools should fail with a clear "install Linux environment, then `apk add python3 ffmpeg`, then restart engine" message (existing dsh-go error surfaces may already do this at the OS-spawn boundary, but acceptance should verify). Android similarly needs a one-time `apt-get install ffmpeg` guidance for edit; generation alone needs only Python.
7. **Responsive caveat:** the workbench was built for a desktop browser (three-pane files+editor+chat, infinite canvases). DSH Go's phone layout only reflows the DSH shell; whether Oh Story's own components handle 360–430 dp widths is untested and is a major UI acceptance item. Plan for landscape/zoom/pinch guidance if needed; do not claim "mobile-ready workbench" until screenshots on real devices pass.

---

## 6. Acceptance checklist — physical phone, PC powered off

### 6.0 Gate rules (apply to every test below)

- **Hardware:** physical Android 8+ arm64 phone and a physical iPhone on iOS 15+ (signed build; TestFlight/enterprise/self-signed IPA accepted). No emulator/simulator for sign-off.
- **PC off:** the development PC must be physically powered off/unplugged during the test; no `adb`, no USB tethering, no port forwarding, no LAN SSH to the PC. Configure the app host to **本机** and remove/avoid saved remote hosts (or disable "connect last host"). No remote DSH/SSH/Relay host may appear in any run.
- **Networks:** one full pass on **carrier cellular data with Wi-Fi off**, and one full pass on **home Wi-Fi with the PC still powered off**. Record Wi-Fi SSID/carrier name, not IPs, in evidence. All external calls are the phone's own internet (RongSun gateway, DeepSeek/VIP chat provider, image generation).
- **Build-under-test identity:** record app version/build, APK/IPA SHA-256, engine DSH version, Node version, runtime revision, `@oh-story/dsh` version + installed file checksums (esp. `provider_adapters.py` and `lib/client.js`), device model/OS build, date/time, tester.
- **Evidence per checkpoint:** screen recording of the whole flow plus timestamped screenshots; exported DSH Go diagnostics/engine logs; any command output and file listings; generated image/video files with SHA-256 + on-phone preview; redact keys/tokens/cookies and never screenshot the secret field with a value. All evidence stored with the test record, not in product source.
- **No mock-only sign-off:** real gateway/paid calls are required for VIP chat and Seedream; local stubs can only cover negative/edge logic (separate section 6.4).
- **Never accept "works on PC" as phone evidence.** dsh-go docs say PRoot/direct-launch/iSH/iOS background items need real-device validation and desktop tests or CI cannot replace it (`DSHGO/docs/architecture.md:267-268`); same applies here.

### 6.1 Common preflight A — Android (run in DSH Go local terminal/agent inside the phone)

```sh
# engine & runtime identity (expect rc.4 after the required upgrade)
cat /etc/dsh-app/runtime.json
node -v                # expect v24.22.3 (or newer within the chosen runtime)
python3 --version      # expect Python 3.12.15 from the bundled runtime
pnpm --version         # expect 11.28.5
```

Expected: `runtime.json` has `"dshVersion":"0.3.0-rc.4"`, `"nodeVersion":"24.22.3"` (or the recorded replacement), Python 3.12.15. Before the upgrade this file says rc.2 — that is a fail, not a pass.

### 6.2 Android P0 tests

| ID | Action / command | Expected (pass) | Evidence required |
|---|---|---|---|
| **A-01** | Clean-install the app; install local environment; open host **本机**; PC off, Wi-Fi on. | Engine starts without PC/remote; host indicator = 本机; no saved remote used. | Recording; 本机 engine screen; engine log start lines. |
| **A-02** | Run 6.1 commands. | rc.4 DSH + Node 24.22.3 + Python 3.12.15. | Terminal screenshots/captured output + runtime.json. |
| **A-03** | `apt-get update && apt-get install -y ffmpeg`; `ffmpeg -hide_banner -filters \| grep -E ' (ass\|subtitles) '`; `ffprobe -version`. | apt succeeds on phone data/Wi-Fi; `ass` and/or `subtitles` filter exists for the default subtitle route; ffprobe present. Record installed version and whether libass exists. | Command transcript, package version, apt log; if `ass` missing → fail P0 default subtitles; record as blocker/degraded mode. |
| **A-04** | Settings → Plugins (or web settings → Plugins): confirm `@oh-story/dsh 0.1.35` installed & enabled. Inspect installed `provider_adapters.py` for `_download(job, data[0]["url"]` and `lib/client.js` for `oh-story-sidebar-entry`; hash both. | Both Ibiyer patches present in the running profile (not stock npm). | Plugin page screenshot, grep output/hashes, profile manifest / plugin list export. |
| **A-05** | Switch to web mode; menu → Oh Story; confirm it opens a blank/reused session with `/short-drama` prefilled (unsent). Create/reopen a project so the 4 workbenches show; switch among 小说/短剧/互动游戏/视频解说. | Entry visible in narrow layout; prompt prefilled; workbench UI renders without fatal errors; capture 4 screens; desktop-only controls noted. | Video + screenshots per workbench, especially portrait. |
| **A-06** | **VIP discovery:** open Models settings (gateway section if using Ibiyer client, or native VIP connect flow); enter a real RongSun gateway API key; connect; inspect resulting providers/models. | Discovery calls `GET https://api.rongsunai.com/v1/client/models` (clientDirectory); models with **no `capabilities.api`** but `supported_endpoint_types` including `openai` for `claude-*`/`gpt-*` are listed under ibiyer-gateway; only enabled entries; `doubao-seedream-*` is NOT offered as chat; explicitly declared capability records are respected. Directory version persisted; saved connection survives app/engine restart. | Screen recording of connect; raw directory JSON excerpt (key redacted) showing endpoint-only entry; model list screenshot; provider settings JSON with `modelDirectoryURL`, 3 gateway routes, `IBIYER_GATEWAY_API_KEY` credential ref (no secret); engine log of discovery request; restart replay. |
| **A-07** | Send a real chat turn using one VIP model discovered in A-06 (e.g. a Claude/GPT VIP id from the directory; if reasoning effort selector shows, pick one). | Assistant reply arrives; model id appears in session/usage; no "capability/protocol" error. | User+assistant screenshots, engine log/turn record, optional provider usage screenshot. |
| **A-08** | **Oh Story Seedream:** configure short-drama media provider via workbench: `OPENAI_BASE_URL=https://api.rongsunai.com/v1` (HTTPS), `OPENAI_API_KEY=<real RongSun key>`, `OPENAI_IMAGE_MODEL=<gateway's active Seedream id>`. From short-drama workbench/agent run an image production job, approve the paid call in DSH. | Real `POST /images/generations` returns `data[0].url` (HTTPS); image is downloaded by patched `_download`, passes size/type check, appears in the project media directory and can be opened/previewed on phone. No "OpenAI did not return the requested images"/missing_image error. | Provider-side usage/billing record (redacted), job output files + SHA-256, image preview screenshot, job log/report; before/after counts. |
| **A-09** | **Short-drama edit:** in a project with at least one video/audio asset and a short 剪辑单, run `short-drama-edit` check/render (via `/short-drama-edit`/agent) using default `--subtitles ffmpeg` and `--screen-text-mode ffmpeg` or `off` for complex overlays. | `check` exits as expected; `render` produces a playable MP4 with hard subtitles (libass) in `剧集/<EP>/制作成果/成片/`; `verify` runs; opens in phone player. No Remotion needed. | Command transcript, exit codes, `ffprobe` of result, screen recording of playback, files + checksums. If libass absent, explicit fallback only with recorded product decision (not a silent pass). |
| **A-10** | **Interactive game preview (browser path):** open a prepared interactive-game project with `build/app/index.html` in the game workbench; observe iframe CSP/preview. | Preview loads from `/oh-story/game-preview/...` in the app WebView; basic click/visible content works; no CSP/Cross-Origin crash. If it fails, record exact console/WebView error and UI impact. | Screen recording + screenshot; engine log/HTTP error if any. |
| **A-11** | **PC-off persistence & recovery:** kill app; restart; repeat a gateway model list and open Oh Story; then reboot phone (PC still off); verify saved gateway/provider/profile persists. | Gateway catalog and Oh Story state survive restart/reboot; engine starts local again; no PC dependency. | Recording/screenshots before/after; log timestamps. |
| **A-12** | **Cellular pass:** disable Wi-Fi, enable carrier data, repeat A-01 (fresh local engine start without saved Wi-Fi), A-06 discovery (connect), A-07 chat, A-08 one paid Seedream generation. | All succeed over cellular; no dependence on LAN/PC. | Recording showing Wi-Fi off + carrier indicator; same artifacts as above. |

### 6.3 iPhone P0 tests

First, blocker gates: engine must be rc.4 and NodeMobile ≥24.22.3 / ≥26.13.1 **or** an explicit approved waiver recorded. Until then, iPhone acceptance is **blocked**, not failed-by-test.

| ID | Action / command | Expected (pass) | Evidence required |
|---|---|---|---|
| **I-01** | Clean install signed IPA on physical iPhone (iOS 15+); install local environment; host=本机; PC off. | Engine starts; local-only; no remote. | Recording; engine screen; diagnostic export with runtime/Node version. |
| **I-02** | Confirm embedded DSH rc.4 and Node version from exported engine diagnostics/runtime capabilities (not `node -v`, which may not exist in the guest shell). Record heap flags (`--max-old-space-size=256`). | rc.4; Node version satisfies engines range or approved waiver; heap/OOM behavior documented. | Diagnostic export / log lines. |
| **I-03** | Settings → 本机引擎 → Linux 环境: install optional iSH Alpine guest; restart engine. In local chat run `apk add python3 py3-pip ffmpeg`; then `python3 --version`, `ffmpeg -hide_banner -filters \| grep -E ' (ass\|subtitles) '`, `ffprobe -version`. | Guest installs; Python ≥3.9 (3.10+ for video-recap); ffmpeg/ffprobe + ass/subtitles filter present (or record exact missing package). | Recording, transcripts, exact versions; if ffmpeg lacks libass → default subtitles fail and must be treated as blocker/decision. |
| **I-04** | Confirm `@oh-story/dsh 0.1.35` pre-installed/bundled and enabled (no local .tgz import exists on iOS); confirm the two patched markers/hash as in A-04. | Patched package present in iOS web profile; visible in installed plugins. | Plugin page screenshot + exported profile manifest/file hashes. |
| **I-05** | Switch to web mode (phone layout on); menu → Oh Story; confirm `/short-drama` prefill and the 4 workbenches open in WKWebView; test Markdown editor, save/reload. | Same as A-05; no fatal layout/overflow; note if landscape is required. | Screen recording + 4 workbench screenshots. |
| **I-06** | VIP discovery + one real chat turn, same as A-06/A-07, after iSH is up if required by chosen flow. | Same as A-06/A-07; credential stored via phone's approved provider (no `systemStorage` failure). | Directory JSON excerpt, model list screenshot, chat transcript, provider settings JSON, engine log. |
| **I-07** | Seedream generation as A-08 through Oh Story on iPhone with iSH Python; approve paid call. | URL result downloaded, image saved and previewed; no timeout in memory-constrained environment. | Same artifacts as A-08 plus peak memory/OOM log check. |
| **I-08** | Short-drama edit as A-09 on iPhone via iSH ffmpeg (`--screen-text-mode ffmpeg/off`, default `--subtitles ffmpeg`). | MP4 with subtitles produced; plays on iPhone; no crash from 256 MB Node heap (Python runs in iSH). | Transcript, ffprobe, playback recording, artifacts. |
| **I-09** | Background test: start a longer chat/generation; switch apps/lock briefly; return. | App resumes; in-flight work either completes per dsh-go background rules or reports interrupted/unknown honestly; no false success. Do not assume background continuity. | Recording + engine log; note exact behavior. |
| **I-10** | Negative/iSH-absent test: uninstall/suspend Linux guest; invoke an Oh Story Seedream job. | Clear, actionable failure (install iSH / add Python / restart) and text-only Oh Story still usable; no silent empty success. | Screen recording + error text/log. |
| **I-11** | Cellular pass (Wi-Fi off) for discovery + chat + one Seedream job; and reboot persistence, as A-11/A-12. | Succeeds over carrier data with PC off; state persists. | Recording + artifacts. |

### 6.4 Logic/negative checks (can run on a dev machine; not a replacement for phone gates)

Run against the fork source in IBIYER (has workspace tests; does not prove phone):

```powershell
cd C:\Users\zzj20\dsh030-merged
pnpm exec vitest run packages/llm/llm-pi-ai/tests/discovery.spec.ts packages/llm/llm-pi-ai/tests/loader-composition.spec.ts packages/llm/llm-pi-ai/tests/config.spec.ts
```

Required assertions (already present in the fork tests, per code reading):

- `discovery.spec.ts` "adopts endpoint-only overseas chat entries without overriding explicit capability records": includes `claude-sonnet-5-5`, `gpt-6.3-astra` → inferred; excludes Seedream chat via endpoint fallback; explicit partial capabilities entry stays unknown/excluded; disabled/video-only skipped.
- Directory failure mapping: 401 `api_key_expired` → `KEY_EXPIRED`, `session_revoked`/`api_key_disabled` → `KEY_REVOKED`; 402 → `QUOTA`; 403 → `PERMISSION`; 429 → `RATE_LIMIT`; 5xx → `DISCOVERY_UNAVAILABLE` (see `discovery.ts` lines ~470-505). Tests use a local HTTP fixture and redirects are disabled (`redirect: 'error'`).
- Gateway catalog mapping: models grouped by `api` into the 3 routes; `ibiyer-gateway-messages` baseURL without `/v1`; include `modelDirectoryURL` and `apiKeyEnv=IBIYER_GATEWAY_API_KEY`; no secret in settings (`gateway-catalog.ts`).
- Refresh keeps the last committed profiles on gateway unavailability and refuses to publish a previous key's directory after a credential change (`gateway-refresh.ts:24-53`).
- Seedream branch: accepts only single-item `data[0].url` for `openai-image` and one expected output; `_download` rejects non-HTTPS, oversize (>MAX_OUTPUT_BYTES), empty or wrong-type bytes; upstream `b64_json` response still uses the old branch. (No dedicated test file for this was found in the vendored skill; add/execute a small Python harness or rely on real paid acceptance plus code review.)

### 6.5 Evidence packet (per platform, attached to release sign-off)

1. Device + OS + build hashes + screenshot of app "About"/engine screen showing DSH/Node/plugin versions.
2. Network proof: screen recording where Wi-Fi is off + carrier indicator for the cellular pass; PC power-off video/photo for at least the first run.
3. Engine logs/diagnostics and `runtime.json` (Android); engine diagnostics export (iPhone).
4. Video/screenshot per test row with timestamps; include portrait captures of each Oh Story workbench.
5. Gateway: redacted raw `/v1/client/models` excerpt proving endpoint-only VIP entry, app model-list screenshot, saved provider settings JSON, one successful VIP chat turn.
6. Seedream: provider usage/billing record, job request/response outcome, downloaded image/video hashes + preview; ffmpeg command/output for edit, `ffprobe` result, MP4 checksum/playback.
7. Restart/reboot/cellular rerun results; list of any failed/degraded items with owner/decision.

---

## 7. Open blockers and unknowns (ranked)

1. **B1 — rc.4 engine migration on dsh-go (Android + iOS/OHOS shared).** Current 1476978 still DSH rc.2 with 151 pinned patches against rc.2 (99 common / 20 companion / 32 ohos+iOS; `runtime/patches/series`, `pins.json`, `TARGETS.md:5-7`). Need: bump DSH to rc.4, regenerate/rebase every affected diff and its before/after hashes, update `runtime/locks` and `composition.json`, rebuild, retest; then integrate Ibiyer shared-package overlays (built client bundles) or rebuild from Ibiyer packed packages. **Effort/risk: largest item; not scheduled in what was inspected.**
2. **B2 — iOS NodeMobile below rc.4 engine range.** As of audit date the latest 24.x NodeMobile is `v24.22.1-0` and latest 26.x is `v26.12.1-0`; no `v24.22.3-0` release exists (404). Must rebuild NodeMobile to ≥24.22.3 (or ≥26.13.1), or accept a documented engine-relaxation after device testing. 256 MB heap + `--jitless` suitability for rc.4 + Oh Story client UI and gateway discovery is unproven.
3. **B3 — VIP gateway feature is a multi-package port, plus credential storage.** No `systemStorage` provider exists in dsh-go; Ibiyer's keyring is `@napi-rs/keyring` (Electron/Linux desktop). Decide: phone Keystore/Keychain provider bridge (new dsh plugin/native channel) vs changed gateway flow; then decide full web UI vs native VIP screen. Also gateway origin/display name/default model must be configured for the phone engine; the desktop env vars are not a dsh-go interface. A real gateway API key (with VIP chat + image access) is required for acceptance and is not auto-created by account login.
4. **B4 — How the two Oh Story patches reach iOS users.** No local import on iOS; pre-bundling in the app profile is the reliable route. Also confirm the plugin market's web-only filter doesn't hide it if relying on market install. For Android the patched package isn't on npm as-is; either bundle or use `.tgz` import.
5. **B5 — ffmpeg/libass on both guests is unverified.** Android needs `apt-get install ffmpeg` (network/storage/time on phone) and confirmation that its build has `ass`/`subtitles`; iPhone needs iSH + `apk add python3 ... ffmpeg` and the same filter check. If either lacks libass: default subtitle burn-in and simple-card fallback fail; options are limited and Remotion on mobile is not a good base plan.
6. **B6 — Mobile UX of Oh Story's four desktop workbenches.** DSH Go phone layout only reflows the DSH shell; Oh Story canvas / three-pane editor / video player / game preview under WebView at phone widths are untested. Must verify scroll/zoom/soft keyboard/safe areas; potential product decision: landscape hint, hide unsupported panels, or label as best-effort.
7. **B7 — Remotion / headless Chromium is effectively out of iPhone scope and experimental on Android.** Treat complex `画面文字` as unavailable on phones first release; document `--screen-text-mode off`/`ffmpeg` fallback and external-NLE path. Confirm product accepts that limitation.
8. **B8 — Video-recap advanced features and paid media providers.** README says video-recap 1.1.0 base flow needs Python 3.10+ and ffmpeg/ffprobe; extra Python packages and open-source model weights are downloaded on demand (first time with consent) → storage/RAM on phones unknown. Short-drama video/voice/music (Seedance/MiniMax) external configs are not audited here; first-release acceptance should focus on the base text/UI + image URL + ffmpeg edit, and treat heavy recap/voice features as P1 with separate evidence.
9. **B9 — PRoot/direct mode differences.** Python/ffmpeg subprocess execution under `direct`/`tawcroot` vs default PRoot is untested; record actual engine mode in acceptance.
10. **B10 — Ibiyer-branded client build/profile.** Many fork behaviors depend on `DSH_CLIENT_BUILD_PROFILE === 'ibiyer'` at client build time (sidebar order, product name, account UI bits). Decide whether the phone ships upstream DSH Web UI with selected Ibiyer packages (recommended minimum) or full Ibiyer branding; account/login/auto-update/installer code is desktop-only and its non-ported state must not break boot. Licences/branding: keep Oh Story MIT + notices; dsh-go README asks derived releases to replace DSH Go brand assets and contact the author (`DSHGO/README.zh.md:176-180`) — non-technical but release-blocking if ignored.

**Unknowns explicitly not verified here:** actual phone runs, apt/apk package availability or libass flags, gateway API contract in a live call (only source read; commit tests describe the shape), performance/OOM of rc.4 + Oh Story under iOS 256 MB, whether Oh Story is hidden by the market's web-only heuristic, and whether any published Ibiyer-branded DSH npm package exists (local desktop build packs local tarballs; no registry lookup was done).

---

## Appendix A — shared package source overlay vs UPSTREAM-RC4 (non-test/non-doc)

`M` = modified, `A` = added relative to upstream rc.4. Tests, READMEs, expected snapshots, package json/tsconfig and docs are omitted; list is not a claim that every file is needed on mobile.

```
M packages/api/session-controller/src/catalog.ts
M packages/api/session-controller/src/commands.ts
M packages/api/session-controller/src/index.ts
M packages/api/session-controller/src/types.ts
M packages/api/settings-controller/src/credentials.ts
M packages/api/settings-controller/src/models.ts
M packages/api/settings-controller/src/types.ts
M packages/boot/app-boot/src/profile-context.ts
M packages/boot/config-editor/src/index.ts
M packages/boot/hmr/src/index.ts
M packages/boot/plugin-manager/src/index.ts
M packages/bundle/web-app/cordis.patch.yml
M packages/client/product-analytics/src/index.ts
A packages/client/ui-brand-ibiyer/src/client/AccountCaption.tsx
A packages/client/ui-brand-ibiyer/src/client/brand.module.css
A packages/client/ui-brand-ibiyer/src/client/Brand.tsx
A packages/client/ui-brand-ibiyer/src/client/index.ts
A packages/client/ui-brand-ibiyer/src/css-modules.d.ts
A packages/client/ui-brand-ibiyer/src/index.ts
A packages/client/ui-brand-ibiyer/tsdown.config.ts
M packages/client/ui-chat/src/client/chat/AssistantMarkdown.module.css
M packages/client/ui-chat/src/client/chat/AssistantMarkdown.tsx
M packages/client/ui-chat/src/client/chat/AssistantNodeView.tsx
A packages/client/ui-chat/src/client/chat/GeneratedContentNotice.tsx
M packages/client/ui-chat/src/client/chat/RunningStatus.tsx
M packages/client/ui-chat/src/client/chat/TurnTailNodeView.tsx
M packages/client/ui-chat/src/client/locale.ts
M packages/client/ui-conversation/src/client/locales.ts
M packages/client/ui-conversation/src/client/skeleton/ConversationRoot.module.css
M packages/client/ui-conversation/src/client/skeleton/ConversationSession.tsx
M packages/client/ui-conversation/src/client/skeleton/InputBar.module.css
M packages/client/ui-conversation/src/client/skeleton/InputBar.tsx
M packages/client/ui-model-selection/src/client/directory.ts
M packages/client/ui-model-selection/src/client/locales.ts
M packages/client/ui-model-selection/src/client/ModelSelect.module.css
M packages/client/ui-model-selection/src/client/ModelSelect.tsx
M packages/client/ui-model-selection/src/client/service.ts
M packages/client/ui-plugin-manager/src/client/locales.ts
M packages/client/ui-plugin-manager/src/client/PluginManagerPage.tsx
M packages/client/ui-settings-account/src/client/AccountMenu.tsx
M packages/client/ui-settings-account/src/client/AccountSection.tsx
M packages/client/ui-settings-account/src/client/index.ts
M packages/client/ui-settings-account/src/client/locales.ts
M packages/client/ui-settings-account/src/client/locales/onboarding.ts
A packages/client/ui-settings-models/src/client/gateway-connection.ts
A packages/client/ui-settings-models/src/client/GatewaySection.tsx
M packages/client/ui-settings-models/src/client/index.ts
M packages/client/ui-settings-models/src/client/locales.ts
M packages/client/ui-settings-models/src/client/ModelsSection.tsx
M packages/client/ui-settings-models/src/client/operations.ts
A packages/client/ui-settings-models/src/gateway-catalog.ts
A packages/client/ui-settings-models/src/gateway-refresh.ts
M packages/client/ui-settings-models/src/index.ts
M packages/client/ui-settings-models/src/types.ts
M packages/client/ui-settings-session-log/src/client/index.ts
M packages/client/ui-sidebar/src/client/index.ts
M packages/client/ui-sidebar-documentpreview/src/client/office/locales.ts
M packages/client/web/src/boot-page.ts
M packages/core/agent/src/model-selection.ts
M packages/core/agent/src/types.ts
M packages/credentials/credentials/src/index.ts
M packages/credentials/credentials/src/types.ts
A packages/credentials/credentials-keyring/src/index.ts
M packages/experimental/liveshare/src/endpoint-classification.ts
M packages/extensions/cordis-client-runner/src/client/slot-catalog.ts
M packages/host/product-telemetry-otel/src/index.ts
M packages/llm/llm/src/error.ts
M packages/llm/llm/src/index.ts
M packages/llm/llm/src/types.ts
M packages/llm/llm-deepseek/src/listed-catalog.ts
M packages/llm/llm-deepseek/src/listing.ts
M packages/llm/llm-pi-ai/src/adapter.ts
M packages/llm/llm-pi-ai/src/catalog.ts
M packages/llm/llm-pi-ai/src/config.ts
M packages/llm/llm-pi-ai/src/discovery.ts
M packages/llm/llm-pi-ai/src/index.ts
M packages/llm/llm-pi-ai/src/stream.ts
M packages/sandbox/sandbox-windows-acl/src/ffi.ts
M packages/sandbox/sandbox-windows-acl/src/runner.ts
M packages/session/session-log-deepseek/src/index.ts
M packages/settings/settings/src/index.ts
```

App-level source changes (not exhaustive for tests/installer graphic): `apps/cli/src/profile-boot.ts` (excludedBundles); `apps/desktop-host/src/{gateway-deployment.ts,index.ts}`; `apps/desktop/src/{browser-guests,hangzhou-account,hangzhou-deployment,ipc,locale,main,paths,preload-app,preload-mandatory-overlay,preload-welcome,project-manager,runtime-tree,update-coordinator,welcome-api,welcome-backend,welcome-window}.ts` + `client/{HangzhouSignIn.tsx,WelcomePage.tsx}`; `scripts/release/{families,pack}.ts`; `apps/web/tests`; `apps/desktop/tests/**`; `apps/desktop/installer/**`; docs/snapshots. See `.tmp/reviews/ibiyer-overlay-paths.txt` for the full 3,527-path list.

## Appendix B — key commits in IBIYER (for traceability)

| Commit | Subject | Audit relevance |
|---|---|---|
| `8e1e7173` | 升级 DSH 至 0.3.0-rc.4，移除 our-free-model，接入 continuous-mode | Baseline rc.4 import; fork customizations carried here (no upstream ancestry in this repo, so diff is against upstream tag). |
| `bc6c0718` | replace bundled manju workbench with Oh Story DSH | Imports `@oh-story/dsh@0.1.35` vendor tree + local client.js patch. |
| `936898aa` | accept RongSun Seedream image URL results in Oh Story | `provider_adapters.py` + README row. |
| `895bff24` | retire market/WorkBuddy preview; pin Oh Story in sidebar | Sidebar entry behavior/doc changes; client.js order/entry. |
| `b46bbb49` | discover VIP overseas chat models without capability metadata | `discovery.ts` fallback + test. |
| `33003ef6` | ds-bot 0.4.15 adaptation | unrelated to first release. |
| `be561049` / `ea62570d` / `ab0fc156` | macOS ffmpeg approval, CI and installer fixes (2026-12-22) | Desktop build only; not mobile. |

(Commit dates: `be561049` 2026-12-22T16:23:58+08:00; `b46bbb49` 2026-12-22T15:03:51+08:00; `936898aa` 13:14:31+08:00; `bc6c0718` 12:57:45+08:00; `8e1e7173` 01:17:27+08:00.)

## Appendix C — references

- dsh-go main tree (pinned commit): https://github.com/ccch1mneyyy/dsh-go/tree/1476978dae1708bf97ce7c4e4b461b11deaa5e94
- dsh-go releases/tags: https://github.com/ccch1mneyyy/dsh-go/releases
- upstream DSH rc.4 tag: https://github.com/deepseek-ai/deepseek-harness/tree/dsh-v0.3.0-rc.4 (`22a53e17...`)
- `@oh-story/dsh@0.1.35` npm: https://www.npmjs.com/package/@oh-story/dsh/v/0.1.35 ; tarball SHA-256 recorded in IBIYER vendor README:11
- NodeMobile (used by dsh-go iOS): https://github.com/fogtape/nodejs-mobile ; tags checked: https://github.com/fogtape/nodejs-mobile/tags (latest listed `v26.12.1-0`, `v24.22.1-0`; no `24.22.3` / `26.13.1` at audit time)
- dsh-go local guides: `DSHGO/docs/guide/zh/02-models.md` (native providers), `03-engine-hosts.md` (iPhone Linux/Python; Android apt), `05-web.md` (web mode/phone layout), `08-plugins.md` (plugin install limits)
- dsh-go local architecture/README: `DSHGO/docs/architecture.md:267-268` (real-device gates), `DSHGO/app/ios/README.md`, `DSHGO/README.zh.md:112`
- DSH rc.4 upstream plugin-manager engine check: `UPSTREAM-RC4/packages/boot/plugin-manager/src/{versions.ts,tools.ts}`; Ibiyer copy `C:\Users\zzj20\dsh030-merged\packages\boot\plugin-manager\src\versions.ts`
- IBIYER vendor README: `C:\Users\zzj20\dsh030-merged\apps\desktop\vendor\ibiyer-plugins\README.md`