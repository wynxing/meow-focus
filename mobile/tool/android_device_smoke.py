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
HOST = PACKAGE + ".widgetfixture"
HOST_COMPONENT = HOST + "/.FixtureActivity"
NOTIFICATION_PREF = "flutter.meow.action.v1.local-notifications.v1.preferences"


def adb(*args, timeout=60, binary=False):
    proc = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    if proc.returncode:
        # The device is a fresh synthetic emulator; keep package-manager error
        # codes rather than hiding the cause behind CalledProcessError.
        stdout = proc.stdout.decode("utf-8", errors="replace")
        stderr = proc.stderr.decode("utf-8", errors="replace")
        if args and args[0] == "install":
            print(f"adb install failed ({proc.returncode}): {stdout[-4000:]} {stderr[-4000:]}", flush=True)
        proc.check_returncode()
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



def scroll_to(label, exact=False, attempts=10):
    """Search a real scrollable settings screen using system swipe events."""
    for _ in range(attempts):
        tree = ui()
        if node_for(tree, label, exact):
            return tap(label, exact)
        dims = re.findall(r"\d+x\d+", adb("shell", "wm", "size"))
        width, height = map(int, dims[-1].split("x"))
        adb("shell", "input", "swipe", str(width // 2), str(height * 4 // 5),
            str(width // 2), str(height // 3), "350")
        time.sleep(0.7)
    raise AssertionError("Could not scroll to " + label)


def permission_granted():
    # Full dumpsys package output can omit the runtime-permission row while
    # permission state is denied/uninitialized; query the actual Android 15
    # PackageManager checkPermission result directly for emulator user 0.
    # The candidate manifest declaration is independently verified in CI.
    result = adb("shell", "dumpsys", "package", "check-permission",
                 "android.permission.POST_NOTIFICATIONS", PACKAGE, "0").strip()
    if result not in ("0", "-1"):
        raise AssertionError(f"Unexpected Android permission check result: {result[:300]}")
    return result == "0"


def notification_settings():
    raw = prefs().get(NOTIFICATION_PREF)
    settings = json.loads(raw) if raw else {}
    return (settings.get("focus_enabled", False),
            settings.get("companion_enabled", False))


def permission_button(allow):
    ids = (("permission_allow_button", "permission_allow_foreground_only_button")
           if allow else ("permission_deny_button",))
    def locate():
        for node in ui().iter("node"):
            resource = node.get("resource-id", "")
            if any(resource.endswith(":id/" + suffix) for suffix in ids):
                numbers = [int(x) for x in re.findall(r"\d+", node.get("bounds", ""))]
                if len(numbers) == 4:
                    return numbers
        return None
    x1,y1,x2,y2 = wait_for(locate, "native Android notification permission choice")
    adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))


def open_pairing_settings(evidence):
    # On the actual Android semantics tree the whole couple header is a
    # single clickable node: title, demo badge and the top-right settings
    # link. Center-tapping that merged bounds does not hit the settings link.
    # Prefer an individual exact node, otherwise use the observed header's
    # top-right button position and verify actual route before scrolling.
    tree = ui()
    bounds = node_for(tree, "配对设置", exact=True)
    if bounds:
        tap("配对设置", exact=True)
    else:
        header = next((node for node in tree.iter("node")
                       if "我们的小屋记录" in node.get("content-desc", "")
                       and "配对设置" in node.get("content-desc", "")), None)
        assert header is not None, "Missing observed couple header"
        x1,y1,x2,y2 = map(int, re.findall(r"\d+", header.get("bounds", "")))
        adb("shell", "input", "tap", str(x1 + (x2-x1)*9//10), str(y1 + (y2-y1)//4))
        print("Tapped: 配对设置 (top-right in merged header)", flush=True)
    # Editable field semantics expose the actual text, not its visual label.
    # The real captured pairing screen exposes a distinct back/title node and
    # the login button; require both to distinguish it from the couple tab.
    wait_for(lambda: (node_for(ui(), "配对设置", exact=True)
                      and node_for(ui(), "返回", exact=True)
                      and node_for(ui(), "连接并登录", exact=True)),
             "pairing settings screen with back and login controls")
    screenshot(evidence, "05b-pairing-settings")


def verify_notification_permission(evidence):
    # Fresh emulator / same debug upgrade: opening settings must not request
    # Android permission. Only an explicit personal/companion switch may ask.
    assert not permission_granted(), "Notification permission granted before opt-in"
    assert notification_settings() == (False, False), "Notifications not default off"
    tap("我们")
    present("配对设置")
    open_pairing_settings(evidence)
    scroll_to("低打扰通知", exact=True)
    present("我的专注完成通知")
    assert not permission_granted()
    screenshot(evidence, "06-notifications-default-off")
    tap("我的专注完成通知")
    permission_button(False)
    present("系统未允许通知")
    assert not permission_granted()
    assert notification_settings() == (False, False)
    screenshot(evidence, "07-notification-denied")
    tap("我的专注完成通知")
    permission_button(True)
    wait_for(permission_granted, "notification permission granted after opt-in")
    wait_for(lambda: notification_settings() == (True, False), "personal switch only")
    tap("我的专注完成通知")
    wait_for(lambda: notification_settings() == (False, False), "personal switch disabled")
    scroll_to("搭档轻戳提醒")
    wait_for(lambda: notification_settings() == (False, True), "companion independent")
    tap("搭档轻戳提醒")
    wait_for(lambda: notification_settings() == (False, False), "companion disabled")
    screenshot(evidence, "08-notification-independent-off")
    adb("shell", "input", "keyevent", "4")
    adb("shell", "input", "keyevent", "4")
    records = adb("shell", "dumpsys", "notification")
    assert not re.search(r"NotificationRecord\([^\n]*pkg=" + re.escape(PACKAGE) + r"\b", records), "Demo mode posted a notification"
    print("PASS: actual Android permission opt-in/deny/allow + independent switches, no demo notification", flush=True)


def verify_widget_host(apk, evidence):
    assert "package:" + HOST not in adb("shell", "pm", "list", "packages", HOST), "Fresh fixture host required"
    assert "Success" in adb("install", apk, timeout=120)
    # Standard test-only AppWidgetHost binding grant on a fresh emulator.
    # No source or production package gains binding permission.
    adb("shell", "appwidget", "grantbind", "--package", HOST, "--user", "0")
    def launch_host():
        assert "Status: ok" in adb("shell", "am", "start", "-W", "-n", HOST_COMPONENT)
    try:
        launch_host()
        tap("Add fixture widget", exact=True)
        present("Widget fixture bound")
        present("暂无可信观察")
        present("打开 App 同步")
        screenshot(evidence, "09-native-widget-empty")
        tap("Resize fixture widget", exact=True)
        present("Widget fixture resized")
        present("暂无可信观察")
        screenshot(evidence, "10-native-widget-resized")
        tap("打开小屋", exact=True)
        present("开始专注")
        assert not prefs().get("flutter.meow.focus_run.v1"), "Widget click created a timer"
        screenshot(evidence, "11-widget-correct-room")
        launch_host()
        tap("Remove fixture widget", exact=True)
        present("Widget fixture removed")
        screenshot(evidence, "12-widget-removed")
        print("PASS: native widget provider bound/resized/blank in demo, real PendingIntent opens room, removed", flush=True)
    finally:
        adb("shell", "appwidget", "revokebind", "--package", HOST, "--user", "0")
        adb("uninstall", HOST)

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
    parser.add_argument("--widget-host-apk", type=Path)
    parser.add_argument("--p2-native", action="store_true")
    args = parser.parse_args()
    evidence = Path(args.evidence)
    evidence.mkdir(parents=True, exist_ok=True)
    assert adb("shell", "getprop", "ro.kernel.qemu").strip() == "1", "Require emulator"
    assert "package:" + PACKAGE not in adb("shell", "pm", "list", "packages", PACKAGE), "Fresh emulator required"
    if args.p2_native:
        assert adb("shell", "getprop", "ro.build.version.sdk").strip() == "35", "Require Android 35 for P2 checks"
    try:
        assert "Success" in adb("install", args.baseline, timeout=120)
        package_version(16)
        launch()
        present("知道了")
        screenshot(evidence, "01-baseline")
        tap("知道了")
        wait_for(lambda: prefs().get("flutter.meow.show_welcome_guide") == "false", "baseline welcome preference")
        adb("shell", "am", "force-stop", PACKAGE)
        try:
            assert "Success" in adb("install", "-r", args.candidate, timeout=120)
        except subprocess.CalledProcessError as failure:
            (evidence / "upgrade-install-error.txt").write_bytes((failure.stdout or b"") + b"\n" + (failure.stderr or b""))
            (evidence / "package-before-upgrade.txt").write_text(adb("shell", "dumpsys", "package", PACKAGE), encoding="utf-8")
            raise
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
        if args.p2_native:
            if args.widget_host_apk is None:
                raise AssertionError("P2 native smoke requires separate fixture host APK")
            tap("放弃本次专注")
            wait_for(lambda: not prefs().get(key), "demo timer canceled")
            verify_notification_permission(evidence)
            verify_widget_host(str(args.widget_host_apk), evidence)
        print("PASS: Android installed-app smoke complete (emulator, demo data; no account or production verification)", flush=True)
    finally:
        try:
            screenshot(evidence, "final")
            (evidence / "app-logcat.txt").write_text(adb("logcat", "-d", "-t", "3000"), encoding="utf-8")
        except (subprocess.SubprocessError, ET.ParseError):
            print("Final emulator evidence unavailable", flush=True)


if __name__ == "__main__":
    main()
