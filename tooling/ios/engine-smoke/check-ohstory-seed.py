#!/usr/bin/env python3
"""Assert the bundled Oh Story seed ran in the simulator app's real DSH home."""
import json
import os
import stat
import sys

container = sys.argv[1]
profile_dir = os.path.join(container, "Library", "Application Support", "runtime",
                           "rootfs", "root", ".dsh", "profiles", "web")
manifest = os.path.join(profile_dir, "package.json")
marker = os.path.join(profile_dir, ".bundled-oh-story")
if not os.path.isfile(manifest):
    raise SystemExit("no web profile at " + manifest)
data = json.load(open(manifest, encoding="utf-8"))
bundles = data.get("dsh", {}).get("profile", {}).get("bundles", [])
if "@oh-story/dsh" not in bundles:
    raise SystemExit("@oh-story/dsh missing from simulator web profile: " + repr(bundles))
if not os.path.isfile(marker):
    raise SystemExit("seed marker missing: " + marker)
mode = stat.S_IMODE(os.stat(marker).st_mode)
if mode != 0o600:
    raise SystemExit("seed marker mode is %o, expected 600" % mode)
print(json.dumps({"profile": manifest, "bundles": bundles, "marker": marker,
                  "markerMode": "%o" % mode, "ok": True}))
