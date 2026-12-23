# VIP model-directory overlay spike (task-4)

- **Date:** 2026-12-22 (UTC+8)
- **Scope:** find the fastest credible way to bring Ibiyer's VIP model discovery + gateway connection to our validated DSH 0.3.0-rc.4 Android engine.
- **Writes:** only `.tmp/vip-overlay-spike/**` and this file. Product trees and `.tmp/mobile-integration/rc4-patch-try` were not edited.
- **Bottom line:** a **native VIP-gateway connector on the stock rc.4 baseline (Strategy C)** works end-to-end in the spike and needs **no engine package overlay**. The naive Ibiyer package-swap overlay does **not** boot on the mobile-patched rc.4 baseline; porting the actual Ibiyer gateway host feature requires a source-level merge and rebuild, not a file copy.

## 0. What was used

| Item | Path / identity |
|---|---|
| rc.4 baseline | `.tmp/mobile-integration/rc4-patch-try` — `@deepseek-ai/dsh@0.3.0-rc.4`, 389 `@deepseek-ai/*` packages installed for linux-x64 + the merged dsh-go Android patch (the lead's validated prefix). |
| Ibiyer built runtime (A) | `C:\Users\zzj20\dsh030-merged\apps\desktop\.desktop-build\targets\win-x64\dsh\node_modules` — 393 `@deepseek-ai/*` packages, DSH rc.4 fork build, Windows x64. |
| Node used | `C:\Users\zzj20\AppData\Local\Programs\DeepSeek Harness\resources\runtime\primary-runtime\dependencies\node\bin\node.exe` (`v24.22.3`). |
| Scratch prefix-b | `.tmp/vip-overlay-spike/prefix-b` — a 707 MiB copy of rc4-patch-try, used for B1/B2 overlays and later restored to stock rc4+mobile patch for Strategy C. Seven generic win32 native packages were copied from the Ibiyer runtime into it solely so the linux-installed prefix can boot on this Windows host (listed in §6); they are not an Ibiyer feature overlay. |
| Mock VIP gateway | `.tmp/vip-overlay-spike/mock-gateway.mjs` — `127.0.0.1:39500`: `GET /v1/client/models` returns a `schema_version: 1, version: "vip-v1"` directory with 7 entries (2 endpoint-only VIP chat models, 1 Seedream media model, 1 partial-capability model, 1 explicitly declared Anthropic model, 1 video task, 1 disabled model); `POST /v1/chat/completions` answers normal JSON or SSE (`MOCK_GATEWAY_OK`); `POST /v1/messages` returns JSON. |
| Mock key | `mock-key` only; **no live RongSun call** and no real credential was used. |

All servers used loopback-only hosts/ports (39481–39486, 39500) and are stopped. Evidence outputs are under `.tmp/vip-overlay-spike/`.

## 1. Tests actually executed

### 1.1 Host-level discovery harness (`probe-discover.mjs`)

`new Context(); await ctx.plugin(LlmRuntime); await ctx.plugin(LlmPiAi, {})` then `ctx.llm.discoverModels('llm-pi-ai', request)` against the mock directory. Running the script through a `node_modules` junction to each prefix.

| Run | Packages in the resolved prefix | `clientDirectory:true` result | 401 `api_key_expired` | Artifact |
|---|---|---|---|---|
| **T1 base** | official rc.4 + dsh-go mobile patch | **7 models** returned (`claude-partial`, `doubao-seedream-5-5`, `video-task`, `disabled-claude` included); **no `api`, no `reasoning`, no `directoryVersion`** | `DISCOVERY_FAILED` generic | `harness-base/probe-discover.mjs` → `probe-base.out.txt` |
| **T2 Ibiyer runtime A** | full Ibiyer built packages | **3 models**: `claude-sonnet-5-5`, `gpt-6.3-astra` (`api=openai-completions`, `inputModalities=[text,image]`, reasoning effort low/medium/high default high, `directoryVersion=vip-v1`) and `claude-explicit` (`api=anthropic-messages`, `[text]`); disabled/partial/video/Seedream excluded | `KEY_EXPIRED` (typed) | `harness-a/...` → `probe-ibiyer.out.txt` |
| **T3 B1** | base + **only** Ibiyer `dsh-llm-pi-ai` | **3 models**, correctly filtered, but **only `id` + `inputModalities`** survive: `api`, `reasoning`, `directoryVersion` are stripped by the base `dsh-llm` wrapper | `KEY_EXPIRED` (the Ibiyer pi-ai error code still propagates) | `probe-b1.out.txt` |
| **T4 B2** | base + Ibiyer `dsh-llm-pi-ai` **and** Ibiyer `dsh-llm` | **identical to T2**: 3 models with `api`, `reasoning`, `directoryVersion`; 401 → `KEY_EXPIRED` | **T2 = T4** | `probe-b2.out.txt` |

Takeaway: `dsh-llm-pi-ai` alone does the directory fetch/filter but the host `dsh-llm` service must preserve the new fields and the `clientDirectory` request option. **Both packages are required for the host feature.**

### 1.2 Runtime boot / live HTTP RPC tests

| Run | Setup | Result |
|---|---|---|
| **T5 (fail)** | prefix-b with Ibiyer `dsh-llm` + `dsh-llm-pi-ai` layered on rc.4+mobile patch, booted under WSL2 (`dsh web`). | **Startup failed**: "2 required plugins did not activate / Failed plugins (25)". First error: `@deepseek-ai/dsh-session-store` imports `{ dshGoRecall, callConfigEquals } from "@deepseek-ai/dsh-llm"` → `SyntaxError: ... does not provide an export named 'dshGoRecall'`. The same missing-export pattern is in `dsh-session-title-llm`, `dsh-agent-loop`, `dsh-compaction-basic`, `dsh-session-data-persisted`, `dsh-subagent`, `dsh-llm-deepseek` (see `inspect-dshgorecall.out.txt` for all importers). WSL log: `home-b-wsl/logs/startup-*.log`; summary in `web-b2-wsl.log`/`web-b-wsl.log`. |
| **T6** | prefix-b with **only** Ibiyer `dsh-llm-pi-ai` (base `dsh-llm` restored), booted on Windows after adding generic win32 native packages. | Server boots (`/` → 401 without cookie). After token login, **`POST /api/llm/discoverModels` with `clientDirectory:true` returns HTTP 200 `ok:true`, 7 models, no `api`/`reasoning`** — the base `dsh-llm` RPC schema drops the option. `rpc-b-clientdir.json`, `rpc-b-stock.json`, `web-b-win.log`, `cookies-bwin.txt`. |
| **T7 Ibiyer A live RPC** | Ibiyer built runtime `dsh web` on `127.0.0.1:39481` with fresh `DSH_HOME=.tmp/vip-overlay-spike/home-a-web`. | `GET /?token=…` login ok; `POST /api/llm/discoverModels` (`clientDirectory:true`, mock baseURL) → **3 models with metadata** (raw response in `rpc-a.out.txt`). `settings/mutate` for `llm-pi-ai` writes gateway providers → ok. `credentials/set IBIYER_GATEWAY_API_KEY=mock-key` → ok; `credentials/describe` → `{configured:true, source:"file", writable:true, masked:"••••"}` (**no `storage:"system"`**). `llm/listProviders` → `deepseek-official, deepseek-account, ibiyer-gateway, ibiyer-gateway-messages` (`rpc-listproviders-a.json`). `agent-default-model` set via RPC to `ibiyer-gateway / gpt-6.3-astra` (`rpc-default-model-a.json`). `web-a.log`, `mock-gateway.log`. |
| **T7-chat** | `dsh --profile headless "Reply with the single word PONG."` using a copied home whose headless profile repeats the gateway providers + default model, with **`IBIYER_GATEWAY_API_KEY=mock-key` exported**. | **exit 0, stdout `MOCK_GATEWAY_OK`** (`headless-a5.log`). Mock gateway log shows `POST /v1/chat/completions` twice with `auth=Bearer mock-key` and body `"model":"gpt-6.3-astra"` (agent turn + title probe); earlier non-streaming mock caused `TRANSPORT: Stream ended without finish_reason`, fixed by SSE support. |
| **T7-file-cred caveat** | Same headless command without env, with `.credentials.yaml` present and `credentials/set` succeeded on the web server. | **exit 1 `MISSING_CREDENTIAL`** for `IBIYER_GATEWAY_API_KEY` (`headless-c-filecred.log`). Cause identified: the web profile has `credentials-local` mounted, but `dsh --profile headless --dump-config` shows `- id: credentials / name: '@deepseek-ai/dsh-credentials-local' / disabled: true` (dsh-go mobile patch). So this does **not** show file storage is broken; it only means the headless test path cannot resolve file credentials. **Inference using the file-stored key through a `dsh web` agent turn was not exercised in this spike.** The web server accepted and described the file credential; DSH Go's `setProviderKey` documents file storage as taking effect on the next model request (`ibiyer-mobile/packages/dsh_client/lib/src/session_api.dart:897-904`). |
| **T8 Strategy C live test** | prefix-b restored to **stock rc.4 + mobile patch** (`@deepseek-ai/dsh-llm-pi-ai` and `dsh-llm` base packages restored), `dsh web` on `127.0.0.1:39486`; then `vip-connect-helper.mjs` (stand-in for Dart code) ran against it. | Helper's fetch/filter/materialize logic: discovered `claude-sonnet-5-5→openai-completions, gpt-6.3-astra→openai-completions, claude-explicit→anthropic-messages`; built routes `ibiyer-gateway(2)` and `ibiyer-gateway-messages(1)`. `settings/mutate` ok (`routes now: ibiyer-gateway, ibiyer-gateway-messages`); `credentials/set` ok (`source:"file"`); `llm/listProviders` → `deepseek-official, deepseek-account, ibiyer-gateway, ibiyer-gateway-messages`. Then `dsh --profile headless ...` with the provider patch + env key → **exit 0, `MOCK_GATEWAY_OK`** (`headless-c2.log`, `vip-connect-c.out.txt`, `web-c-win.log`, `mock-gateway.log`). Mock log shows `GET /v1/client/models` (2026-12-22T15:35:20Z) followed by `POST /v1/chat/completions` with `model:gpt-6.3-astra`. |

Notes about the test host: all `dsh` servers ran on **Windows** with the harness Node except T5/B1 WSL; the baseline prefix was installed for linux-x64 and is the lead's validated Android patch target. T5 is therefore a faithful Linux run of the overlay; T8 ran the stock rc4 JS packages on Windows after adding only win32 native helpers. No Android device/APK was built or run.

## 2. Exact delta for the VIP/gateway feature

### 2.1 Minimum host delta for directory discovery

Empirically required (T3 vs T4 vs T2):

| Package | Built files that differ (Ibiyer runtime vs official rc.4) | Why |
|---|---|---|
| `@deepseek-ai/dsh-llm-pi-ai` | `lib/index.js`, `lib/provider-row.js`; source `src/{discovery,config,catalog,adapter,index,stream}.ts` (audit: `discovery.ts` +174/−19 vs upstream) | `clientDirectory` request mode, `/v1/client/models` schema validation, declared-metadata reading, VIP endpoint fallback (`discovery.ts:516-571`), `modelDirectoryURL` / `modelDirectoryVersion` profile fields (`config.ts`), explicit-model directory ownership, carrying `api`/`reasoning`/`directoryVersion`. |
| `@deepseek-ai/dsh-llm` | `lib/index.js`, `lib/typert.host.js`, `lib/typert.remote-client.js`, `lib/types/{error,index}.js`; source `src/{error,index,types}.ts` | `LlmDiscoveredModel` extended facts, typed failure codes used by the gateway UI, and the **RPC schema** adding `clientDirectory` + new model fields. Without it, T3/T6 show the extra fields and request flag are dropped. |

These two are the *functional* delta for host-side discovery + error typing. `@earendil-works/pi-ai` is `^1.9.0` in both; the official rc.4 prefix resolves 1.11.0 while Ibiyer's lock uses 1.9.0. T4 worked with the prefix's 1.11.0 for discovery; T4 chat under 1.11.0 was **not** tested because the boot failed.

### 2.2 Additional delta for the actual Ibiyer gateway settings UI / browser flow

Needed only if the phone should show Ibiyer's React "gateway" settings section instead of a native connector:

| Package | Built file delta (vs official rc.4) | Role |
|---|---|---|
| `@deepseek-ai/dsh-api-remotes` | `lib/client.js`, `lib/index.js`, `lib/types/remote-events.js` | **`lib/client.js` embeds the zod schema for `llm/discoverModels`.** Ibiyer's has `"clientDirectory":zod.z.boolean().optional()`; the base file has no `clientDirectory`. Needed for browser-side validation to pass the flag (`inspect-remotes.out.txt`). This file is huge and also carries dsh-go's mobile patch in our baseline; overlaying Ibiyer's would overwrite those mobile changes unless re-merged/rebuilt. |
| `@deepseek-ai/dsh-client-ui-settings-models` | `lib/client.js` (~292 KB vs 275 KB), `lib/index.js` (~7.5 KB vs 0.54 KB) | Client `GatewaySection.tsx`/`gateway-connection.ts` (`src/client/*`), host `gateway-refresh.ts`, `gateway-catalog.ts`, `index.ts` config `gateway {origin, displayName}`. The host index is what runs startup refresh against `/v1/client/models`. |
| `@deepseek-ai/dsh-client-ui-model-selection` | `lib/client.js` (~118 KB vs 107 KB) | Recommended/All/Recents filters, recovery row, reasoning-toggle metadata in the picker. Optional for bare discovery; needed for the Ibiyer look. |
| `@deepseek-ai/dsh-api-settings-controller` | `lib/index.js`, `lib/typert.host.js`, `lib/typert.remote-client.js`, `lib/types/{credentials,models}.js` | `recommended` metadata in calls; `systemOnly` credential store plumbing / `systemStorage` reporting. |
| `@deepseek-ai/dsh-api-session-controller` | `lib/index.js`, `lib/typert.host.js`, `lib/typert.remote-client.js`, `lib/types/{catalog,commands,index}.js` | `recommended` in session model catalog. |
| `@deepseek-ai/dsh-agent` | `lib/index.js`, `lib/types/model-selection.js` | Recent-route / model-selection metadata (`recent` etc.). |
| `@deepseek-ai/dsh-credentials` | `lib/index.js`, `lib/types/index.js` | `systemStorage` property / system-storage typing. |
| `@deepseek-ai/dsh-credentials-keyring` (new) | whole package (not in base) | `systemStorage = true` provider using `@napi-rs/keyring`; **desktop-only**, see §4. |
| `@deepseek-ai/dsh-client-ui-brand-ibiyer`, `dsh-desktop-host`, `dsh-host-authentication-desktop`, `dsh-remote-config`, `libreoffice-kit-win32-x64`, `@napi-rs/keyring*` | new packages in Ibiyer runtime | Desktop/brand/other features; not needed for VIP function. |
| `dsh-client-ui-chat`, `ui-conversation`, `ui-sidebar`, `ui-settings-account`, `product-analytics`, etc. | each `lib/client.js` changed vs official | Mostly build-profile/branding/compliance and unrelated features. Not part of the minimal VIP set. |
| `dsh-plugin-manager`, `dsh-app-boot`, `dsh-settings`, ... | changed libs | Other Ibiyer features; not required for discovery (not exercised here). |

Whole-runtime perspective: Ibiyer built runtime differs from official rc.4 in **185 packages' `lib` files (434 changed lib files)**; most are client build/brand or unrelated features. For VIP only the rows above matter.

### 2.3 What breaks when replacing `dsh-llm` on the mobile baseline

The rc.4 mobile patch in the validated baseline includes dsh-go-only additions to `dsh-llm`: `dshGoRecall`, `callConfigEquals` (exported) and `discoverModelsWithHeaders` (in `typert.host.js`/`typert.remote-client.js` and the browser remotes bundle). Replacing the whole package with Ibiyer's built `dsh-llm`:

- removes those exports → the 25 failed plugins in T5 (import errors in `dsh-session-store`, `dsh-session-title-llm`, `dsh-agent-loop`, `dsh-compaction-basic`, `dsh-session-data-persisted`, `dsh-subagent`, `dsh-llm-deepseek`, etc.);
- removes `llm/discoverModelsWithHeaders`, which DSH Go uses whenever custom discovery headers are supplied (`providers_api.dart:661-674`).

It is also a **built-file** mismatch, not just a missing export: Ibiyer's `dsh-llm` was compiled against Ibiyer's `src/index.ts`+types and its 1.9.0 pi-ai; a source merge must rebuild both packages (and `dsh-api-remotes` for browser schema). This is why the selective-overlay path cannot be a drop-in copy.

## 3. Strategy comparison and recommendation

| Strategy | What it means | Verdict from the spike |
|---|---|---|
| **A — Ibiyer built packages as base** | Use Ibiyer's full rc.4 runtime/package family on the phone instead of the rc.4+mobile baseline. | **Works for the gateway feature** (T2, T7, T7-chat all pass on the Ibiyer runtime). But it discards the dsh-go mobile patch on overlapping packages: `dshGoRecall`, `callConfigEquals`, `discoverModelsWithHeaders`, etc. would need to be re-ported into Ibiyer-built packages. Also different dependency lock (pi-ai 1.9 vs 1.11) and unvalidated mobile patches. Not a quick first-release route. |
| **B — selective overlay onto official rc.4+mobile base** | Copy only Ibiyer's gateway packages/files into our baseline. | **Host logic works only if both `dsh-llm` and `dsh-llm-pi-ai` are present (T4), but a copy-over fails to boot (T5).** With only `dsh-llm-pi-ai` it boots but loses fields and the RPC flag (T3, T6). To make B real you must merge Ibiyer's host delta into the mobile-patched source, keep dshGoRecall/callConfigEquals/discoverModelsWithHeaders, rebuild dsh-llm, rebuild dsh-api-remotes with the new schema, rebuild the gateway client packages, and solve system credential storage. Not a first-day overlay. |
| **C — stock rc.4 + native VIP connector (recommended fastest)** | No engine overlay. A DSH Go native "VIP 网关" connector (Dart) fetches `/v1/client/models`, applies the same directory rules, writes stock-rc4 provider profiles via `settings/mutate`, stores the key via `credentials/set`, and lets the stock picker/agent use them. | **Proven end-to-end in the spike: T8 passes** (mock directory → 3 models → providers → credential → registered routes → real chat turn `MOCK_GATEWAY_OK` on the stock rc.4 engine). The prototype logic is `.tmp/vip-overlay-spike/vip-connect-helper.mjs` (~100 lines of fetch/filter/profile build); the equivalent Dart code would use existing DshClient methods (`mutateSettings`, `setProviderKey`, `listProviders`) and add a small screen. |

**Recommendation:** take **Strategy C** for the first Android/iPhone release. It keeps the validated rc.4 + mobile patch baseline untouched (no 25-plugin break), needs no `credentials-keyring`/native keyring, and delivers VIP model discovery/selection and chat. Keep A/B (true Ibiyer gateway UI, auto-refresh on startup, Recommended/Recent filters) as a later enhancement only after a source-level merge/rebuild.

## 4. Credential implications (answers the "system storage?" question)

1. **The Ibiyer gateway *UI* does require `storage === 'system'`.** `packages/client/ui-settings-models/src/client/gateway-connection.ts:39-41` refuses unless `describeCredential(ref).storage === 'system'`; `:78-87` calls `storeCredential(..., true)` (systemOnly). Our live RPC `credentials/describe` on the Ibiyer runtime returned `{configured, source:"file", writable, masked}` and **no `storage`** (`rpc-cred-desc-a.json`), i.e. the default local provider is not system storage. So the Ibiyer React gateway "connect" button will reject the default local credential store; its host setup also expects `@deepseek-ai/dsh-credentials-keyring` (`@napi-rs/keyring` native), which dsh-go does not ship and which is not viable on Android PRoot/iOS NodeMobile as-is.
2. **The LLM/agent layer does *not* require system storage.** The gateway provider rows just need a standard credential reference (`apiKeyEnv: IBIYER_GATEWAY_API_KEY`). We proved:
   - **Env var:** `IBIYER_GATEWAY_API_KEY=mock-key` exported at process launch → headless agent chat succeeded through the gateway route (T7-chat and T8).
   - **File/credentials service:** `credentials/set {ref,value}` over the live web RPC succeeded and wrote `refs: IBIYER_GATEWAY_API_KEY: mock-key` into `$DSH_HOME/.credentials.yaml`; `credentials/describe` reported `source:"file"`. DSH Go's native `setProviderKey` uses this same API and its doc says it takes effect on the next model request (`session_api.dart:897-904`). The web-profile inference path using that file key was **not** separately run (our headless harness disables `credentials-local`, see T7-file-cred caveat).
3. **Therefore:** first-release credentials can go through the standard DSH credential service (file or env) via the native connector — **no keyring package, no system storage requirement, no `storage:'system'` guard**. To make the Ibiyer React gateway UI itself work you would need a phone-native `systemStorage` provider (Android Keystore/iOS Keychain bridge) and likely relax `storeCredential` too; not recommended for the first cut. `credentials-keyring` is not needed for Strategy C.
4. Security caveat: file storage means the VIP key sits in the same DSH credential file used by other provider keys (`$DSH_HOME/.credentials.yaml`, mode restrictions enforced on Linux). That is the existing DSH Go provider-key model; if the product wants stronger storage, add a `systemStorage` provider separately later. Never log the key; the helper sends it only as `Authorization: Bearer` to the configured HTTPS gateway origin.

## 5. Clean implementation steps (Strategy C, for the phone product)

All host calls already exist in DSH Go; only a native screen + data layer are new.

1. **Keep the rc.4 baseline as-is.** No new `dsh-llm`, `dsh-llm-pi-ai`, `dsh-api-remotes` or UI package builds. No patch pin changes.
2. **Add a native VIP-gateway connector** (Dart, e.g. `packages/dsh_client/lib/src/vip_gateway_api.dart` plus UI under `app/lib/ui/settings/`):
   - Input: gateway origin (default `https://api.rongsunai.com`; allow `http://127.0.0.1`/`localhost` loopback only for dev) and API key (password field). Validate HTTPS/loopback without credentials/path, mirroring `gateway-catalog.ts`.
   - `GET {origin}/v1/client/models` with `Authorization: Bearer <key>` on the phone's own network (Dart HTTP; no browser CORS). Require `schema_version === 1`, non-empty string `version`, array `data`, unique non-empty string `id`, boolean `enabled`.
   - Apply the directory rules from `vip-connect-helper.mjs` / Ibiyer `discovery.ts`:
     * skip `enabled:false`; skip entries with an explicit partial `capabilities` lacking `api`;
     * entries with `capabilities.api` use that protocol; map only `openai-completions|openai-responses|anthropic-messages`;
     * entries with no `capabilities` and `supported_endpoint_types`: only ids matching `^(claude|gpt)([-_.]|$)` (case-insensitive), pick `openai-completions` if `openai` is listed else `openai-responses` if `openai-response` is listed; synthesize `input` text+image and reasoning efforts `{low:'low',medium:'medium',high:'high'}` (default high). Seedream/Seedance/media/video entries and disabled entries must not be offered as chat.
   - Build **stock-rc4-compatible** provider profiles (only fields the official rc.4 schema accepts: `displayName`, `api`, `baseURL`, `apiKeyEnv`, `models[{id,name,contextWindow?,maxTokens?,input,reasoningEfforts?,compat?}]`). Routes exactly as Ibiyer: `ibiyer-gateway` (`openai-completions`, base `${origin}/v1`), `ibiyer-gateway-responses` (`openai-responses`, `${origin}/v1`), `ibiyer-gateway-messages` (`anthropic-messages`, base `${origin}`); create only groups with models, unset previously-owned routes that become empty. Do **not** send `modelDirectoryURL`, `modelDirectoryVersion`, `recommended`, `supportsTools`, `defaultReasoning`, `reasoningToggle` — stock rc4 does not have them.
   - Write atomically with `settings/mutate` on namespace `llm-pi-ai` (`ops: set providers.<route>` / `unset`), then store key: `credentials/set {ref:'IBIYER_GATEWAY_API_KEY', value:key}`. Use the existing `DshClient.mutateSettings` / `setProviderKey(ref:)` wrappers. Afterwards verify with `llm/listProviders` / `credentials/describe`; show a clear error for 401/402/403/429/network and never echo the key.
   - Optional refresh button: repeat fetch + compare; update routes/models; keep origin/version in app-local prefs. Do not attempt to write unknown fields into stock settings.
   - UI entry: e.g. "模型 → VIP 网关" card with Connect/Refresh and a discovered-model summary; after connect the new routes appear as normal custom channels in DSH Go's picker. DSH Go already lists engine-configured channels in "自定义" (`docs/guide/zh/02-models.md:39,73`).
3. **Harness / dev seed (what was tested here):**
   - With the engine server running, call the helper against it:
     ```text
     node .tmp/vip-overlay-spike/vip-connect-helper.mjs <origin> <apiKey> <port> <cookieFile>
     ```
     or apply the equivalent `settings/mutate` payload (shape in `prototype-providers.json`; raw RPC examples in `rpc-settings-mutate-a.json`).
   - A static profile seed is also possible via the existing engine profile patch (`profiles/web/cordis.patch.yml` written by `settings/mutate` takes the shape in `home-c-win/profiles/web/cordis.patch.yml`).
4. **Do not** overlay Ibiyer `dsh-llm`/`dsh-llm-pi-ai` on the rc.4 baseline for this release. If a later release wants Ibiyer's gateway panel/auto refresh, do a proper source merge (keep `dshGoRecall`/`callConfigEquals`/`discoverModelsWithHeaders`, merge `discovery.ts/config.ts/index.ts/types.ts/error.ts`, rebuild `dsh-llm`, then rebuild `dsh-api-remotes` so the browser schema includes `clientDirectory`, add the gateway client packages and a native system credential provider).

## 6. Acceptance checks for the implementation (and what remains to verify)

Already demonstrated in this spike (mock gateway only): T1–T8 above. For the actual product feature, add:

- **Unit tests for the connector parser/router:** disabled/partial/media entries excluded; endpoint-only `claude-*`/`gpt-*` mapped to openai-completions/responses per `supported_endpoint_types`; Seedream never listed as chat; duplicate/invalid directory rejected; 401/402/403/429/5xx classified; only allowed stock schema fields emitted; route unset when group becomes empty.
- **Integrator test on rc.4 engine:** connector → `settings/describe` shows only allowed fields; `llm/listProviders` contains the routes; `credentials/describe` shows configured (source file); a real agent turn (or the headless harness with env key) reaches the mock gateway with the chosen model and Authorization header.
- **Real phone, PC off (final gate):** DSH Go native Models page shows the VIP connector; connect with a real VIP key; VIP models appear in the picker; a chat turn succeeds over cellular and Wi-Fi with the PC off; engine/app restart keeps the connection and models; refresh picks up a changed directory; an invalid/expired key yields a clear non-secret error; no Seedream/media model appears as a chat model in the picker. Also confirm that DSH Go's native channel **edit / "获取模型"** action does not overwrite the VIP routes with a stock `/v1/models` 7-entry list — if it can, hide/disable that action for VIP routes or re-run the connector's refresh. On a fresh and upgraded install, the routes appear once and are disableable.
- **Security check:** key never appears in settings/providers; only in `.credentials.yaml` or env; redact it from logs/diagnostics; gateway origin forced HTTPS except loopback.
- **Watch:** DSH Go native UI receives provider rows through `llm/listConfigurableProviders`/settings; must confirm it renders them with our route names and lets the user choose the model/reasoning depth. Not run in this spike (no Flutter/device run).

## 7. Risks / unknowns (explicit)

- **Not a live VIP gateway test:** the directory/chat contract came from Ibiyer source and tests plus our mock; no real `api.rongsunai.com` call or real key was used. Model names in the mock (`claude-sonnet-5-5`, `gpt-6.3-astra`, `doubao-seedream-5-5`, `claude-explicit`) are synthetic. Confirm the real directory field shape before shipping.
- **Only the `openai-completions` route was exercised in chat**; `ibiyer-gateway-responses` and `ibiyer-gateway-messages` profiles were created/registered but not used for a turn. The mock `/v1/messages` only returns non-streaming JSON, so Anthropic streaming was not validated.
- **No automatic refresh / directory version persistence on stock rc4:** the connector is manual (or app-scheduled). Ibiyer's `gateway-refresh.ts` startup refresh and `modelDirectoryURL` cache are not present unless the later source-merged overlay is done.
- **Metadata loss:** stock rc4 cannot store/display `recommended`, `supportsTools`, `defaultReasoning`, `reasoningToggle`; only `reasoningEfforts` + `compat.supportsReasoningEffort` are carried in the prototype. The Ibiyer picker's "推荐/最近使用/disabled recovery" is absent on stock. Acceptable for first-cut discovery; document it.
- **Capacities:** endpoint-only models have no context/max-token facts; stock provider defaults apply unless the connector maps known values. Verify context limits for VIP models (could affect compaction/limits).
- **File credential inference caveat:** web-profile agent chat using only `.credentials.yaml` was not directly run (headless has `credentials` disabled). `credentials/set`+`describe` worked on the web server, and DSH Go's existing provider flow uses the same mechanism; validate once on the real runtime/phone.
- **Generic win32 helpers added to prefix-b** for the Windows harness: `node-addon-require-builtin-win32-x64-msvc`, `@deepseek-ai/dsh-win32-process`, `@ffmpeg-installer/win32-x64`, `@ffprobe-installer/win32-x64`, `@img/sharp-win32-x64`, `@koromix/koffi-win32-x64`, `@vscode/ripgrep-win32-x64`. These are harness-only to let a linux-installed prefix boot on Windows; they are not part of the proposed overlay. On Android/Linux the prefix already has its correct linux packages.
- **Naive overlay is a dead end:** do not attempt to fix T5 by also overlaying Ibiyer's other packages; the missing exports are dsh-go features that Ibiyer never had. A source-level merge + rebuild, or Strategy C, is required.
- **B1 WSL caveat:** WSL uses `/mnt/c` files as mode 777, so `credentials-local` refused `.credentials.yaml` and browser login was 503 — an artifact of WSL/NTFS, not of the overlay logic. T5's import failure is unrelated to this and was reproduced on the same run; T6/B1 was tested on Windows where the prefix works.

## 8. Artifact index (all under `.tmp/vip-overlay-spike/`)

- Harness: `probe-discover.mjs`, `harness-base/`, `harness-a/`, `harness-b/`; results `probe-base.out.txt`, `probe-ibiyer.out.txt`, `probe-b1.out.txt`, `probe-b2.out.txt`.
- Mock gateway: `mock-gateway.mjs`, `mock-gateway.log`.
- Live RPC helpers/results: `rpc-call.mjs`, `rpc-*.json`, `desc-a.json`, `rpc-a.out.txt`, `rpc-listproviders-a.json`, `rpc-cred-desc-a.json`, `rpc-b-clientdir.json`, `rpc-b-stock.json`, `vip-connect-c.out.txt`, `vip-connect-helper.mjs`, `prototype-providers.json`.
- Runtime logs: `web-a.log` (Ibiyer runtime), `web-c-win.log` (stock rc4), `web-b-win.log` (B1), `web-b2-wsl.log`, `web-b3-wsl.log`, `home-b-wsl/logs/startup-*.log` (T5 failure), `headless-a5.log` / `headless-c2.log` (MOCK_GATEWAY_OK), `headless-c-filecred.log`.
- Comparison: `compare-official.out.txt`, `lib-diff-vs-official.json`, `inspect-dshgorecall.out.txt`, `inspect-remotes.out.txt`, `list-key-deltas.cjs`.
- `prefix-b/` is a scratch copy (~700 MiB) of rc4-patch-try; restoring the two packages from rc4-patch-try left it stock rc4+mobile patch at the end of the spike. Home dirs contain **mock-only** keys/tokens; do not ship them.

## 9. Reference pointers

- Ibiyer gateway discovery: `C:\Users\zzj20\dsh030-merged\packages\llm\llm-pi-ai\src\discovery.ts:516-571`; config schema `config.ts`; gateway route builder `packages\client\ui-settings-models\src\gateway-catalog.ts:6-63`; connect guard `src\client\gateway-connection.ts:39-53, 78-87`; startup refresh `src\gateway-refresh.ts`.
- DSH Go native provider APIs: `ibiyer-mobile\packages\dsh_client\lib\src\providers_api.dart:10-15, 640-676` (`llm/discoverModels`), `session_api.dart:876-910` (`llm/listProviders`, `credentials/describe|set`); docs `ibiyer-mobile\docs\guide\zh\02-models.md:39,73`.
- Prior audits: `ibiyer-mobile\docs\mobile-integration\ibiyer-delta-audit.md` §2.5, `dsh-go-rc4-audit.md` §5 (source-level L2 merge recommendation).