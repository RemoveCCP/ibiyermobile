# DSH 0.3.0-rc.4 Android runtime — verification log

Static/audit boundaries and the unresolved platform work are in the other notes in this
directory. This file records only checks that were actually executed.

## Engine baseline (commit `fe0719b`)

- Source baseline: dsh-go `main` snapshot `1476978dae1708bf97ce7c4e4b461b11deaa5e94`.
- A complete patched rc.2 reference tree was three-way merged onto a pristine npm
  `@deepseek-ai/dsh@0.3.0-rc.4` install: 205 changed files, 200 clean merges, 2 clean
  additions, 4 reviewed conflicts (one source map kept at rc.4).
- Fresh `npm ci` installs 665 packages. Strict pinned `patch-dsh --target android`
  succeeds for all 205 file pins (`runtime/patches-rc4/`).
- Targeted rc.4 engine tests: 141 tests, **126 pass, 0 fail, 15 skipped**.
- Runtime tooling tests (`test_android_recipe`, `test_patch_dsh`,
  `test_bridge_dependencies`, `test_runtime_fetch`, `test_input_store`): **108 tests,
  OK (1 skipped)**.
- `runtime/build-runtime.sh x86_64` built `r18-dsh0.3.0-rc.4-node24.22.3-ubuntu24.04.5-15ef52076eee`:
  904.8 MiB unpacked, 209.1 MiB `rootfs-x86_64.tar.xz`, 836 ELF objects, wrong-arch 0.
- Host smoke (`runtime/test-host.sh`, ext4 temp rootfs) passed including dsh web token
  auth, online plugin add/remove, offline start, and `native v1.2 (live): 30 passed`.
  On the Windows DrvFs mount the rootfs file modes become 777 and rc.4 correctly refuses
  `.credentials.yaml`; using `DSH_HOST_TEST_ROOT` on ext4 fixes the fixture only.
- `runtime/build-runtime.sh arm64-v8a` built
  `r18-dsh0.3.0-rc.4-node24.22.3-ubuntu24.04.5-758da387377e`: 900.5 MiB unpacked,
  192.0 MiB archive, 836 ELF objects, wrong-arch 0.

## With Oh Story 0.1.35 + Seedream URL fix (runtime r19)

- The Ibiyer-patched tarball is pinned at
  `runtime/vendor/oh-story/dist/oh-story-dsh-0.1.35.tgz` (646 files, 2,815,697 bytes,
  SHA-256 `e079df1c6286faf5578eade2fcddf279e4c98930e050b9d9fd2da79feeea4232`).
  Package tree hash after install: `c6560a7ee5939be54c150dae19bea251eee96988b21cda7f7de8b739c0a0c62c`.
- x86_64 r19: `r19-dsh0.3.0-rc.4-node24.22.3-ubuntu24.04.5-18315310235f`,
  912.1 MiB unpacked, 211.1 MiB archive, 836 ELF objects, wrong-arch 0.
- arm64-v8a r19: `r19-dsh0.3.0-rc.4-node24.22.3-ubuntu24.04.5-d60dc91783fa`,
  907.7 MiB unpacked, 193.8 MiB archive, 836 ELF objects, wrong-arch 0.
- Host smoke against the x86_64 r19 rootfs passed after adding Oh Story's intentionally
  anonymous, signed-token `/oh-story/game-preview` route to route-guard's OPEN set:
  route guard 99 passed / 0 failed, native 177 passed, native v1.2 live 30 passed.
- After that smoke, the fresh `web` profile in the rootfs contained bundles
  `dsh-base, dsh-web-app, dsh-client-ui-exec-host, @oh-story/dsh`, dependencies `{}`, and
  the 0600 `.bundled-oh-story` marker.

## Android arm64 test APK

`tooling/build-apk.sh --release --side --no-companion --no-star -f arm64 ... -- --no-pub`
produced a 290,053,676-byte APK (version `0.3.0-ibiyer.rc4.2`, versionCode `12230055`).
`aapt2` reports package `io.github.ccch1mneyyy.dsh_app.test`, label `DSH Go 测试`,
minSdk 26 / targetSdk 28 and native-code `arm64-v8a`; `apksigner` verifies APK Signature
v2 with an Android Debug certificate. The embedded `assets/runtime/manifest.json`
reports the r19 arm64 runtime and the 203,232,492-byte rootfs archive listed above.

The delivered APK is copied to `C:\Users\zzj20\ibiyer-mobile-delivery\android\`
with SHA-256 `ac2fc4a633ffaf059a1315b5b0c8f55af070e349cef1511c424b3a9f5203f54a`.

Two dependency details were required for a successful release build on this toolchain:
the upstream app lock's `android_file_picker 2.1.2` does not compile its
`LostDataStore` references on this Flutter/Gradle/Kotlin toolchain, and `sqlite3 3.9.1`
tries to download its arm64 native library from GitHub (unreachable here). The app lock
was refreshed within `pubspec.yaml` constraints (49 package versions; URLs normalized
to pub.dev), and `android_file_picker` is now 2.4.1 / `sqlite3` 3.9.3 in the delivered
build. The WSL build also uses Gradle/Kotlin 2 GiB heaps and non-parallel workers in
`app/android/gradle.properties`; with the original 2.5 GiB/1 GiB setup the Kotlin
compile ran out of memory in a 7.4 GiB WSL guest.

Not yet verified in this log: installed APK on a phone/emulator, real device network and
lifecycle, live VIP or Seedream API calls, iPhone build/runtime. The bundled runtime
does not include ffmpeg/ffprobe yet (Python and the stdlib-only Seedream generation path
are present; video editing/subtitles need ffmpeg/libass later).
