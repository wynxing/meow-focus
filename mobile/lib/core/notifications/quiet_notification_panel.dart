// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_theme.dart';
import '../widgets/paper_ui.dart';
import 'quiet_notification_controller.dart';

Future<void> showQuietNotificationSettings(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const QuietNotificationPanel(),
    );

class QuietNotificationPanel extends ConsumerStatefulWidget {
  const QuietNotificationPanel({super.key});
  @override
  ConsumerState<QuietNotificationPanel> createState() =>
      _QuietNotificationPanelState();
}

class _QuietNotificationPanelState extends ConsumerState<QuietNotificationPanel>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool? _allowed, _companionAllowed;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _readPermission();
  }

  Future<void> _readPermission() async {
    final allowed = await ref
        .read(quietNotificationProvider.notifier)
        .permissionAvailable();
    if (!mounted) return;
    final partner = await ref
        .read(quietNotificationProvider.notifier)
        .companionPermissionAvailable();
    if (mounted) {
      setState(() {
        _allowed = allowed;
        _companionAllowed = partner;
      });
    }
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    String message;
    try {
      message = await action();
    } catch (_) {
      message = '通知设置暂不可用。';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = message;
    });
    await _readPermission();
  }

  static String _label(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
  Future<void> _pick(bool start) async {
    if (_busy) return;
    final prefs = ref.read(quietNotificationProvider);
    final minute = start ? prefs.quietStart : prefs.quietEnd;
    final result = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    );
    if (!mounted || result == null) return;
    final selected = result.hour * 60 + result.minute;
    final controller = ref.read(quietNotificationProvider.notifier);
    await _run(
      () => controller.setQuietHours(
        start: start ? selected : null,
        end: start ? null : selected,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(quietNotificationProvider);
    final controller = ref.read(quietNotificationProvider.notifier);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SingleChildScrollView(
        child: InkPanel(
          radius: 24,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '低打扰通知',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.risoInk,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '默认关闭。在安全共养小屋内，只有本人真实专注已结算、App 在后台仍运行时才尝试提醒。不会另开计时或保证杀进程后到达。',
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey('quiet-focus-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('我的专注完成通知'),
                value: prefs.focusEnabled,
                onChanged: _busy
                    ? null
                    : (enabled) =>
                          _run(() => controller.setFocusEnabled(enabled)),
              ),
              Text(
                _allowed == null
                    ? '正在核实系统权限…'
                    : _allowed == true
                    ? '系统通知权限可用。'
                    : '系统通知尚不可用。开启时才会请求权限；如已禁用请检查系统设置。',
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey('quiet-companion-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('搭档轻戳提醒'),
                subtitle: const Text('只在搭档主动轻戳时提醒；每台设备最多30分钟一次，不提醒其他活动。'),
                value: prefs.companionEnabled,
                onChanged: _busy
                    ? null
                    : (enabled) =>
                          _run(() => controller.setCompanionEnabled(enabled)),
              ),
              Text(
                _companionAllowed == null
                    ? '正在核实轻戳通知权限…'
                    : _companionAllowed == true
                    ? '轻戳通知权限可用。'
                    : '轻戳通知尚不可用；请检查系统设置。',
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('静默时段'),
                value: prefs.quietEnabled,
                onChanged: _busy
                    ? null
                    : (enabled) => _run(
                        () => controller.setQuietHours(enabled: enabled),
                      ),
              ),
              if (prefs.quietEnabled) ...[
                PaperButton(
                  label: '开始 ${_label(prefs.quietStart)}',
                  primary: false,
                  expand: true,
                  onPressed: _busy ? null : () => _pick(true),
                ),
                const SizedBox(height: 8),
                PaperButton(
                  label: '结束 ${_label(prefs.quietEnd)}',
                  primary: false,
                  expand: true,
                  onPressed: _busy ? null : () => _pick(false),
                ),
                const SizedBox(height: 6),
                const Text('按手机当地时间，跨午夜自动处理；开始与结束相同表示全天静默。'),
              ],
              const SizedBox(height: 8),
              const Text('系统免打扰优先。提醒为静音通用文案，不显示金币、昵称、搭档或便签；不会补发旧提醒。'),
              if (_notice != null) ...[
                const SizedBox(height: 10),
                Text(
                  _notice!,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 16),
              PaperButton(
                label: _busy ? '处理中…' : '完成',
                expand: true,
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
