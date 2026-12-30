import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import 'release_metadata.dart';

class _IncompleteDownload implements Exception {
  const _IncompleteDownload();
}

class AppUpdateService {
  AppUpdateService({Dio? dio, MethodChannel? channel})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              headers: {'User-Agent': 'MeowFocus-Android-Updater'},
            ),
          ),
      _channel = channel ?? const MethodChannel('meow_focus/update');
  final Dio _dio;
  final MethodChannel _channel;
  static bool _downloadActive = false;

  Future<String> installedVersion() async =>
      (await _channel.invokeMethod<String>('version'))!;

  Future<UpdateRelease?> check(String installed) async {
    try {
      final response = await _dio.get<Object?>(
        mirrorLatestApi,
        options: Options(
          followRedirects: false,
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      return UpdateRelease.fromLatest(response.data, installed, mirror: true);
    } on DioException {
      // The official GitHub release remains available when the mirror is down.
    } on FormatException {
      // Reject stale, malformed or off-origin mirror metadata.
    }
    final response = await _dio.get<Object?>(latestReleaseApi);
    return UpdateRelease.fromLatest(response.data, installed);
  }

  Future<String> download(
    UpdateRelease release,
    CancelToken cancellation,
    void Function(double) progress,
  ) async {
    if (_downloadActive) throw StateError('Another update is downloading');
    _downloadActive = true;
    try {
      try {
        return await _downloadOnce(release, cancellation, progress);
      } catch (error) {
        // Only transport/incomplete-transfer failures permit fallback. A bad
        // checksum, size overflow or native signature error fails closed.
        if (!release.isMirror ||
            cancellation.isCancelled ||
            !(error is DioException ||
                error is SocketException ||
                error is HttpException ||
                error is _IncompleteDownload)) {
          rethrow;
        }
        progress(0);
        return await _downloadOnce(
          release.githubBackup,
          cancellation,
          progress,
        );
      }
    } finally {
      _downloadActive = false;
    }
  }

  Future<String> _downloadOnce(
    UpdateRelease release,
    CancelToken cancellation,
    void Function(double) progress,
  ) async {
    File? file;
    RandomAccessFile? output;
    try {
      final checksumResponse = await _dio.get<String>(
        release.checksumUrl,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: !release.isMirror,
        ),
        cancelToken: cancellation,
      );
      final checksum = release.parseChecksum(checksumResponse.data ?? '');
      final path = (await _channel.invokeMethod<String>('prepare'))!;
      file = File(path);
      var bytes = 0;
      final response = await _dio.get<ResponseBody>(
        release.apkUrl,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: !release.isMirror,
        ),
        cancelToken: cancellation,
      );
      output = await file.open(mode: FileMode.write);
      await for (final chunk in response.data!.stream) {
        if (cancellation.isCancelled) throw StateError('Cancelled');
        bytes += chunk.length;
        if (bytes > release.size || bytes > maxApkBytes) {
          throw const FormatException('APK size exceeds release metadata');
        }
        await output.writeFrom(chunk);
        progress(bytes / release.size);
      }
      await output.flush();
      await output.close();
      output = null;
      if (cancellation.isCancelled) throw StateError('Cancelled');
      if (bytes != release.size) throw const _IncompleteDownload();
      await _channel.invokeMethod<void>('verify', {
        'sha256': checksum,
        'version': release.version,
      });
      return checksum;
    } catch (_) {
      try {
        await output?.close();
        if (file != null && await file.exists()) await file.delete();
      } on FileSystemException {
        // Preserve the original download/verification error. Next prepare
        // refuses to proceed if the private cache cannot be replaced.
      }
      rethrow;
    }
  }

  Future<String> install(UpdateRelease release, String checksum) async =>
      (await _channel.invokeMethod<String>('install', {
        'sha256': checksum,
        'version': release.version,
      }))!;
}
