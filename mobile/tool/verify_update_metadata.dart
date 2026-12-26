// Standalone Dart verification intentionally runs without Flutter package resolution.
// ignore_for_file: avoid_relative_lib_imports

import 'dart:convert';
import 'dart:io';

import '../lib/core/config/android_manifest_patcher.dart';
import '../lib/core/update/release_metadata.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main(List<String> args) {
  final release = {
    'tag_name': 'v1.0.5',
    'draft': false,
    'prerelease': false,
    'assets': [
      for (final name in [
        'meow-focus-v1.0.5-android.apk',
        'meow-focus-v1.0.5-android.apk.sha256.txt',
      ])
        {
          'name': name,
          'state': 'uploaded',
          'size': name.endsWith('.txt') ? 96 : 83000000,
          'browser_download_url':
              '$releaseRepository/releases/download/v1.0.5/$name',
        },
    ],
  };
  check(isNewerVersion('v1.10.0', '1.9.9'), 'multi-digit compare');
  check(!isNewerVersion('v1.0.5-preview.1', '1.0.4'), 'prerelease excluded');
  check(!isNewerVersion('v1.0.4', '1.0.4'), 'equal excluded');
  check(!isNewerVersion('v1.0.3', '1.0.4'), 'downgrade excluded');
  final parsed = UpdateRelease.fromLatest(release, '1.0.4')!;
  check(parsed.version == '1.0.5', 'release version');
  final hash = List.filled(64, 'A').join();
  check(
    parsed.parseChecksum('$hash  ${parsed.apkName}\n') == hash.toLowerCase(),
    'checksum canonical',
  );
  try {
    parsed.parseChecksum('$hash  malicious.apk');
    throw StateError('wrong filename accepted');
  } on FormatException {
    // Expected.
  }
  final assets = release['assets'] as List<Map<String, Object>>;
  assets.first['browser_download_url'] = 'https://example.org/update.apk';
  try {
    UpdateRelease.fromLatest(release, '1.0.4');
    throw StateError('foreign asset accepted');
  } on FormatException {
    // Expected.
  }
  const raw =
      '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
      '<application android:label="meow_focus"></application></manifest>';
  final patched = patchAndroidManifestXml(raw);
  check(patched.contains('REQUEST_INSTALL_PACKAGES'), 'install permission');
  check(patched.contains(r'${applicationId}.updatefiles'), 'scoped provider');
  check(patched.contains('android:exported="false"'), 'provider exported');
  check(patchAndroidManifestXml(patched) == patched, 'patch not idempotent');
  if (args.isNotEmpty) {
    final actual = UpdateRelease.fromLatest(
      jsonDecode(File(args.single).readAsStringSync()),
      '1.0.3',
    );
    check(actual?.tag == 'v1.0.4', 'real GitHub release metadata');
    stdout.writeln('Live v1.0.4 release schema accepted');
  }
  stdout.writeln('All release metadata and manifest checks passed');
}
