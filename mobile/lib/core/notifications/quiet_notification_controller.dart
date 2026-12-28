import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/shared_goal.dart';
import '../providers/app_providers.dart';
import '../storage/session_storage.dart';
import 'quiet_notification_bridge.dart';
import 'quiet_notification_policy.dart';

const quietNotificationPrefKey = 'local-notifications.v1.preferences';

QuietNotificationPrefs _loadPrefs(SessionStorage storage) {
  try {
    return QuietNotificationPrefs.decode(
      storage.loadAction(quietNotificationPrefKey),
    );
  } catch (_) {
    return const QuietNotificationPrefs();
  }
}

/// At-most-once, best-effort local reminders. Neither permission checks nor
/// failures are allowed to retry an event or to request OS permission.
class QuietNotificationController
    extends StateNotifier<QuietNotificationPrefs> {
  QuietNotificationController({
    required SessionStorage storage,
    required QuietNotificationTransport transport,
    DateTime Function()? now,
  }) : _storage = storage,
       _transport = transport,
       _now = now ?? DateTime.now,
       super(_loadPrefs(storage));

  final SessionStorage _storage;
  final QuietNotificationTransport _transport;
  final DateTime Function() _now;
  // Only ephemeral identity markers; no old scope or receipt retained.
  final _seen = LinkedHashSet<int>();
  SharedGoalScope? _scope;
  bool _background = false, _closed = false, _settingsBusy = false;
  int _generation = 0;
  Future<void> _delivery = Future<void>.value();

  Future<void> clearVisible() {
    _generation++;
    // Queue cancellation after any already-issued OS call. Drop every older
    // pending reminder. A late permission response cannot reissue it.
    final queued = _delivery.then((_) async {
      try {
        await _transport.cancelManaged();
      } catch (_) {}
    });
    _delivery = queued;
    return queued;
  }

  void bindScope(SharedGoalScope? scope) {
    if (_closed || _scope == scope) return;
    _scope = scope;
    unawaited(clearVisible());
  }

  void setBackground(bool background) {
    if (_closed || _background == background) return;
    _background = background;
    if (!background) unawaited(clearVisible());
  }

  Future<bool> permissionAvailable() async {
    try {
      return await _transport.permissionAvailable();
    } catch (_) {
      return false;
    }
  }

  /// Only wired to the explicit user switch in settings.
  Future<String> setFocusEnabled(bool enabled) async {
    if (_closed || _settingsBusy) return '通知设置正在保存，请稍候。';
    _settingsBusy = true;
    try {
      if (enabled) {
        if (!await _transport.requestPermission()) {
          if (!_closed && state.focusEnabled) {
            state = state.copyWith(focusEnabled: false);
            await clearVisible();
            await _storage.saveAction(quietNotificationPrefKey, state.encode());
          }
          return '系统未允许通知，请在系统设置检查权限。专注正常使用。';
        }
        if (_closed) return '设置页面已关闭。';
        final updated = state.copyWith(focusEnabled: true);
        await _storage.saveAction(quietNotificationPrefKey, updated.encode());
        if (_closed) return '设置页面已关闭。';
        state = updated;
        return '个人专注完成通知已开启。';
      }
      // Disable immediately, regardless of disk success.
      state = state.copyWith(focusEnabled: false);
      final cancel = clearVisible();
      await _storage.saveAction(quietNotificationPrefKey, state.encode());
      await cancel;
      return '个人专注完成通知已关闭。';
    } catch (_) {
      return '通知设置未能完整保存，请重试；本次运行不会重新发送旧提醒。';
    } finally {
      _settingsBusy = false;
    }
  }

  Future<String> setQuietHours({bool? enabled, int? start, int? end}) async {
    if (_closed || _settingsBusy) return '通知设置正在保存，请稍候。';
    if ((start != null && (start < 0 || start >= 1440)) ||
        (end != null && (end < 0 || end >= 1440))) {
      return '静默时段无效。';
    }
    _settingsBusy = true;
    try {
      // Drop queued reminders when preferences change.
      await clearVisible();
      if (_closed) return '设置页面已关闭。';
      final changed = state.copyWith(
        quietEnabled: enabled,
        quietStart: start,
        quietEnd: end,
      );
      await _storage.saveAction(quietNotificationPrefKey, changed.encode());
      if (_closed) return '设置页面已关闭。';
      state = changed;
      return '静默时段已保存。';
    } catch (_) {
      return '静默时段保存失败，请重试。';
    } finally {
      _settingsBusy = false;
    }
  }

  Future<bool> completion(FocusCompletionSignal signal) async {
    if (_closed || !_seen.add(identityHashCode(signal))) return false;
    if (_seen.length > 64) _seen.remove(_seen.first);
    // Consume even if suppressed. No foreground, quiet-hours or permission
    // failure can create a later backlog.
    final generation = _generation;
    bool allowed() =>
        !_closed &&
        !_settingsBusy &&
        generation == _generation &&
        mayNotifyFocus(
          prefs: state,
          signal: signal,
          currentScope: _scope,
          background: _background,
          now: _now(),
        );
    if (!allowed()) return false;
    final work = _delivery.then((_) async {
      if (!allowed()) return false;
      try {
        if (!await _transport.permissionAvailable() || !allowed()) return false;
        return await _transport.showFocusCompletion();
      } catch (_) {
        return false;
      }
    });
    _delivery = work.then<void>((_) {});
    return work;
  }

  @override
  void dispose() {
    _closed = true;
    _generation++;
    super.dispose();
  }
}

final quietNotificationTransportProvider = Provider<QuietNotificationTransport>(
  (_) => const AndroidQuietNotificationTransport(),
);
final quietNotificationProvider =
    StateNotifierProvider<QuietNotificationController, QuietNotificationPrefs>(
      (ref) => QuietNotificationController(
        storage: ref.watch(sessionStorageProvider),
        transport: ref.watch(quietNotificationTransportProvider),
      ),
    );
