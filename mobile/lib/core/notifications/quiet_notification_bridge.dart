import 'package:flutter/services.dart';

abstract interface class QuietNotificationTransport {
  Future<bool> permissionAvailable();
  Future<bool> requestPermission();
  Future<bool> showFocusCompletion();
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
  Future<void> cancelManaged() async {
    try {
      await _channel.invokeMethod<void>('cancelManaged');
    } catch (_) {
      // No transport exception or private payload is surfaced.
    }
  }
}
