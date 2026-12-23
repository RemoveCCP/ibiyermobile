#!/usr/bin/env python3
"""Android recipe inputs from the active package patches and runtime source files."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def canonical(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def recipe_inputs(runtime, version, patches_dir=None):
    spec = importlib.util.spec_from_file_location("rtbuild", runtime / "lib/rtbuild.py")
    rtbuild = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(rtbuild)
    patches_dir = Path(patches_dir) if patches_dir is not None else runtime / "patches"
    pins = json.loads((patches_dir / "pins.json").read_text())
    names, _ = rtbuild.select_dsh_patches(pins, str(patches_dir), "android")
    patches_rel = os.path.relpath(patches_dir, runtime).replace(os.sep, "/")

    # What Android takes from pins.json and series: its active-version pins and its
    # application order. OHOS entries and lines, other versions and JSON layout don't count.
    pins_digest = canonical({"version": version, "patches": {
        name: pins["patches"][name][version] for name in names}})
    series_digest = canonical(names)
    out = [digest(runtime / "build-runtime.sh") + "\n", digest(runtime / "lib/rtbuild.py") + "\n"]

    # Recreate GNU find/sort/sha256sum over `patches bridge boot direct session-deletion`,
    # with only Android diffs. Documentation and OHOS inputs do not affect an Android
    # image. Keep sha256sum's own filename escaping.
    paths = {patches_rel + "/" + name for name in names}
    paths.update((patches_rel + "/pins.json", patches_rel + "/series"))
    for directory in ("bridge", "boot", "direct", "session-deletion"):
        root = runtime / directory
        if not root.is_dir():
            raise FileNotFoundError(root)
        # Installed bridge dependencies are determined by its committed npm lock,
        # not by whether this checkout has already run npm ci.
        paths.update(path.relative_to(runtime).as_posix() for path in root.rglob("*")
                     if path.is_file() and not path.is_symlink()
                     and (directory != 'bridge' or 'node_modules' not in path.relative_to(root).parts))

    paths.add("lib/android_recipe.py")
    for name in sorted(paths, key=os.fsencode):
        if name == patches_rel + "/pins.json":
            out.append(pins_digest + "  " + name + "\n")
        elif name == patches_rel + "/series":
            out.append(series_digest + "  " + name + "\n")
        else:
            out.append(subprocess.check_output(["sha256sum", "--", name],
                                              cwd=runtime).decode())
    return "".join(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsh-version", required=True)
    parser.add_argument("--patches", help="active patch directory (defaults to runtime/patches)")
    args = parser.parse_args()
    print(recipe_inputs(Path(__file__).resolve().parents[1], args.dsh_version, args.patches), end="")


if __name__ == "__main__":
    main()
