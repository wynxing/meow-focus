#!/usr/bin/env python3
"""Build the isolated Windows AMD64 prototype with the exact repository art."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
BREEDS = ("orange", "calico", "ragdoll", "siamese", "british_shorthair")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path, help="new ZIP path (never overwritten)")
    parser.add_argument("--go", default="go")
    parser.add_argument("--fixture-ui", action="store_true", help="build separate loopback-only Windows acceptance kit")
    args = parser.parse_args()
    output = args.output.resolve()
    if output.suffix.lower() != ".zip" or output.exists():
        parser.error("output must be a new .zip file")
    subprocess.run([os.sys.executable, str(HERE / "generate_rig.py"), "--check"], check=True)
    with tempfile.TemporaryDirectory(prefix="meow-windows-") as temp:
        root = Path(temp)
        env = {**os.environ, "GOOS": "windows", "GOARCH": "amd64", "CGO_ENABLED": "0"}
        def build(binary, cwd, target, tags=None, gui=False):
            cmd = [args.go, "build", "-trimpath"]
            if tags:
                cmd += ["-tags", tags]
            cmd += ["-ldflags", "-H windowsgui -s -w" if gui else "-s -w", "-o", str(binary), target]
            subprocess.run(cmd, check=True, cwd=cwd, env=env)
            if binary.read_bytes()[:2] != b"MZ":
                raise RuntimeError("expected Windows PE binary")
        if args.fixture_ui:
            build(root / "MeowFocus-FixturePet.exe", HERE, ".", "companion_ui_fixture", True)
            build(root / "MeowFocus-FixtureLauncher.exe", HERE, "./cmd/companion_fixture_launcher", "companion_ui_fixture")
            build(root / "MeowFocus-FixtureServer.exe", REPO / "server", "./tool/companion_fixture", "companion_fixture")
        else:
            build(root / "MeowFocus-Pet-Demo.exe", HERE, ".", gui=True)
        assets = root / "assets"
        assets.mkdir()
        for breed in BREEDS:
            for pose in ("home", "study"):
                name = f"cat_{breed}_{pose}.png"
                source = REPO / "mobile/assets/images/v2/cats" / name
                shutil.copyfile(source, assets / name)
        # Only the calibrated eye overlays, never the historical split body/ear/tail.
        import json
        rig = json.loads((HERE / "rig_data.json").read_text())
        for calibration in rig.values():
            for eye in calibration["eyes"]:
                for part in ("iris", "pupil", "lid"):
                    name = eye["stem"] + "_" + part + ".png"
                    dest = assets / name
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(REPO / "mobile/assets/images/v2/cats" / name, dest)
        shutil.copyfile(HERE / ("README_FIXTURE.md" if args.fixture_ui else "README.md"), root / "README.md")
        for name in ("LICENSE", "THIRD_PARTY_NOTICES.md"):
            shutil.copyfile(REPO / name, root / name)
        files = sorted(p for p in root.rglob("*") if p.is_file())
        sums = root / "SHA256SUMS.txt"
        sums.write_text("".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(root).as_posix()}\n"
                                for p in files), encoding="utf-8")
        output.parent.mkdir(parents=True, exist_ok=True)
        # 'x' deliberately fails rather than replacing an existing package.
        with zipfile.ZipFile(output, "x", compression=zipfile.ZIP_DEFLATED) as z:
            for p in (*files, sums):
                z.write(p, p.relative_to(root).as_posix())
        with zipfile.ZipFile(output) as z:
            damaged = z.testzip()
            if damaged:
                raise RuntimeError(f"damaged package entry: {damaged}")
        print(f"{output.name}: {output.stat().st_size:,} bytes; SHA256 {hashlib.sha256(output.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
