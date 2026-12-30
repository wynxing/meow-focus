/// Strictly accept stable releases of the canonical project.
const releaseRepository = 'https://github.com/wynxing/meow-focus';
const latestReleaseApi =
    'https://api.github.com/repos/wynxing/meow-focus/releases/latest';
// Project-operated HTTPS mirror, independent of the user's account/server.
const mirrorReleaseBase = 'https://106.53.215.72/updates';
const mirrorLatestApi = '$mirrorReleaseBase/latest.json';
const maxApkBytes = 200 * 1024 * 1024;

List<int>? _version(String value) {
  final m = RegExp(r'^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$')
      .firstMatch(value);
  if (m == null) return null;
  final numbers = [for (var i = 1; i <= 3; i++) int.tryParse(m.group(i)!)];
  if (numbers.any((n) => n == null)) return null;
  return numbers.cast<int>();
}

bool isNewerVersion(String candidate, String installed) {
  final a = _version(candidate);
  final b = _version(installed);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

class UpdateRelease {
  const UpdateRelease(this.tag, this.apkUrl, this.checksumUrl, this.size);
  final String tag;
  final String apkUrl;
  final String checksumUrl;
  final int size;
  bool get isMirror => apkUrl.startsWith('$mirrorReleaseBase/');
  UpdateRelease get githubBackup {
    final base = '$releaseRepository/releases/download/$tag';
    return UpdateRelease(
      tag,
      '$base/$apkName',
      '$base/$apkName.sha256.txt',
      size,
    );
  }

  String get version => tag.substring(1);
  String get apkName => 'meow-focus-$tag-android.apk';

  static UpdateRelease? fromLatest(
    Object? json,
    String installed, {
    bool mirror = false,
  }) {
    if (json is! Map || json['draft'] != false || json['prerelease'] != false) {
      if (mirror) throw const FormatException('Invalid mirror metadata');
      return null;
    }
    final tag = json['tag_name'];
    if (tag is! String || !tag.startsWith('v') || _version(tag) == null) {
      if (mirror) throw const FormatException('Invalid mirror version');
      return null;
    }
    final newer = isNewerVersion(tag, installed);
    if (!mirror && !newer) return null;
    if (mirror && isNewerVersion(installed, tag)) {
      throw const FormatException('Mirror behind installed version');
    }
    final assets = json['assets'];
    if (assets is! List) throw const FormatException('Missing release assets');
    final name = 'meow-focus-$tag-android.apk';
    final base = mirror
        ? '$mirrorReleaseBase/$tag'
        : '$releaseRepository/releases/download/$tag';
    Map asset(String filename, int maxSize) {
      final matching = assets
          .whereType<Map>()
          .where(
            (a) =>
                a['name'] == filename &&
                a['browser_download_url'] == '$base/$filename' &&
                a['state'] == 'uploaded' &&
                a['size'] is int &&
                (a['size'] as int) > 0 &&
                (a['size'] as int) <= maxSize,
          )
          .toList();
      if (matching.length != 1) throw const FormatException('Invalid asset');
      return matching.single;
    }

    final apk = asset(name, maxApkBytes);
    asset('$name.sha256.txt', 1024);
    if (!newer) return null;
    return UpdateRelease(
      tag,
      '$base/$name',
      '$base/$name.sha256.txt',
      apk['size'] as int,
    );
  }

  String parseChecksum(String text) {
    final m = RegExp(r'^([a-fA-F0-9]{64})[ \t]+\*?([^\r\n]+)\r?\n?$')
        .firstMatch(text);
    if (m == null || m.group(2) != apkName) {
      throw const FormatException('Invalid checksum');
    }
    return m.group(1)!.toLowerCase();
  }
}
