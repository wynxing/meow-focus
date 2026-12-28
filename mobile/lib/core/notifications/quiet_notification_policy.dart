import 'dart:convert';

import '../models/shared_goal.dart';

/// Device-only preferences, never account identifiers or private text.
class QuietNotificationPrefs {
  const QuietNotificationPrefs({
    this.focusEnabled = false,
    this.quietEnabled = true,
    this.quietStart = 22 * 60,
    this.quietEnd = 8 * 60,
  });
  final bool focusEnabled, quietEnabled;
  final int quietStart, quietEnd;

  QuietNotificationPrefs copyWith({
    bool? focusEnabled,
    bool? quietEnabled,
    int? quietStart,
    int? quietEnd,
  }) => QuietNotificationPrefs(
    focusEnabled: focusEnabled ?? this.focusEnabled,
    quietEnabled: quietEnabled ?? this.quietEnabled,
    quietStart: quietStart ?? this.quietStart,
    quietEnd: quietEnd ?? this.quietEnd,
  );

  bool quietAt(DateTime time) {
    if (!quietEnabled) return false;
    if (quietStart == quietEnd) return true;
    final local = time.toLocal();
    final minute = local.hour * 60 + local.minute;
    return quietStart < quietEnd
        ? minute >= quietStart && minute < quietEnd
        : minute >= quietStart || minute < quietEnd;
  }

  String encode() => jsonEncode({
    'focus_enabled': focusEnabled,
    'quiet_enabled': quietEnabled,
    'quiet_start': quietStart,
    'quiet_end': quietEnd,
  });

  static QuietNotificationPrefs decode(String? raw) {
    if (raw == null) return const QuietNotificationPrefs();
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic> || json.length != 4) {
        return const QuietNotificationPrefs();
      }
      final focus = json['focus_enabled'], quiet = json['quiet_enabled'];
      final start = json['quiet_start'], end = json['quiet_end'];
      if (focus is! bool ||
          quiet is! bool ||
          start is! int ||
          end is! int ||
          start < 0 ||
          start >= 1440 ||
          end < 0 ||
          end >= 1440) {
        return const QuietNotificationPrefs();
      }
      return QuietNotificationPrefs(
        focusEnabled: focus,
        quietEnabled: quiet,
        quietStart: start,
        quietEnd: end,
      );
    } catch (_) {
      return const QuietNotificationPrefs();
    }
  }
}

/// Volatile evidence of a LIVE, server-confirmed original focus completion.
/// Never serialize it, never infer it from a display message or a saved timer.
class FocusCompletionSignal {
  const FocusCompletionSignal({
    required this.scope,
    required this.deadline,
    required this.confirmedAt,
  });
  final SharedGoalScope scope;
  final DateTime deadline, confirmedAt;
}

bool mayNotifyFocus({
  required QuietNotificationPrefs prefs,
  required FocusCompletionSignal signal,
  required SharedGoalScope? currentScope,
  required bool background,
  required DateTime now,
}) {
  if (!prefs.focusEnabled ||
      !background ||
      currentScope == null ||
      signal.scope != currentScope ||
      prefs.quietAt(now)) {
    return false;
  }
  // No delayed backlog. Suppress anomalous wall clocks and old settlements.
  final sinceDeadline = signal.confirmedAt.difference(signal.deadline);
  final sinceConfirmation = now.difference(signal.confirmedAt);
  return !sinceDeadline.isNegative &&
      sinceDeadline <= const Duration(minutes: 2) &&
      !sinceConfirmation.isNegative &&
      sinceConfirmation <= const Duration(seconds: 15);
}
