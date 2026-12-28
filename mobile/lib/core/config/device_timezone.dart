import 'package:flutter/services.dart';

/// Android supplies an actual IANA identifier, not a current numeric offset.
/// A numeric offset is insufficient for days spanning a daylight-saving change.
Future<String> readDeviceReportTimezone() async {
  try {
    final name = await const MethodChannel('meow_focus/device')
        .invokeMethod<String>('timezone');
    if (name == 'UTC' || name == 'GMT') return 'UTC';
    if (name != null &&
        name.length <= 100 &&
        RegExp(r'^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)+$').hasMatch(name)) {
      return name;
    }
  } catch (_) {
    // Unsupported desktop/test platform or unavailable native bridge:
    // preserve the honest UTC report rather than guessing a region.
  }
  return 'UTC';
}
