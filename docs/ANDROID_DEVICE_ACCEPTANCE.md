# Android device acceptance (P0 candidate)

This harness extends the integrated #42 candidate. A proposed opt-in GitHub
Actions job on Android 35, x86_64, remains pending separate workflow permission.
The harness can also run with a fresh local AVD and two debug APKs.

The planned runner builds the actual v1.0.7 baseline commit and the candidate
with the same disposable runner-local **debug** signature, versions 16 and 17.
It installs the old APK, dismisses the actual welcome message, verifies the
stored setting, installs the candidate with `adb install -r`, and verifies the
app setting survives. It switches between bottom tabs and presses Android
system Back (keyevent 4) to verify return to the room, then starts a real local
demo focus timer, force-stops the app, relaunches and verifies the original
persisted run ID and deadline. Screenshots and UI hierarchy from the synthetic
emulator can be inspected in the workflow artifacts. This is not a real
physical Android test, official signature/installer validation, or backend
account migration acceptance. The Android emulator job must actually pass
before calling these checks verified.

The next device stages are isolated online accounts and expired focus
settlement, then separate TLS account claim/recovery and Android Keystore
runtime verification. Keep production data, official signing secrets and user
devices out of these tests. The official v1.0.7 release is unchanged.

## P2 release-candidate extension (local, not yet executed)

The next opt-in branch is `muse-lite/p2-device-acceptance`, based on the
combined #57 candidate. This local workflow change is **not authorized for
push yet** (requires GitHub workflow scope). It must not be merged into the
release branch by default. It retains baseline 1.0.7 / version 16 and uses
version 17 only for the disposable emulator candidate; it does not change
mobile/pubspec.yaml, official signing, tags or production. The x86_64 debug
APK is for the isolated emulator, not a replacement for the officially signed
phone installation.

Additional planned assertions:

- Android runtime notifications are off after upgrade. Opening the real
  notification settings doesn't request permission. Explicit switch triggers
  actual Android 35 notification permission dialog; deny/allow and personal
  versus companion independent settings are checked in the installed app's
  device-only preference. Demo mode must not create a notification.
- A separate `com.wynxing.meow_focus.widgetfixture` test-only native host
  is compiled with platform/build tools and disposable debug signature. It
  has no Internet permissions and uses actual Android AppWidgetHost APIs.
  On the fresh emulator only, shell grants that host binding (not the real
  app). Test binds actual receiver, observes safe blank RemoteViews in demo,
  resizes, clicks actual immutable PendingIntent to open room, checks no
  focus timer was created, removes the widget, revokes host grant/uninstalls.
  This checks the system AppWidgetHost path, not Pixel Launcher placement
  or real secure account snapshots.
- Synthetic screenshots and hierarchy, emulator log and logcat uploaded
  only from this isolated run, no account or production data.
- Existing Android setup still requires actual hosted KVM/device run and
  workflow authorization; shell and Python syntax checks alone are not
  passing Android device evidence.

Sources for the isolated fixture: Android Developers
[Build a widget host](https://developer.android.com/develop/ui/views/appwidgets/host)
and AOSP CTS
[AppWidget binding test](https://android.googlesource.com/platform/cts/+/acf4a436e34e8611eb78226fedb3e516ec14d0de/tests/tests/appwidget/src/android/appwidget/cts/AppWidgetTest.java)
describe host allocation and test-only shell binding grants.

Local static preparation: the workflow YAML, Python syntax and shell syntax
were checked. The separate fixture host was actually compiled with a verified
Android 35 platform/build-tools download and Eclipse Java compiler, D8/aapt2
and a disposable debug key; apksigner verified v2/v3 and package identity.
No emulator or app was run. CI will use its standard JDK javac and ephemeral
debug keystore.

## Runner execution attempt

Workflow permission was granted and test-only PR #58 opened. Run 52284202689
built both debug APKs and passed normal mobile/server CI, but failed before
emulator boot at the runner KVM condition (no device test executed). Record
runner capability and try the officially documented software `-accel off`
mode when the hosted runner has no usable /dev/kvm. Keep boot timeout bounded,
retain diagnostics and require actual device assertions to pass. Neither a
software-emulator attempt nor an APK build alone certifies installed behavior.

Run 52288881727 confirmed that this runner actually has `/dev/kvm` and AMD
virtualization support; the local permission fix worked. Boot did not begin
because `sdkmanager` was absent from PATH. Locate the SDK used by the Gradle
build, add its command-line/platform/emulator tools, and if necessary install
the pinned official Linux command-line tools 19.0 with checked repository
checksum. This is still runner-only and does not change the candidate APK.

Run 52293724749 successfully installed the emulator and Android 35 x86_64
system image and invoked avdmanager. The emulator exited with unknown AVD
name; the two tools did not agree on their AVD directory. Use an explicit
runner-local ANDROID_AVD_HOME and AVD path, verify the ini/config files and
both tools' device lists before boot. No application device assertion has
executed yet.

Run 52298469336 successfully booted the Android 35 emulator, compiled the
widget host, installed version 16, dismissed the real baseline welcome
dialog, and checked the persisted preference. The actual in-place candidate
installation then returned exit status 1. Capture package manager stdout and
stderr plus installed package diagnostics, and check both built APK names,
version codes and signer digests before attempting the upgrade again. Do not
use uninstall, allow-downgrade or signature bypass to count as an upgrade.

Run 52303755307 proved both package names and version codes (16/17) are
correct, but the generated Gradle debug certificates differ. Android correctly
rejects replacing an installed package with a different signing identity.
For this isolated test only, use a fresh random-password ephemeral keystore
and explicitly sign both generated debug APKs with it. Verify both certificates
and package metadata before install. Do not use any official key, disable Android
signature checks, or distribute these test APKs. This tests same-signer upgrade
behavior, not official release signing.

Run 52308642751 verified the common temporary signing identity and passed the
actual in-place upgrade (welcome setting retained), system Back from bottom
tabs to room, and force-stop/relaunch of a local focus timer (original key
and deadline retained). The notification test then failed to open settings,
not to request permission. Final synthetic XML and screenshot show a merged
Flutter accessibility header bounds containing the title, demo badge, and
top-right settings button: the script tapped its center. Select the actual
settings button within that exact observed header (prefer an exact node),
assert the server field is visible to prove the route, then proceed through
notification and app widget checks.

Run 52313986467 repeated the three core PASS assertions, but full package
dump output did not contain a runtime notification permission row. An absent
row is not proof of denial or absence of a manifest declaration. Verify the
candidate APK declares `POST_NOTIFICATIONS`, then query the Android 15
PackageManager `dumpsys package check-permission <permission> <package> 0`
result directly (0 granted, -1 denied; unexpected output fails). Source:
[AOSP Android 15 DumpHelper](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android15-release/services/core/java/com/android/server/pm/DumpHelper.java).
No permission is granted or revoked by the test harness; it must still
exercise the actual runtime permission dialog.

Run 52319247073 confirmed the candidate manifest requests notifications, the
direct permission query and default-off check passed, and the actual
settings top-right tap opened pairing settings. The guard expected the visual
API-address label although the captured Android UI tree exposes the editable
value instead. Verify the distinct pairing title, back and login controls
from the actual final hierarchy before scrolling to notification settings.
