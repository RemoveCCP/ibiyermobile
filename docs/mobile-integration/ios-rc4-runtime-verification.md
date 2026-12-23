# rc.4 iPhone runtime and preparation verification

This records what was actually run while porting the iPhone side to DSH
`0.3.0-rc.4`. It is not device acceptance: no iPhone or iOS Simulator run has
passed yet.

## OHOS/iOS patch set

The rc.2 OHOS target has 151 patches: the 119 shared/Android set plus 32
`ohos/` platform patches touching 36 files. The shared set was already ported
to rc.4. A three-way merge of the 32 platform patches onto the rc.4 Android
baseline produced 36 clean merges and zero conflicts.

`runtime/patches-rc4/ohos/dsh-go-rc4-ohos.diff` is those 36 files. `series`
selects it after the Android diff for `--target ohos`; the Android target stays
one patch. Both targets were recorded from pristine npm rc.4 under DSH
`0.3.0-rc.4`.

## Inputs and composed payload (Linux preparation, real Node 24.22.1)

- Node used: official `v24.22.1` (`/home/dsh/dev/node-v24.22.1`).
- npm used: exact `11.9.0` as required by `composition.json`.
- `prepare-inputs.py --target ohos` returned `PREPARED`, receipt
  `d1b1b179aa1630e723b8129af08c15c20e211a91f3d33fbc01f14a7950df23f2`,
  with 43,078 dsh files, 3,805 process files and 572 bridge files after the Oh
  Story preinstall.
- npm emitted only a warning: `EBADENGINE` for `@deepseek-ai/dsh@0.3.0-rc.4`
  (`required: ^24.22.3 || >=26.13.1`, `current: v24.22.1`); `npm ci` installed
  656 packages and the receipt verified. This is not a compatibility proof by
  itself; it means npm does not block the pinned NodeMobile.
- The rc.4 CLI prints `0.3.0-rc.4` under Node 24.22.1.
- The 36-file OHOS extra pin chain was re-recorded from a pristine rc.4
  install with `--target ohos`; the applied files match the merged files.

## Real iOS compose and prepare-engine

`tooling/ios/prepare-engine.sh` was run end-to-end on Linux with the pinned
NodeMobile zip (`SHA-256 3fa1b8fb...45326e`), the pinned require-builtin addon
source (`286616f1...577948`) and the generated rc.4 patches. It completed and
staged `app/ios/Engine` with:

- `runtime.zip` (78,968,521 bytes), iOS specialized runtime report
  `ios-083d7f3bfa35c06a1c3a961e`, archive SHA-256
  `061e80392aedd47597f92f98807579147654b5919f92f5322f1838798e1827f6`,
  payload 229,357,192 bytes / 19,144 files.
- `NodeMobile.xcframework`, `include/`, and addon sources.
- The composed payload contains `node_modules/@oh-story/dsh` and the
  `@oh-story/dsh: 0.1.35` dependency in the patched dsh package manifest.

Direct `dsh --profile web --help` on the plain Linux `--omit=optional` OHOS
input prefix fails in the native addon loader (the platform binding is
deliberately supplied by the iOS host framework at runtime). This is expected
for a non-iOS host and is not used as compatibility evidence. Real boot tests
belong to the macOS iOS simulator job.

## iOS-specific Oh Story seed

`tooling/ios/specialize-runtime.py` removes the shared `local-web-preload.mjs`
import because the complete OH profile setup also adds
`dsh-client-ui-exec-host`, which iOS does not support. That removal also
disabled the shared Oh Story profile seed. `runtime/ios/local-ohstory.mjs` now
performs only that bootstrap on the main thread before the CLI reads the `web`
profile: create/append `@oh-story/dsh` once, write a 0600
`.bundled-oh-story` marker, preserve other profile fields, leave
`dsh-app-safe` untouched, and never re-add after the marker exists.
`specialize-runtime.py` relocates the module into the iOS payload and imports
it from the specialized preload in place of the removed shared entry.

A Linux Node 24.22.1 harness using the real rc.4 `dsh-app-boot`,
`dsh-official-bundles` and `dsh-atomic-write` helpers passed: fresh
`dsh web` profile gets `["@deepseek-ai/dsh-base","@deepseek-ai/dsh-web-app","@oh-story/dsh"]`,
marker is written with mode 0600, manual removal sticks, safe-profile reset
creates no file and never seeds, and `dsh --profile web` also seeds. This
validates the filesystem/profile logic only; the simulator run must still
confirm it executes inside the real iOS preload and NodeMobile.

## macOS Xcode and iOS Simulator results

- Archive-only run
  [51133134632](https://github.com/PROGRAMNOL/ibiyer-mobile/actions/runs/51133134632)
  on snapshot `11f0d437f6b38a01f813dd7b9fce79b7851aab4f` (tree identical to
  source commit `52cfd5a`) succeeded. `Prepare the engine`, iSH/device native
  compiles, device Flutter compile, unsigned archive, and `check-archive.sh`
  all passed. The uploaded unsigned IPA is 170,540,142 bytes, SHA-256
  `3c57049f7aef10d862f82eda34753ad232b2d0ad157e045b9bfa0622018be9ed`;
  unpacking confirmed rc.4 `runtimeVersion=ios-d6b117fc8d64da45862e36f0`,
  Node 24.22.1, the iOS seed import, the seed module and 516 Oh Story file
  entries. It has no app-level code signature or provisioning profile; see the
  iOS build report for the limits and delivery path.
- Simulator runtime regression (`regression_only=true`) run
  [51138802821](https://github.com/PROGRAMNOL/ibiyer-mobile/actions/runs/51138802821)
  succeeded on the same snapshot. The real simulator app launched bundled
  runtime `ios-d6b117fc8d64da45862e36f0` with Node `24.22.1`; it installed
  and started the engine (`mode: ios-embedded`), logged in with token (HTTP
  303), got capabilities v1, completed the first streamed/toolRead round,
  paused in background and resumed a foreground round, stopped, restarted
  with a new token (old token got 401), completed a restart round, and did
  reset/reinstall/start/stop cycles. These are simulator results, not a
  physical iPhone.

## Pending

- CI assertion that the simulator app's persisted web profile contains the
  Oh Story seed: `check-ohstory-seed.py` and its workflow step are in
  `2896bf4`; GitHub refused to start the follow-up macOS job (run
  `51142866107`: account payment failure / spending limit needs raising, no
  runner was assigned and no step executed). Linux harness already passed;
  the direct simulator profile assertion remains pending until CI is
  available again.
- Apple signing/provisioning and install on a physical iPhone; real-device
  independent run and live network/Seedream/VIP checks.
