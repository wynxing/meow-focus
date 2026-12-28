/// Online statistics use server-provided completion-day buckets in the requested
/// zone. Existing demo aggregates stay in UTC; their instants cannot be reconstructed.
class FocusDay {
  const FocusDay({
    required this.date,
    this.minutes = 0,
    this.sessions = 0,
    this.coins = 0,
    this.dualSyncSessions = 0,
  });

  final String date;
  final int minutes;
  final int sessions;
  final int coins;
  final int dualSyncSessions;

  factory FocusDay.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    if (date is! String || !_isDate(date)) {
      throw const FormatException('Invalid focus date');
    }
    int count(String key) {
      final value = json[key];
      if (value is! int || value < 0) {
        throw const FormatException('Invalid focus count');
      }
      return value;
    }

    final day = FocusDay(
      date: date,
      minutes: count('minutes'),
      sessions: count('sessions'),
      coins: count('coins'),
      dualSyncSessions: count('dual_sync_sessions'),
    );
    if (day.dualSyncSessions > day.sessions ||
        (day.sessions == 0 && (day.minutes > 0 || day.coins > 0)) ||
        (day.sessions > 0 && day.minutes == 0)) {
      throw const FormatException('Inconsistent focus counts');
    }
    return day;
  }

  Map<String, dynamic> toJson() => {
    'date': date,
    'minutes': minutes,
    'sessions': sessions,
    'coins': coins,
    'dual_sync_sessions': dualSyncSessions,
  };
}

String _dateKey(DateTime instant) =>
    instant.toUtc().toIso8601String().substring(0, 10);

bool _isDate(String key) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) return false;
  final parsed = DateTime.tryParse('${key}T00:00:00Z');
  return parsed != null && _dateKey(parsed) == key;
}

class FocusWeek {
  FocusWeek._(
    List<FocusDay> days, {
    this.timezone = 'UTC',
    this.requestedTimezone = 'UTC',
  }) : days = List.unmodifiable(days);

  final String timezone;
  final String requestedTimezone;
  bool get usedUtcFallback => timezone == 'UTC' && requestedTimezone != 'UTC';

  final List<FocusDay> days;
  int get totalMinutes => days.fold(0, (total, day) => total + day.minutes);
  int get totalSessions => days.fold(0, (total, day) => total + day.sessions);
  int get totalCoins => days.fold(0, (total, day) => total + day.coins);
  int get totalDualSyncs =>
      days.fold(0, (total, day) => total + day.dualSyncSessions);

  factory FocusWeek.fromJson(
    Map<String, dynamic> json, {
    String requestedTimezone = "UTC",
  }) {
    final raw = json['days'];
    final zone = json['timezone'];
    if (zone is! String ||
        (zone != 'UTC' && zone != requestedTimezone) ||
        raw is! List ||
        raw.length != 7) {
      throw const FormatException(
        'Expected seven focus days in requested zone or UTC',
      );
    }
    final days = raw.map((entry) {
      if (entry is! Map<String, dynamic>) {
        throw const FormatException('Invalid focus day');
      }
      return FocusDay.fromJson(entry);
    }).toList();
    final first = DateTime.parse('${days.first.date}T00:00:00Z');
    for (var i = 0; i < days.length; i++) {
      if (days[i].date != _dateKey(first.add(Duration(days: i)))) {
        throw const FormatException('Focus days must be consecutive');
      }
    }
    return FocusWeek._(
      days,
      timezone: zone,
      requestedTimezone: requestedTimezone,
    );
  }

  factory FocusWeek.empty(DateTime now) {
    final utc = now.toUtc();
    final today = DateTime.utc(utc.year, utc.month, utc.day);
    return FocusWeek._([
      for (var i = 6; i >= 0; i--)
        FocusDay(date: _dateKey(today.subtract(Duration(days: i)))),
    ]);
  }

  /// Prune expired and future buckets and fill missing days with zero.
  FocusWeek rollTo(DateTime now) {
    if (timezone != 'UTC') {
      throw StateError('Online buckets must be fetched again, not relabeled');
    }
    final old = {for (final day in days) day.date: day};
    return FocusWeek._(
      FocusWeek.empty(now).days.map((day) => old[day.date] ?? day).toList(),
    );
  }

  /// Only completed local timers are added. Demo instant-settlement and fake
  /// partner activity must not become real personal focus records.
  FocusWeek addLocalCompletion({
    required DateTime endedAt,
    required int minutes,
    required int coins,
  }) {
    if (minutes <= 0 || coins < 0) {
      throw ArgumentError('Invalid completed focus session');
    }
    final rolled = rollTo(endedAt);
    final key = _dateKey(endedAt);
    return FocusWeek._([
      for (final day in rolled.days)
        if (day.date == key)
          FocusDay(
            date: day.date,
            minutes: day.minutes + minutes,
            sessions: day.sessions + 1,
            coins: day.coins + coins,
          )
        else
          day,
    ]);
  }

  Map<String, dynamic> toJson() => {
    'timezone': timezone,
    'days': days.map((day) => day.toJson()).toList(),
  };
}
