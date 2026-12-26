import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/update/release_metadata.dart';

Map<String, Object> release(String tag, {bool prerelease = false}) {
  final name = 'meow-focus-$tag-android.apk';
  return {
    'tag_name': tag,
    'draft': false,
    'prerelease': prerelease,
    'assets': [
      for (final n in [name, '$name.sha256.txt'])
        {
          'name': n,
          'state': 'uploaded',
          'size': n.endsWith('.txt') ? 96 : 83000000,
          'browser_download_url':
              '$releaseRepository/releases/download/$tag/$n',
        },
    ],
  };
}

void main() {
  test('strict stable version comparison, including multi-digit segments', () {
    expect(isNewerVersion('v1.10.0', '1.9.9'), isTrue);
    expect(isNewerVersion('v1.0.4', '1.0.4'), isFalse);
    expect(isNewerVersion('v1.0.3', '1.0.4'), isFalse);
    expect(isNewerVersion('v1.0.5-preview.1', '1.0.4'), isFalse);
    expect(isNewerVersion('v1.0.5', 'dev'), isFalse);
  });

  test('only a newer stable canonical release is eligible', () {
    final actual = UpdateRelease.fromLatest(release('v1.0.5'), '1.0.4')!;
    expect(actual.version, '1.0.5');
    expect(actual.apkName, 'meow-focus-v1.0.5-android.apk');
    expect(actual.size, 83000000);
    expect(UpdateRelease.fromLatest(release('v1.0.4'), '1.0.4'), isNull);
    expect(
      UpdateRelease.fromLatest(release('v1.0.5', prerelease: true), '1.0.4'),
      isNull,
    );
    final draft = release('v1.0.5')..['draft'] = true;
    expect(UpdateRelease.fromLatest(draft, '1.0.4'), isNull);
  });

  test('missing, duplicate, huge, or non-canonical assets fail closed', () {
    for (final mutation in ['missing', 'duplicate', 'huge', 'foreign']) {
      final raw = release('v1.0.5');
      final assets = raw['assets'] as List<Map<String, Object>>;
      switch (mutation) {
        case 'missing':
          assets.removeLast();
        case 'duplicate':
          assets.add(assets.first);
        case 'huge':
          assets.first['size'] = maxApkBytes + 1;
        case 'foreign':
          assets.first['browser_download_url'] = 'https://example.org/a.apk';
      }
      expect(
        () => UpdateRelease.fromLatest(raw, '1.0.4'),
        throwsFormatException,
      );
    }
  });

  test('only the exact release APK sha256 line is accepted', () {
    final actual = UpdateRelease.fromLatest(release('v1.0.5'), '1.0.4')!;
    final hash = List.filled(64, 'a').join();
    expect(actual.parseChecksum('$hash  ${actual.apkName}\n'), hash);
    expect(
      () => actual.parseChecksum('$hash  unrelated.apk'),
      throwsFormatException,
    );
    expect(
      () => actual.parseChecksum('deadbeef  ${actual.apkName}'),
      throwsFormatException,
    );
  });
}
