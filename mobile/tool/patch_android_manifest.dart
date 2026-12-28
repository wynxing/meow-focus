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
    stdout.writeln(
      'Patched ${file.path} with required app permissions, updater and widget provider.',
    );
  } else {
    stdout.writeln('${file.path} already configured.');
  }
  final source = Directory('tool/android_update');
  final activity = File(
    'android/app/src/main/kotlin/com/wynxing/meow_focus/MainActivity.kt',
  );
  final paths = File('android/app/src/main/res/xml/update_paths.xml');
  activity.parent.createSync(recursive: true);
  paths.parent.createSync(recursive: true);
  File('${source.path}/MainActivity.kt').copySync(activity.path);
  File('${source.path}/AccountVault.kt')
      .copySync('${activity.parent.path}/AccountVault.kt');
  File('${source.path}/update_paths.xml').copySync(paths.path);
  for (final name in [
    'MeowWidgetProvider.kt',
    'WidgetWire.kt',
    'QuietFocusNotifications.kt',
  ]) {
    File('${source.path}/$name').copySync('${activity.parent.path}/$name');
  }
  const resources = 'android/app/src/main/res';
  for (final entry in const [
    'layout/meow_widget.xml',
    'xml/meow_widget_info.xml',
    'drawable/meow_widget_paper.xml',
    'values/meow_widget_strings.xml',
  ]) {
    final destination = File('$resources/$entry');
    destination.parent.createSync(recursive: true);
    File('${source.path}/widget_res/$entry').copySync(destination.path);
  }
}
