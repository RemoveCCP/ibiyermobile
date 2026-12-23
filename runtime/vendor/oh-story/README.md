# Oh Story DSH bundle

`dist/oh-story-dsh-0.1.35.tgz` pins the Ibiyer-patched `@oh-story/dsh@0.1.35` as an
installation-owned bundle. Its SHA-256 is
`e079df1c6286faf5578eade2fcddf279e4c98930e050b9d9fd2da79feeea4232` (646 files).

The upstream npm 0.1.35 tarball is
`f14a4029befd80e5939cfbc21715e310b53d7cf0132bd5b111dde69da95161cf`. This repack carries
only Ibiyer's two reviewed changes:

- `lib/client.js`: Oh Story sidebar entry and `/short-drama` session prefill.
- `lib/drama/skills/short-drama-produce/scripts/provider_adapters.py`: accept a Seedream
  image URL result (`data[0].url`) as well as `b64_json`.

`preinstall/ohstory_preinstall.py` verifies the tarball and those file hashes, copies the
package into a prepared DSH 0.3.0-rc.4 npm prefix, and registers it in the installation's
dependencies. That makes rc.4 resolve it as a built-in bundle without a runtime `pnpm add`
or local `.tgz` import (important for iOS). `runtime/boot/local-web.mjs` seeds the bundle
once into the normal `web` profile; the marker lets a later user removal stick.

See `docs/mobile-integration/ohstory-preinstall-spike.md` for the install/provenance tests
and `lib/drama/skills/` inside the tarball for upstream skill documentation. Oh Story is
MIT-licensed; its package metadata, README and LICENSE are kept in the tarball.
