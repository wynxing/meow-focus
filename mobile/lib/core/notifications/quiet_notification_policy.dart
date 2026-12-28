import 'dart:convert';

import '../models/shared_goal.dart';

/// Device-only preferences, never account identifiers or private text.
class QuietNotificationPrefs {
  const QuietNotificationPrefs({
    this.focusEnabled = false,
    this.companionEnabled = false,
    this.quietEnabled = true,
    this.quietStart = 22 * 60,
    this.quietEnd = 8 * 60,
  });
  final bool focusEnabled, companionEnabled, quietEnabled;
  final int quietStart, quietEnd;

  QuietNotificationPrefs copyWith({
    bool? focusEnabled,
    bool? companionEnabled,
    bool? quietEnabled,
    int? quietStart,
    int? quietEnd,
  }) => QuietNotificationPrefs(
    focusEnabled: focusEnabled ?? this.focusEnabled,
    companionEnabled: companionEnabled ?? this.companionEnabled,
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
    'companion_enabled': companionEnabled,
    'quiet_enabled': quietEnabled,
    'quiet_start': quietStart,
    'quiet_end': quietEnd,
  });

  static QuietNotificationPrefs decode(String? raw) {
    if (raw == null) return const QuietNotificationPrefs();
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic> ||
          (json.length != 4 && json.length != 5)) {
        return const QuietNotificationPrefs();
      }
      final companion =
          json.length == 4 && !json.containsKey('companion_enabled')
          ? false
          : json['companion_enabled'];
      final focus = json['focus_enabled'], quiet = json['quiet_enabled'];
      final start = json['quiet_start'], end = json['quiet_end'];
      if (companion is! bool ||
          focus is! bool ||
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
        companionEnabled: companion,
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

/// A live, validated partner nudge; never persist the event or its scope.
class CompanionNudgeSignal {
  const CompanionNudgeSignal({required this.scope, required this.eventAt});
  final SharedGoalScope scope;
  final DateTime eventAt;
}

CompanionNudgeSignal? parseCompanionNudge({
  required String type,
  required Map<String, dynamic> envelope,
  required SharedGoalScope? subscriptionScope,
  required SharedGoalScope? currentScope,
  required DateTime now,
}) {
  if (type != 'cat_nudge' ||
      envelope['type'] != 'cat_nudge' ||
      currentScope == null ||
      subscriptionScope != currentScope ||
      envelope['couple_id'] is! int ||
      envelope['couple_id'] != currentScope.coupleId) {
    return null;
  }
  final data = envelope['data'];
  if (data is! Map<String, dynamic> ||
      data['from_user_id'] is! int ||
      data['from_user_id'] != currentScope.partnerId ||
      data['from_user_id'] == currentScope.userId) {
    return null;
  }
  final raw = envelope['timestamp'];
  // Go emits RFC3339Nano in UTC. Reject rollover dates and timezone ambiguity.
  if (raw is! String ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?Z$')
          .hasMatch(raw)) {
    return null;
  }
  final instant = DateTime.tryParse(raw);
  if (instant == null ||
      !instant.isUtc ||
      instant.toIso8601String().substring(0, 19) != raw.substring(0, 19)) {
    return null;
  }
  final age = now.difference(instant);
  if (age.isNegative || age > const Duration(seconds: 30)) return null;
  return CompanionNudgeSignal(scope: currentScope, eventAt: instant);
}

bool mayNotifyCompanion({
  required QuietNotificationPrefs prefs,
  required CompanionNudgeSignal signal,
  required SharedGoalScope? currentScope,
  required bool background,
  required DateTime now,
}) {
  final age = now.difference(signal.eventAt);
  return prefs.companionEnabled &&
      background &&
      currentScope != null &&
      signal.scope == currentScope &&
      !prefs.quietAt(now) &&
      !age.isNegative &&
      age <= const Duration(seconds: 30);
}
