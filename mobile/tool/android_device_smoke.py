"""Android emulator acceptance using installed APKs, not widget-test mocks.

Only a fresh CI emulator and synthetic local demo data are permitted. No
production endpoint, credentials, signing secret, or real household is used.
"""
import argparse
import json
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

PACKAGE = "com.wynxing.meow_focus"
COMPONENT = PACKAGE + "/.MainActivity"
PREFS = "shared_prefs/FlutterSharedPreferences.xml"


def adb(*args, timeout=60, binary=False):
    proc = subprocess.run(["adb", *args], capture_output=True, timeout=timeout, check=True)
    return proc.stdout if binary else proc.stdout.decode("utf-8", errors="replace")


def wait_for(fn, description, seconds=70):
    deadline = time.monotonic() + seconds
    last = None
    while time.monotonic() < deadline:
        try:
            value = fn()
            if value:
                return value
        except (subprocess.SubprocessError, ET.ParseError, ValueError, KeyError) as exc:
            last = type(exc).__name__
        time.sleep(2)
    raise AssertionError(f"Timed out: {description}; last error={last}")


def ui():
    adb("shell", "uiautomator", "dump", "/sdcard/meow-smoke-ui.xml", timeout=25)
    return ET.fromstring(adb("exec-out", "cat", "/sdcard/meow-smoke-ui.xml"))


def node_for(tree, label, exact=False):
    candidates = []
    for node in tree.iter("node"):
        labels = (node.get("text", ""), node.get("content-desc", ""))
        if any((text == label if exact else label in text) for text in labels):
            bounds = [int(x) for x in re.findall(r"\d+", node.get("bounds", ""))]
            if len(bounds) == 4 and bounds[2] > bounds[0] and bounds[3] > bounds[1]:
                candidates.append((bounds, node.get("clickable") == "true", labels))
    if not candidates:
        return None
    candidates.sort(key=lambda c: (not c[1], (c[0][2]-c[0][0])*(c[0][3]-c[0][1])))
    return candidates[0][0]


def tap(label, exact=False):
    bounds = wait_for(lambda: node_for(ui(), label, exact), "UI control " + label)
    x1,y1,x2,y2 = bounds
    adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
    print("Tapped:", label, flush=True)


def present(label):
    return wait_for(lambda: node_for(ui(), label), "visible " + label)


def prefs():
    root = ET.fromstring(adb("exec-out", "run-as", PACKAGE, "cat", PREFS))
    return {n.attrib["name"]: n.attrib.get("value", n.text) for n in root if "name" in n.attrib}


def launch():
    out = adb("shell", "am", "start", "-W", "-n", COMPONENT)
    assert "Status: ok" in out, out
    wait_for(lambda: any(PACKAGE in line and "ResumedActivity" in line for line in adb("shell", "dumpsys", "activity", "activities").splitlines()), "app activity resumed")


def screenshot(directory, tag):
    (directory / (tag + ".png")).write_bytes(adb("exec-out", "screencap", "-p", binary=True))
    try:
        ET.ElementTree(ui()).write(directory / (tag + ".xml"), encoding="utf-8")
    except Exception:
        # Screenshot still records observed state; assertion on the test step
        # remains authoritative.
        pass


def package_version(code):
    out = adb("shell", "dumpsys", "package", PACKAGE)
    assert re.search(rf"\bversionCode={code}\b", out), f"Expected versionCode={code}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("baseline")
    parser.add_argument("candidate")
    parser.add_argument("evidence")
    args = parser.parse_args()
    evidence = Path(args.evidence)
    evidence.mkdir(parents=True, exist_ok=True)
    assert adb("shell", "getprop", "ro.kernel.qemu").strip() == "1", "Require emulator"
    assert "package:" + PACKAGE not in adb("shell", "pm", "list", "packages", PACKAGE), "Fresh emulator required"
    try:
        assert "Success" in adb("install", args.baseline, timeout=120)
        package_version(16)
        launch()
        present("知道了")
        screenshot(evidence, "01-baseline")
        tap("知道了")
        wait_for(lambda: prefs().get("flutter.meow.show_welcome_guide") == "false", "baseline welcome preference")
        adb("shell", "am", "force-stop", PACKAGE)
        assert "Success" in adb("install", "-r", args.candidate, timeout=120)
        package_version(17)
        assert prefs().get("flutter.meow.show_welcome_guide") == "false", "Upgrade lost actual app setting"
        launch()
        present("开始专注")
        screenshot(evidence, "02-upgrade-retained")
        print("PASS: same runner debug signature in-place upgrade and actual welcome preference preserved", flush=True)

        # Switch through sibling tabs and use Android's system back event;
        # this is not a Flutter widget-test invocation of handlePopRoute.
        tap("商店")
        present("喵喵杂货铺")
        tap("专注")
        present("开始番茄钟")
        tap("我们")
        present("配对设置")
        adb("shell", "input", "keyevent", "4")
        present("开始专注")
        screenshot(evidence, "03-system-back-room")
        print("PASS: Android Back from sibling tabs returns to room", flush=True)

        tap("开始专注")
        present("开始番茄钟")
        tap("开始番茄钟")
        key = "flutter.meow.focus_run.v1"
        raw = wait_for(lambda: prefs().get(key), "durable focus journal")
        original = json.loads(raw)
        assert original["phase"] == "running" and not original["online"]
        screenshot(evidence, "04-running-before-stop")
        adb("shell", "am", "force-stop", PACKAGE)
        assert not adb("shell", f"pidof {PACKAGE} || true").strip(), "process did not stop"
        launch()
        tap("专注")
        present("放弃本次专注")
        actual = json.loads(prefs()[key])
        assert actual["key"] == original["key"] and actual["ends_at"] == original["ends_at"], "Timer restarted instead of recovering"
        screenshot(evidence, "05-running-after-stop")
        print("PASS: force-stop / relaunch preserves original focus key and deadline", flush=True)
        print("PASS: Android installed-app smoke complete (emulator, demo data; no account or production verification)", flush=True)
    finally:
        try:
            screenshot(evidence, "final")
            (evidence / "app-logcat.txt").write_text(adb("logcat", "-d", "-t", "600"), encoding="utf-8")
        except (subprocess.SubprocessError, ET.ParseError):
            print("Final emulator evidence unavailable", flush=True)


if __name__ == "__main__":
    main()
