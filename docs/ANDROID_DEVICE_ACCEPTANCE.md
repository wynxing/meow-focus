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
