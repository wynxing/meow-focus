import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/focus_run.dart';
import '../models/quiet_note.dart';
import '../models/shared_goal.dart';
import 'app_providers.dart';

class QuietNoteSnapshot {
  const QuietNoteSnapshot._(this.availability, this.view, this._scope);
  const QuietNoteSnapshot.unavailable(SharedGoalAvailability availability)
    : this._(availability, null, null);
  final SharedGoalAvailability availability;
  final QuietNoteView? view;
  final SharedGoalScope? _scope;
}

/// No local board or draft cache. The journal stores IDs/action/revision only.
/// A read or reconnect can never write. Even a missing receipt does not cause
/// an automatic resend: the user must refresh and explicitly make a new intent.
class QuietNoteController {
  QuietNoteController(this._app);
  final AppController _app;
  bool _busy = false, _closed = false;
  void dispose() {
    _closed = true;
  }

  bool _current(SharedGoalScope scope) =>
      !_closed && _app.currentGoalScope == scope;
  String _key(SharedGoalScope scope) =>
      'quiet-notes.v1.${base64Url.encode(utf8.encode(jsonEncode([scope.serverUrl, scope.serverId, scope.userId, scope.coupleId, scope.catId, scope.partnerId])))}';
  bool get hasPending {
    final scope = _app.currentGoalScope;
    if (_closed || scope == null) return false;
    try {
      return _app.storage.loadAction(_key(scope)) != null;
    } catch (_) {
      return true;
    }
  }

  QuietNoteAction? get pendingAction {
    final scope = _app.currentGoalScope;
    if (_closed || scope == null) return null;
    try {
      final raw = _app.storage.loadAction(_key(scope));
      if (raw == null) return null;
      final intent = QuietNoteIntent.decode(raw);
      return intent.coupleId == scope.coupleId ? intent.action : null;
    } catch (_) {
      return null;
    }
  }

  bool isCurrent(QuietNoteSnapshot snapshot) =>
      snapshot.availability == SharedGoalAvailability.ready &&
      snapshot._scope != null &&
      _current(snapshot._scope!);
  static bool _status(Object error, int status) =>
      error is DioException && error.response?.statusCode == status;
  static bool _jsonError(Object error, int status, String code) =>
      error is DioException &&
      error.response?.statusCode == status &&
      error.response?.data is Map &&
      (error.response?.data as Map)['error'] == code;

  Future<QuietNoteSnapshot> fetch() async {
    final scope = _app.currentGoalScope;
    if (_closed || scope == null) {
      return QuietNoteSnapshot.unavailable(
        _closed ? SharedGoalAvailability.disconnected : _app.goalAvailability,
      );
    }
    if (hasPending || _busy) {
      return const QuietNoteSnapshot.unavailable(
        SharedGoalAvailability.pending,
      );
    }
    try {
      final raw = await _app.apiClient.fetchQuietNotes();
      if (!_current(scope) || hasPending || _busy) {
        return const QuietNoteSnapshot.unavailable(
          SharedGoalAvailability.changed,
        );
      }
      final view = QuietNoteView.fromJson(raw);
      if (view.coupleId != scope.coupleId) {
        return const QuietNoteSnapshot.unavailable(
          SharedGoalAvailability.changed,
        );
      }
      return QuietNoteSnapshot._(SharedGoalAvailability.ready, view, scope);
    } catch (error) {
      if (!_current(scope) || _status(error, 403) || _status(error, 409)) {
        return const QuietNoteSnapshot.unavailable(
          SharedGoalAvailability.changed,
        );
      }
      if (_status(error, 404)) {
        return const QuietNoteSnapshot.unavailable(
          SharedGoalAvailability.unsupported,
        );
      }
      if (_status(error, 401)) {
        return const QuietNoteSnapshot.unavailable(
          SharedGoalAvailability.disconnected,
        );
      }
      if (_jsonError(error, 422, 'household_unavailable')) {
        return const QuietNoteSnapshot.unavailable(
          SharedGoalAvailability.unpaired,
        );
      }
      // Never propagate Dio errors containing request or response data into
      // UI exception text, logs, or analytics.
      throw const FormatException('Quiet note board unavailable');
    }
  }

  Future<String> submit(
    QuietNoteSnapshot snapshot,
    QuietNoteAction action, {
    String? body,
    bool Function()? stillVisible,
  }) async {
    if (_busy) return '上一笔便签操作正在确认，请稍候。';
    if (!isCurrent(snapshot)) return '账号或小屋已变化，请重新读取。';
    final scope = snapshot._scope!;
    final view = snapshot.view!;
    if (action == QuietNoteAction.write &&
        (!view.active || body == null || !validQuietNoteText(body))) {
      return '便签须为 1–60 个有效字符，且双方均已开启。';
    }
    if (action != QuietNoteAction.write && body != null) return '未提交无效便签操作。';
    if (action == QuietNoteAction.enable && view.selfEnabled) {
      return '你已开启便签，等待搭档。';
    }
    if (action == QuietNoteAction.disable &&
        !view.selfEnabled &&
        !view.partnerEnabled) {
      return '便签当前未开启。';
    }
    _busy = true;
    final key = _key(scope);
    try {
      if (_app.storage.loadAction(key) != null) return '先确认上一笔便签操作，本次未提交。';
      final intent = QuietNoteIntent.create(FocusRun.newKey(), view, action);
      // Only metadata is persisted, before any network write.
      await _app.storage.saveAction(key, intent.encode());
      if (!_current(scope) || (stillVisible != null && !stillVisible())) {
        return '页面或连接已变化，请确认待处理记录。';
      }
      try {
        final raw = await _app.apiClient.applyQuietNote(intent, body);
        return await _finish(scope, key, intent, raw);
      } catch (error) {
        if (!_current(scope)) return '连接已变化，原操作仍待确认。';
        if (_jsonError(error, 400, 'invalid_note_request') ||
            _jsonError(error, 413, 'note_body_too_large') ||
            _jsonError(error, 415, 'json_required')) {
          await _app.storage.saveAction(key, null);
          return '服务端未接受此操作，请重新读取并核对内容。';
        }
        return '便签操作暂未确认；未自动重发，请联网后确认上一笔。';
      }
    } catch (_) {
      return '未能安全保存或确认便签操作，请检查待确认记录。';
    } finally {
      _busy = false;
    }
  }

  Future<String> reconcile() async {
    if (_busy) return '上一笔便签操作正在确认，请稍候。';
    final scope = _app.currentGoalScope;
    if (_closed || scope == null) return '恢复原安全账号与小屋后再确认。';
    final key = _key(scope);
    _busy = true;
    try {
      final raw = _app.storage.loadAction(key);
      if (raw == null) return '没有待确认的便签操作。';
      final intent = QuietNoteIntent.decode(raw);
      if (intent.coupleId != scope.coupleId) return '小屋不符，未提交。';
      Map<String, dynamic> result;
      try {
        result = await _app.apiClient.fetchQuietNoteReceipt(intent);
      } catch (error) {
        if (!_current(scope)) return '连接已变化，原操作仍待确认。';
        if (!_jsonError(error, 404, 'receipt_not_found')) {
          return '尚无法确认上一笔便签，未重新提交。';
        }
        // Missing is not a proof that an in-flight request will never arrive.
        // Version comparison makes any newly confirmed operation safe from
        // overwriting by that old command. Never reconstruct the old text.
        await _app.storage.saveAction(key, null);
        return '暂未找到原回执，不代表操作一定失败。请刷新后重新决定；如需写便签，请重新输入。未重发。';
      }
      return await _finish(scope, key, intent, result, previous: true);
    } catch (_) {
      return '上一笔便签仍待确认；不会自动重复提交。';
    } finally {
      _busy = false;
    }
  }

  Future<String> _finish(
    SharedGoalScope scope,
    String key,
    QuietNoteIntent intent,
    Map<String, dynamic> raw, {
    bool previous = false,
  }) async {
    if (!_current(scope)) return '连接已变化，原操作仍待确认。';
    final receipt = QuietNoteReceipt.fromJson(raw, intent);
    await _app.storage.saveAction(key, null);
    if (!_current(scope)) return '连接已变化，已确认原小屋操作。';
    final result = switch (receipt.outcome) {
      QuietNoteOutcome.applied => switch (intent.action) {
        QuietNoteAction.enable => '已收到开启回执，双方同意后才共享。',
        QuietNoteAction.disable => '已收到关闭回执，当前状态以刷新为准。',
        QuietNoteAction.write => '已收到便签回执，当前内容以刷新为准。',
        QuietNoteAction.retract => '已收到撤回回执，当前内容以刷新为准。',
      },
      QuietNoteOutcome.conflict => '小屋便签版本已变化，本次操作未生效。请重新确认。',
      QuietNoteOutcome.notAllowed => '当前状态不允许此操作，本次未生效。请重新确认。',
    };
    return previous ? '上一笔已确认：$result 未重发。' : result;
  }
}

final quietNoteControllerProvider = Provider<QuietNoteController>((ref) {
  final controller = QuietNoteController(
    ref.watch(appControllerProvider.notifier),
  );
  ref.onDispose(controller.dispose);
  return controller;
});
