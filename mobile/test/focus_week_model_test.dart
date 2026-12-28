import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/models/focus_week.dart';

void main() {
  test('seven chronological UTC dates include zero days and roll over', () {
    final week = FocusWeek.empty(DateTime.parse('2026-12-27T02:00:00+08:00'));
    expect(week.days.map((day) => day.date), [
      '2026-12-20',
      '2026-12-21',
      '2026-12-22',
      '2026-12-23',
      '2026-12-24',
      '2026-12-25',
      '2026-12-26',
    ]);
    expect(week.totalMinutes, 0);
    var next = week.addLocalCompletion(
      endedAt: DateTime.utc(2026, 12, 26, 23, 59),
      minutes: 37,
      coins: 37,
    );
    next = next.addLocalCompletion(
      endedAt: DateTime.utc(2026, 12, 27, 0, 1),
      minutes: 120,
      coins: 120,
    );
    expect(next.totalMinutes, 157);
    expect(next.totalSessions, 2);
    expect(next.totalCoins, 157);
    expect(next.totalDualSyncs, 0);
    expect(next.days[5].minutes, 37);
    expect(next.days.last.minutes, 120);
    expect(next.rollTo(DateTime.utc(2027, 1, 3)).totalMinutes, 0);
  });

  test('stored weeks round-trip without fabricating past records', () {
    final week = FocusWeek.empty(DateTime.utc(2026, 12, 27)).addLocalCompletion(
      endedAt: DateTime.utc(2026, 12, 27),
      minutes: 10,
      coins: 15,
    );
    final restored = FocusWeek.fromJson(
      jsonDecode(jsonEncode(week.toJson())) as Map<String, dynamic>,
    );
    expect(restored.days.last.minutes, 10);
    expect(restored.totalCoins, 15);
    expect(restored.rollTo(DateTime.utc(2026, 12, 26)).totalMinutes, 0);
  });

  test(
    'invalid, missing, reordered and non-UTC days are not silently zeroed',
    () {
      final now = DateTime.utc(2026, 12, 27);
      Map<String, dynamic> fresh() => FocusWeek.empty(now).toJson();
      final missing = fresh()..['days'] = <Object>[];
      expect(() => FocusWeek.fromJson(missing), throwsFormatException);
      final unordered = fresh();
      final days = unordered['days'] as List;
      days[1] = days.first;
      expect(() => FocusWeek.fromJson(unordered), throwsFormatException);
      final wrongTimezone = fresh()..['timezone'] = 'local';
      expect(() => FocusWeek.fromJson(wrongTimezone), throwsFormatException);
      final impossible = fresh();
      (impossible['days'] as List).last['minutes'] = -5;
      expect(() => FocusWeek.fromJson(impossible), throwsFormatException);
      final fabricated = fresh();
      (fabricated['days'] as List).last['minutes'] = 25;
      expect(() => FocusWeek.fromJson(fabricated), throwsFormatException);
    },
  );

  test('server zone must match request or explicit UTC fallback', () {
    final raw = FocusWeek.empty(DateTime.utc(2026, 12, 26)).toJson();
    raw['timezone'] = 'Asia/Shanghai';
    final local = FocusWeek.fromJson(raw, requestedTimezone: 'Asia/Shanghai');
    expect(local.timezone, 'Asia/Shanghai');
    expect(local.usedUtcFallback, isFalse);
    expect(() => local.rollTo(DateTime.now()), throwsStateError);
    expect(
      () => FocusWeek.fromJson(raw, requestedTimezone: 'America/New_York'),
      throwsFormatException,
    );
    raw['timezone'] = 'UTC';
    final fallback = FocusWeek.fromJson(
      raw,
      requestedTimezone: 'Asia/Shanghai',
    );
    expect(fallback.usedUtcFallback, isTrue);
    expect(fallback.days.last.date, local.days.last.date);
  });

  test('online totals include the server-provided settled dual sync count', () {
    final week = FocusWeek.empty(DateTime.utc(2026, 12, 27)).toJson();
    final last = (week['days'] as List).last as Map<String, dynamic>;
    last.addAll({
      'minutes': 45,
      'sessions': 2,
      'coins': 55,
      'dual_sync_sessions': 1,
    });
    final report = FocusWeek.fromJson(week);
    expect(report.totalMinutes, 45);
    expect(report.totalSessions, 2);
    expect(report.totalCoins, 55);
    expect(report.totalDualSyncs, 1);
  });
}
