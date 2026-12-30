// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';

import '../widgets/paper_ui.dart';
import 'release_metadata.dart';
import 'update_service.dart';

class UpdatePanel extends StatefulWidget {
  const UpdatePanel({super.key, this.service});
  final AppUpdateService? service;
  @override
  State<UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends State<UpdatePanel> {
  late final AppUpdateService _service = widget.service ?? AppUpdateService();
  String _message = '国内源优先，GitHub 备用';
  String? _version;
  UpdateRelease? _release;
  String? _checksum;
  CancelToken? _cancel;
  bool _busy = false;
  double? _progress;

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _release = null;
      _checksum = null;
      _progress = null;
      _message = '正在检查更新…';
    });
    try {
      final version = await _service.installedVersion();
      final release = await _service.check(version);
      if (!mounted) return;
      setState(() {
        _version = version;
        _release = release;
        _message = release == null ? '已是最新正式版' : '发现新版本 ${release.tag}';
      });
    } catch (_) {
      if (mounted) setState(() => _message = '两个更新源都不可用，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _error(Object error) {
    if (error is PlatformException && error.code == 'SIGNATURE') {
      return '签名不同，无法覆盖安装';
    }
    if (error is PlatformException && error.code == 'INVALID_APK') {
      return '安装包校验失败';
    }
    return '更新失败，请检查网络后重试';
  }

  Future<void> _download() async {
    final release = _release!;
    final cancellation = CancelToken();
    _cancel = cancellation;
    setState(() {
      _busy = true;
      _progress = 0;
      _message = '正在下载更新…';
    });
    try {
      final hash = await _service.download(release, cancellation, (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (!mounted) return;
      setState(() {
        _checksum = hash;
        _message = '下载校验通过，可以安装';
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _message = cancellation.isCancelled ? '已取消下载' : _error(e),
        );
      }
    } finally {
      _cancel = null;
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _install() async {
    setState(() => _busy = true);
    try {
      final result = await _service.install(_release!, _checksum!);
      if (!mounted) return;
      setState(
        () => _message = result == 'permission'
            ? '允许安装后，返回并再次点击安装'
            : '请在系统安装界面确认',
      );
    } catch (e) {
      if (mounted) setState(() => _message = _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => InkPanel(
    radius: 16,
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_version == null ? '应用更新' : '当前版本 v$_version'),
        const SizedBox(height: 8),
        Text(_message),
        if (_progress != null) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: _progress),
          Text('${(_progress! * 100).round()}%'),
        ],
        const SizedBox(height: 10),
        PaperButton(
          expand: true,
          label: _checksum != null
              ? '安装更新'
              : _release != null
              ? '下载更新（${(_release!.size / 1000000).ceil()} MB）'
              : '检查更新',
          onPressed: _busy
              ? null
              : _checksum != null
              ? _install
              : _release != null
              ? _download
              : _check,
        ),
        if (_cancel != null)
          TextButton(
            onPressed: () => _cancel?.cancel(),
            child: const Text('取消下载'),
          ),
        if (_release != null && !_busy)
          TextButton(onPressed: _check, child: const Text('重新检查')),
      ],
    ),
  );
}
