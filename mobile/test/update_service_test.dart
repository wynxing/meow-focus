import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/update/release_metadata.dart';
import 'package:meow_focus/core/update/update_service.dart';

const _tag = 'v1.1.3';
const _apk = 'meow-focus-$_tag-android.apk';
const _mirror = '$mirrorReleaseBase/$_tag';
const _github = '$releaseRepository/releases/download/$_tag';
final _hash = List.filled(64, 'a').join();

Map<String, Object> _metadata(String base, {String tag = _tag}) {
  final apk = 'meow-focus-$tag-android.apk';
  return {
    'tag_name': tag,
    'draft': false,
    'prerelease': false,
    'assets': [
      for (final n in [apk, '$apk.sha256.txt'])
        {
          'name': n,
          'state': 'uploaded',
          'size': n.endsWith('.txt') ? 96 : 4,
          'browser_download_url': '$base/$n',
        },
    ],
  };
}

ResponseBody _json(Map<String, Object> data) => ResponseBody.fromString(
  jsonEncode(data),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final ResponseBody Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

AppUpdateService _service(_Adapter adapter) =>
    AppUpdateService(dio: Dio()..httpClientAdapter = adapter);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('domestic-only network checks and downloads without GitHub', () async {
    final adapter = _Adapter((r) {
      expect(r.uri.host, '106.53.215.72');
      expect(r.followRedirects, isFalse);
      if (r.path == mirrorLatestApi) return _json(_metadata(_mirror));
      if (r.path.endsWith('.txt')) {
        return ResponseBody.fromString('$_hash  $_apk\n', 200);
      }
      return ResponseBody.fromBytes([1, 2, 3, 4], 200);
    });
    final service = _service(adapter);
    final dir = await Directory.systemTemp.createTemp('meow-update');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/update.apk');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('meow_focus/update');
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'prepare') return file.path;
      if (call.method == 'verify') {
        expect(call.arguments, {'sha256': _hash, 'version': '1.1.3'});
        expect(await file.readAsBytes(), [1, 2, 3, 4]);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final release = (await service.check('1.1.2'))!;
    expect(release.isMirror, isTrue);
    final progress = <double>[];
    expect(await service.download(release, CancelToken(), progress.add), _hash);
    expect(progress.last, 1);
    expect(calls, ['prepare', 'verify']);
    expect(adapter.requests.map((r) => r.path), [
      mirrorLatestApi,
      '$_mirror/$_apk.sha256.txt',
      '$_mirror/$_apk',
    ]);
  });

  test('current mirror requires no GitHub access', () async {
    final adapter = _Adapter((r) {
      expect(r.path, mirrorLatestApi);
      return _json(_metadata(_mirror));
    });
    expect(await _service(adapter).check('1.1.3'), isNull);
    expect(adapter.requests, hasLength(1));
  });

  test(
    'unavailable, stale or noncanonical mirror falls back to GitHub',
    () async {
      for (final mode in ['unavailable', 'stale', 'bad-url']) {
        final adapter = _Adapter((r) {
          if (r.path == latestReleaseApi) return _json(_metadata(_github));
          if (mode == 'unavailable') return ResponseBody.fromString('', 503);
          if (mode == 'stale') {
            return _json(_metadata('$mirrorReleaseBase/v1.1.1', tag: 'v1.1.1'));
          }
          return _json(_metadata('https://example.invalid'));
        });
        final release = (await _service(adapter).check('1.1.2'))!;
        expect(release.isMirror, isFalse);
        expect(adapter.requests.map((r) => r.path), [
          mirrorLatestApi,
          latestReleaseApi,
        ]);
      }
    },
  );

  test('mirror download failure uses exact-version GitHub backup', () async {
    final adapter = _Adapter((r) {
      if (r.path == mirrorLatestApi) return _json(_metadata(_mirror));
      if (r.path.startsWith(_mirror)) return ResponseBody.fromString('', 503);
      if (r.path.endsWith('.txt'))
        return ResponseBody.fromString('$_hash  $_apk\n', 200);
      expect(r.path, '$_github/$_apk');
      return ResponseBody.fromBytes([1, 2, 3, 4], 200);
    });
    final dir = await Directory.systemTemp.createTemp('meow-update-backup');
    addTearDown(() => dir.delete(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('meow_focus/update');
    messenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'prepare') return '${dir.path}/update.apk';
      if (c.method == 'verify')
        expect(c.arguments, {'sha256': _hash, 'version': '1.1.3'});
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = _service(adapter);
    final release = (await service.check('1.1.2'))!;
    expect(await service.download(release, CancelToken(), (_) {}), _hash);
    expect(adapter.requests.map((r) => r.path), [
      mirrorLatestApi,
      '$_mirror/$_apk.sha256.txt',
      '$_github/$_apk.sha256.txt',
      '$_github/$_apk',
    ]);
  });

  test(
    'malformed checksum never tries alternate or invokes native installer',
    () async {
      final adapter = _Adapter((r) {
        if (r.path == mirrorLatestApi) return _json(_metadata(_mirror));
        expect(r.path, '$_mirror/$_apk.sha256.txt');
        return ResponseBody.fromString('bad checksum', 200);
      });
      final service = _service(adapter);
      final release = (await service.check('1.1.2'))!;
      await expectLater(
        service.download(release, CancelToken(), (_) {}),
        throwsFormatException,
      );
      expect(adapter.requests, hasLength(2));
    },
  );
}
