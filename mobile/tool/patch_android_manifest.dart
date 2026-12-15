import 'dart:io';

import 'package:meow_focus/core/config/android_manifest_patcher.dart';

void main() {
  final file = File('android/app/src/main/AndroidManifest.xml');
  if (!file.existsSync()) {
    stderr.writeln('AndroidManifest.xml not found at ${file.path}');
    exitCode = 1;
    return;
  }
  final original = file.readAsStringSync();
  final patched = patchAndroidManifestXml(original);
  if (patched != original) {
    file.writeAsStringSync(patched);
    stdout.writeln('Patched ${file.path} with INTERNET permission, cleartext traffic, and app label.');
  } else {
    stdout.writeln('${file.path} already configured.');
  }
}
