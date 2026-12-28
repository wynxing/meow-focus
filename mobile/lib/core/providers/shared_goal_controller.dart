import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/focus_run.dart';
import '../models/shared_goal.dart';
import 'app_providers.dart';

class SharedGoalSnapshot {
  const SharedGoalSnapshot._(this.availability, this.view, this._scope);
  const SharedGoalSnapshot.unavailable(SharedGoalAvailability availability)
    : this._(availability, null, null);
  final SharedGoalAvailability availability;
  final SharedGoalView? view;
  final SharedGoalScope? _scope;
}

/// No cached goal progress. A write is a durable user intention scoped to the
/// secure account + server instance + specific household/cat (+ partner). The
/// current in-process scope also includes session and household generations.
class SharedGoalController {
  SharedGoalController(this._app);
  final AppController _app;
  bool _busy = false;
  bool _closed = false;

  void dispose() {
    _closed = true;
  }

  bool _current(SharedGoalScope scope) =>
      !_closed && _app.currentGoalScope == scope;

  String _key(SharedGoalScope scope) =>
      'shared-goal.v1.${base64Url.encode(utf8.encode(jsonEncode([scope.serverUrl, scope.serverId, scope.userId, scope.coupleId, scope.catId, scope.partnerId])))}';

  bool get hasPending {
    if (_closed) return false;
    final scope = _app.currentGoalScope;
    if (scope == null) return false;
    try {
      return _app.storage.loadAction(_key(scope)) != null;
    } catch (_) {
      return true;
    }
  }

  bool isCurrent(SharedGoalSnapshot snapshot) =>
      snapshot.availability == SharedGoalAvailability.ready &&
      snapshot._scope != null &&
      _current(snapshot._scope);

  static bool _jsonError(Object error, int status, String code) =>
      error is DioException &&
      error.response?.statusCode == status &&
      error.response?.data is Map &&
      (error.response?.data as Map)['error'] == code;
  static bool _status(Object error, int status) =>
      error is DioException && error.response?.statusCode == status;

  Future<SharedGoalSnapshot> fetch() async {
    final scope = _app.currentGoalScope;
    if (_closed || scope == null) {
      return SharedGoalSnapshot.unavailable(
        _closed ? SharedGoalAvailability.disconnected : _app.goalAvailability,
      );
    }
    // Pending consent or pause may have reached the server. Do not even
    // retrieve fresh shared contributions until the exact receipt is settled.
    if (hasPending) {
      return const SharedGoalSnapshot.unavailable(
        SharedGoalAvailability.pending,
      );
    }
    try {
      final raw = await _app.apiClient.fetchSharedGoal();
      if (!_current(scope)) {
        return const SharedGoalSnapshot.unavailable(
          SharedGoalAvailability.changed,
        );
      }
      final view = SharedGoalView.fromJson(raw);
      if (view.coupleId != scope.coupleId) {
        return const SharedGoalSnapshot.unavailable(
          SharedGoalAvailability.changed,
        );
      }
      return SharedGoalSnapshot._(SharedGoalAvailability.ready, view, scope);
    } catch (e) {
      if (!_current(scope)) {
        return const SharedGoalSnapshot.unavailable(
          SharedGoalAvailability.changed,
        );
      }
      // The old server has no goal route. Do not call any old writes or
      // manufacture an empty online goal as a fallback.
      if (_status(e, 404)) {
        return const SharedGoalSnapshot.unavailable(
          SharedGoalAvailability.unsupported,
        );
      }
      if (_jsonError(e, 422, 'household_unavailable')) {
        return const SharedGoalSnapshot.unavailable(
          SharedGoalAvailability.unpaired,
        );
      }
      if (_status(e, 403)) {
        return const SharedGoalSnapshot.unavailable(
          SharedGoalAvailability.changed,
        );
      }
      if (_status(e, 401)) {
        return const SharedGoalSnapshot.unavailable(
          SharedGoalAvailability.disconnected,
        );
      }
      rethrow;
    }
  }

  Future<String> submit(
    SharedGoalSnapshot snapshot,
    SharedGoalAction action, {
    int? targetMinutes,
    String? timezone,
  }) async {
    if (_busy) return '上一笔目标操作正在确认，请稍候。';
    if (!isCurrent(snapshot)) return '账号或小屋已变化，请重新读取后确认。';
    final scope = snapshot._scope!;
    final view = snapshot.view!;
    if (action == SharedGoalAction.confirm &&
        (view.state != SharedGoalState.proposed ||
            view.proposedBySelf != false)) {
      return '只能同意搭档的当前提议。';
    }
    if (action == SharedGoalAction.pause &&
        view.state != SharedGoalState.proposed &&
        view.state != SharedGoalState.active) {
      return '当前没有需要暂停的目标。';
    }
    final key = _key(scope);
    _busy = true;
    try {
      if (_app.storage.loadAction(key) != null) return '请先确认上一笔目标操作，本次未提交。';
      final cmd = SharedGoalCommand.create(
        requestId: FocusRun.newKey(),
        view: view,
        action: action,
        targetMinutes: targetMinutes,
        timezone: timezone,
      );
      // If the persistent write fails, zero network writes occur.
      await _app.storage.saveAction(key, cmd.encode());
      if (!_current(scope)) return '连接已变化，上一笔操作已保留。';
      return await _send(scope, key, cmd);
    } catch (_) {
      return '未能安全保存或确认目标操作，请重新读取后检查待确认记录。';
    } finally {
      _busy = false;
    }
  }

  /// Initiated only by the user pressing "确认或重试上一笔". No startup or
  /// reconnect auto-replay. Only a recognized receipt-not-found response
  /// permits resending the exact original payload with the same request ID.
  Future<String> reconcile() async {
    if (_busy) return '上一笔目标操作正在确认，请稍候。';
    final scope = _app.currentGoalScope;
    if (_closed || scope == null) return '请先恢复原安全账号和当前小屋。';
    final key = _key(scope);
    _busy = true;
    try {
      final pending = _app.storage.loadAction(key);
      if (pending == null) return '没有待确认的目标操作。';
      final cmd = SharedGoalCommand.decode(pending);
      if (cmd.coupleId != scope.coupleId) return '待确认操作不属于当前小屋，未提交。';
      Map<String, dynamic>? response;
      try {
        response = await _app.apiClient.fetchSharedGoalReceipt(cmd);
      } catch (e) {
        if (!_current(scope)) return '连接已变化，上一笔操作已保留。';
        if (!_jsonError(e, 404, 'receipt_not_found')) {
          return '仍无法确认上一笔目标操作，未重新提交。';
        }
      }
      if (!_current(scope)) return '连接已变化，上一笔操作已保留。';
      if (response == null) return await _send(scope, key, cmd);
      return await _finish(scope, key, cmd, response, previous: true);
    } catch (_) {
      return '上一笔目标操作仍待确认；不会自动重复提交。';
    } finally {
      _busy = false;
    }
  }

  Future<String> _send(
    SharedGoalScope scope,
    String key,
    SharedGoalCommand cmd,
  ) async {
    if (!_current(scope)) return '连接已变化，上一笔操作已保留。';
    try {
      final raw = await _app.apiClient.applySharedGoal(cmd);
      return await _finish(scope, key, cmd, raw);
    } catch (e) {
      if (!_current(scope)) return '连接已变化，上一笔操作已保留。';
      // Only explicit definitive pre-validation errors prove that this
      // payload was not applied. Other failures preserve the write-ahead
      // record for an explicit, same-scope receipt read.
      if (_jsonError(e, 400, 'invalid_goal_request') ||
          _jsonError(e, 413, 'goal_body_too_large') ||
          _jsonError(e, 415, 'json_required')) {
        await _app.storage.saveAction(key, null);
        return '服务端没有接受此提议，请核对目标分钟数与时区。';
      }
      return '目标操作暂未确认，请联网后点击「确认或重试上一笔」。';
    }
  }

  Future<String> _finish(
    SharedGoalScope scope,
    String key,
    SharedGoalCommand cmd,
    Map<String, dynamic> raw, {
    bool previous = false,
  }) async {
    if (!_current(scope)) return '连接已变化，上一笔操作已保留。';
    final receipt = SharedGoalReceipt.fromJson(raw, cmd);
    await _app.storage.saveAction(key, null);
    if (!_current(scope)) return '连接已变化，已确认原小屋操作。';
    final message = switch (receipt.outcome) {
      SharedGoalOutcome.applied => switch (cmd.action) {
        SharedGoalAction.propose => '已提出共同目标，等待搭档同意。',
        SharedGoalAction.confirm => '已收到同意回执，请刷新目标进度。',
        SharedGoalAction.pause => '已收到暂停回执，请刷新目标状态。',
      },
      SharedGoalOutcome.conflict => '目标版本已变化，请重新读取后再决定。',
      SharedGoalOutcome.notAllowed => '当前目标状态不允许这次操作，请重新读取。',
    };
    return previous ? '上一笔已确认：$message 未额外提交。' : message;
  }
}

final sharedGoalControllerProvider = Provider<SharedGoalController>((ref) {
  final controller = SharedGoalController(
    ref.watch(appControllerProvider.notifier),
  );
  ref.onDispose(controller.dispose);
  return controller;
});
