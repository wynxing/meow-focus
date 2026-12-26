import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import 'release_metadata.dart';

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
    File? file;
    RandomAccessFile? output;
    try {
      final checksumResponse = await _dio.get<String>(
        release.checksumUrl,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancellation,
      );
      final checksum = release.parseChecksum(checksumResponse.data ?? '');
      final path = (await _channel.invokeMethod<String>('prepare'))!;
      file = File(path);
      var bytes = 0;
      final response = await _dio.get<ResponseBody>(
        release.apkUrl,
        options: Options(responseType: ResponseType.stream),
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
      if (bytes != release.size || cancellation.isCancelled) {
        throw const FormatException('Incomplete APK');
      }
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
    } finally {
      _downloadActive = false;
    }
  }

  Future<String> install(UpdateRelease release, String checksum) async =>
      (await _channel.invokeMethod<String>('install', {
        'sha256': checksum,
        'version': release.version,
      }))!;
}
