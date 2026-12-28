import 'package:flutter/services.dart';

abstract interface class QuietNotificationTransport {
  Future<bool> permissionAvailable();
  Future<bool> requestPermission();
  Future<bool> showFocusCompletion();
  Future<bool> companionPermissionAvailable();
  Future<bool> requestCompanionPermission();
  Future<bool> showCompanionNudge();
  Future<void> cancelFocus();
  Future<void> cancelCompanion();
  Future<void> cancelManaged();
}

/// All user-visible copy is fixed by native code. No textual payload, IDs,
/// session token, activity detail, or partner content crosses the channel.
class AndroidQuietNotificationTransport implements QuietNotificationTransport {
  const AndroidQuietNotificationTransport({
    MethodChannel channel = const MethodChannel('meow_focus/notifications'),
  }) : _channel = channel;
  final MethodChannel _channel;

  Future<bool> _bool(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> permissionAvailable() => _bool('permissionAvailable');
  @override
  Future<bool> requestPermission() => _bool('requestPermission');
  @override
  Future<bool> showFocusCompletion() => _bool('showFocusCompletion');
  @override
  Future<bool> companionPermissionAvailable() =>
      _bool('companionPermissionAvailable');
  @override
  Future<bool> requestCompanionPermission() =>
      _bool('requestCompanionPermission');
  @override
  Future<bool> showCompanionNudge() => _bool('showCompanionNudge');
  @override
  Future<void> cancelFocus() => _cancel('cancelFocus');
  @override
  Future<void> cancelCompanion() => _cancel('cancelCompanion');
  @override
  Future<void> cancelManaged() => _cancel('cancelManaged');

  Future<void> _cancel(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } catch (_) {
      // No transport exception or private payload is surfaced.
    }
  }
}
