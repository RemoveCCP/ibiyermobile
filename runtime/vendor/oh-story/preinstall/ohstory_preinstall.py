#!/usr/bin/env python3
"""Stage Ibiyer's patched @oh-story/dsh 0.1.35 as an installation-owned DSH bundle.

Run this against a prepared DSH 0.3.0-rc.4 npm prefix (the directory that has
node_modules/@deepseek-ai/dsh) before the phone runtime is packaged:

  Android : runtime/build-runtime.sh's $work/dsh-prefix, after `patch-dsh`
  OHOS/iOS: the composed runtime input prefix (runtime/ohos/package/prepare-inputs.py --target ohos)

It writes two things:
  1. node_modules/@oh-story/dsh   the complete patched 0.1.35 package (646 files)
  2. node_modules/@deepseek-ai/dsh/package.json dependencies["@oh-story/dsh"]="0.1.35"

The dependency entry is what makes DSH rc.4's installation scope see the
package: profile-boot resolves it from the installation, plugin-manager lists it
as an installation-owned bundle, and the web profile can select "@oh-story/dsh"
in dsh.profile.bundles without a profile npm install (the iOS path has no local
.tgz import).

Stdlib only. Defaults are pinned to the tarball staged at ../dist.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
import tarfile
import tempfile
from pathlib import Path

PACKAGE_NAME = "@oh-story/dsh"
PACKAGE_VERSION = "0.1.35"
DSH_NAME = "@deepseek-ai/dsh"
DSH_RC = "0.3.0-rc.4"
HERE = Path(__file__).resolve().parent
DEFAULT_TARBALL = HERE.parent / "dist" / "oh-story-dsh-0.1.35.tgz"
EXPECTED_TARBALL_SHA256 = "e079df1c6286faf5578eade2fcddf279e4c98930e050b9d9fd2da79feeea4232"
EXPECTED_FILES = 646
# The two files Ibiyer patched relative to npm @oh-story/dsh@0.1.35
# (f14a4029befd80e5939cfbc21715e310b53d7cf0132bd5b111dde69da95161cf).
PATCHED_FILE_SHA256 = {
    "lib/client.js": "5fcc8f336f12349ac2f94ebe80dcd97b8b1e96430d5771c952a86ea1c52ddd98",
    "lib/drama/skills/short-drama-produce/scripts/provider_adapters.py":
        "df037735dc78704ccf96a2b81d1be8965e29169def17154b96a58c43e1b58112",
}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def fail(message: str) -> "NoReturn":  # type: ignore[name-defined]
    print(f"ohstory-preinstall: {message}", file=sys.stderr)
    raise SystemExit(1)


def verify_package_tree(root: Path) -> int:
    """Check identity and the two Ibiyer patches in an unpacked package tree."""
    manifest_path = root / "package.json"
    if not manifest_path.is_file():
        fail(f"{root} has no package.json")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("name") != PACKAGE_NAME or manifest.get("version") != PACKAGE_VERSION:
        fail(f"expected {PACKAGE_NAME}@{PACKAGE_VERSION}, got {manifest.get('name')}@{manifest.get('version')}")
    if manifest.get("dsh", {}).get("bundle", {}).get("patch") != "./cordis.patch.yml":
        fail("package.json has no dsh.bundle.patch ./cordis.patch.yml")
    for rel, expected in PATCHED_FILE_SHA256.items():
        actual = sha256_file(root / rel)
        if actual != expected:
            fail(f"{rel} differs from Ibiyer's patched file ({actual}); do not ship stock npm content")
    files = [p for p in root.rglob("*") if p.is_file()]
    if len(files) != EXPECTED_FILES:
        fail(f"expected {EXPECTED_FILES} files in the package tree, found {len(files)}")
    return len(files)


def extract_tarball(tarball: Path, scratch: Path) -> Path:
    actual = sha256_file(tarball)
    if actual != EXPECTED_TARBALL_SHA256:
        fail(
            f"tarball sha256 {actual} != pinned {EXPECTED_TARBALL_SHA256}; "
            "rebuild it with scripts/00_pack.sh from the Ibiyer vendor tree"
        )
    root = scratch / "package"
    with tarfile.open(tarball, "r:gz") as tf:
        for member in tf.getmembers():
            name = member.name
            if not (name == "package" or name.startswith("package/")):
                fail(f"unexpected tarball member {name!r}")
            if ".." in Path(name).parts or name.startswith("/"):
                fail(f"unsafe tarball member {name!r}")
        tf.extractall(scratch)
        for member in tf.getmembers():
            # npm tarballs carry normalised modes; keep executable bits only where benign.
            if member.isfile() or member.isdir():
                pass
    if not root.is_dir():
        fail("tarball did not contain package/")
    return root


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dsh-prefix", required=True, type=Path,
                        help="npm prefix holding node_modules/@deepseek-ai/dsh (will be modified)")
    parser.add_argument("--package", type=Path, default=DEFAULT_TARBALL,
                        help="pinned oh-story-dsh-0.1.35.tgz (default: ../dist/oh-story-dsh-0.1.35.tgz) "
                             "or an unpacked patched package directory")
    parser.add_argument("--report", type=Path, help="write a JSON report here")
    parser.add_argument("--check-only", action="store_true", help="verify a prefix was already prepared; change nothing")
    parser.add_argument("--replace", action="store_true", help="replace an existing @oh-story/dsh copy and dependency pin")
    args = parser.parse_args()

    prefix = args.dsh_prefix.resolve()
    dsh_manifest_path = prefix / "node_modules" / DSH_NAME / "package.json"
    if not dsh_manifest_path.is_file():
        fail(f"{dsh_manifest_path} not found; --dsh-prefix must be a prepared DSH npm prefix")
    before = json.loads(dsh_manifest_path.read_text(encoding="utf-8"))
    if before.get("name") != DSH_NAME or before.get("version") != DSH_RC:
        fail(f"expected {DSH_NAME}@{DSH_RC}, got {before.get('name')}@{before.get('version')}")
    destination = prefix / "node_modules" / PACKAGE_NAME
    dependency_before = (before.get("dependencies") or {}).get(PACKAGE_NAME)

    if args.check_only:
        if not destination.is_dir():
            fail(f"{destination} is missing")
        files = verify_package_tree(destination)
        if dependency_before != PACKAGE_VERSION:
            fail(f"{dsh_manifest_path} dependencies['{PACKAGE_NAME}'] is {dependency_before!r}, expected {PACKAGE_VERSION!r}")
        report = {"prepared": True, "package": f"{PACKAGE_NAME}@{PACKAGE_VERSION}", "files": files,
                  "packageDir": str(destination), "installationManifest": str(dsh_manifest_path)}
        print(json.dumps(report, indent=2))
        return 0

    if destination.exists() and not args.replace:
        fail(f"{destination} already exists; pass --replace to replace it")
    if dependency_before not in (None, PACKAGE_VERSION) and not args.replace:
        fail(f"{dsh_manifest_path} already pins {PACKAGE_NAME} to {dependency_before!r}; pass --replace")

    source = args.package.resolve()
    tmp = None
    try:
        if source.is_dir():
            files = verify_package_tree(source)
            package_root = source
        elif source.is_file():
            tmp = Path(tempfile.mkdtemp(prefix="ohstory-preinstall-"))
            package_root = extract_tarball(source, tmp)
            files = verify_package_tree(package_root)
        else:
            fail(f"--package {source} does not exist")

        destination.parent.mkdir(parents=True, exist_ok=True)
        staging = destination.with_name(f".dsh-stage-{PACKAGE_NAME.rsplit('/', 1)[1]}")
        if staging.exists():
            shutil.rmtree(staging)
        shutil.copytree(package_root, staging, symlinks=False)
        if destination.exists():
            if destination.is_symlink() or destination.is_file():
                destination.unlink()
            else:
                shutil.rmtree(destination)
        staging.rename(destination)
    finally:
        if tmp is not None:
            shutil.rmtree(tmp, ignore_errors=True)

    # Re-read the manifest after the copy so an interrupted earlier run cannot hide damage.
    manifest = json.loads(dsh_manifest_path.read_text(encoding="utf-8"))
    dependencies = dict(manifest.get("dependencies") or {})
    dependencies[PACKAGE_NAME] = PACKAGE_VERSION
    manifest["dependencies"] = dependencies
    serialized = json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"
    original = dsh_manifest_path.read_text(encoding="utf-8")
    if serialized != original:
        tmp_manifest = dsh_manifest_path.with_name(dsh_manifest_path.name + ".ohstory.tmp")
        tmp_manifest.write_text(serialized, encoding="utf-8")
        tmp_manifest.replace(dsh_manifest_path)

    report = {
        "prepared": True,
        "package": f"{PACKAGE_NAME}@{PACKAGE_VERSION}",
        "files": files,
        "packageDir": str(destination),
        "installationManifest": str(dsh_manifest_path),
        "installationDependencyAdded": dependency_before is None,
        "packageTreeSha256": hashlib.sha256(
            "".join(f"{p.relative_to(destination).as_posix()}\0{sha256_file(p)}\n"
                    for p in sorted(destination.rglob('*')) if p.is_file()).encode()).hexdigest(),
    }
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())