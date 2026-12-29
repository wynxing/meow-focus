#!/usr/bin/env bash
# Build a disposable native Android host with the SDK already on an isolated
# emulator CI runner. Uses only the runner-local debug signature; no secrets.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
output="$(realpath -m "$1")"
test ! -e "$output"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
test -n "$sdk"
platform="$sdk/platforms/android-35/android.jar"
tools="$sdk/build-tools/35.0.0"
test -f "$platform"
test -x "$tools/aapt2" && test -x "$tools/d8" && test -x "$tools/apksigner" && test -x "$tools/zipalign"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/classes" "$work/dex"
javac -source 8 -target 8 -classpath "$platform" -d "$work/classes" "$here/FixtureActivity.java"
"$tools/d8" --lib "$platform" --min-api 26 --output "$work/dex" $(find "$work/classes" -name '*.class')
"$tools/aapt2" link -o "$work/host-unsigned.apk" -I "$platform" --manifest "$here/AndroidManifest.xml"
python3 - "$work" <<'PY'
from pathlib import Path
import sys, zipfile
root=Path(sys.argv[1])
with zipfile.ZipFile(root/"host-unsigned.apk", "a") as z:
    z.write(root/"dex/classes.dex", "classes.dex")
PY
mkdir -p "$(dirname "$output")"
"$tools/zipalign" -f 4 "$work/host-unsigned.apk" "$work/host-aligned.apk"
"$tools/apksigner" sign --ks "$HOME/.android/debug.keystore" --ks-pass pass:android --key-pass pass:android --out "$output" "$work/host-aligned.apk"
"$tools/apksigner" verify "$output"
