import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/account/secure_account_api.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/core/widget/widget_projection.dart';
import 'package:meow_focus/core/widget/widget_snapshot.dart';
import 'package:meow_focus/core/widget/widget_snapshot_bridge.dart';

import 'support/ui_test_harness.dart';

const _base = 'https://widget.example.invalid/api/v1';
Map<String, dynamic> _cat({
  String breed = 'calico',
  int mood = 93,
  int satiety = 80,
  String status = 'energetic',
}) => {
  'id': 11,
  'couple_id': 9,
  'name': 'private cat name',
  'breed': breed,
  'level': 4,
  'stage': 2,
  'mood': mood,
  'satiety': satiety,
  'visual_status': status,
  'unrelated_note': 'private note should never be projected',
};
SecureAccountSession _session(int uid) => SecureAccountSession(
  baseUrl: _base,
  serverId: 'fixture-widget-instance',
  userId: uid,
  login: 'private login',
  sessionId: List.filled(64, 'a').join(),
  accessToken: List.filled(43, 'A').join(),
  refreshToken: List.filled(43, 'B').join(),
  accessExpiresAt: DateTime.now().toUtc().add(const Duration(minutes: 15)),
  absoluteExpiresAt: DateTime.utc(2099),
);

class _WidgetClient extends ApiClient {
  _WidgetClient(this.clock);
  final DateTime Function() clock;
  String status = 'active';
  Map<String, dynamic> cat = _cat();
  bool failRead = false, loseStart = false, failAbort = false;
  int starts = 0, reads = 0, aborts = 0;
  Map<String, dynamic>? session;
  String? requestKey;
  Completer<Map<String, dynamic>>? dashboardGate;
  Completer<void>? unbindGate;
  DioException _network() => DioException(
    requestOptions: RequestOptions(),
    type: DioExceptionType.connectionError,
  );
  Map<String, dynamic> dashboard() => {
    'couple': {'id': 9, 'status': status, 'user_a_id': 1, 'user_b_id': 2},
    'cat': Map.of(cat),
    'self': {'user_id': 1, 'nickname': 'private self name', 'coins': 400},
    'partner': {'user_id': 2, 'nickname': 'private partner name', 'coins': 200},
    'recent_feeds': [
      {'note': 'private feed text'},
    ],
  };
  @override
  Future<Map<String, dynamic>> fetchDashboard() async {
    if (failRead) throw _network();
    if (dashboardGate != null) return dashboardGate!.future;
    return dashboard();
  }

  @override
  Future<Map<String, dynamic>> fetchShop() async => {};
  @override
  Future<Map<String, dynamic>> requestUnbind({bool immediate = false}) async {
    if (unbindGate != null) await unbindGate!.future;
    status = 'cooling';
    return {
      'couple': {'status': status},
    };
  }

  @override
  Future<Map<String, dynamic>> cancelUnbind() async {
    status = 'active';
    return {};
  }

  Map<String, dynamic> _response() => {'session': Map.of(session!)};
  @override
  Future<Map<String, dynamic>> startRecoverableFocus({
    required String requestId,
    required String tag,
    required int targetMinutes,
  }) async {
    starts++;
    requestKey = requestId;
    session = {
      'id': 21,
      'user_id': currentUserId,
      'target_minutes': targetMinutes,
      'status': 'running',
      'started_at': clock().toUtc().toIso8601String(),
      'coins_earned': 0,
    };
    if (loseStart) throw _network();
    return _response();
  }

  @override
  Future<Map<String, dynamic>> fetchFocusRequest(String id) async {
    reads++;
    expect(id, requestKey);
    return _response();
  }

  @override
  Future<Map<String, dynamic>> fetchFocusSession(int id) async {
    reads++;
    expect(id, 21);
    return _response();
  }

  @override
  Future<Map<String, dynamic>> abortFocus(int id) async {
    aborts++;
    expect(id, 21);
    if (failAbort) throw _network();
    session!['status'] = 'aborted';
    return _response();
  }
}

class _WidgetApp extends AppController {
  _WidgetApp(_WidgetClient client, {bool secure = true})
    : super(apiClient: client, storage: InMemorySessionStorage()) {
    if (secure) {
      client.bindAccount(
        _session(1),
        refresh: (s) async => s,
        onInvalid: offline,
      );
    } else {
      client.currentUserId = 1;
      client.authToken = 'legacy-fixture';
      client.updateBaseUrl(_base);
    }
    state = state.copyWith(
      isOnline: true,
      secureAccount: secure,
      serverUrl: client.baseUrl,
      self: const PartnerSummary(
        userId: 1,
        nickname: 'private self',
        coins: 0,
        todayFocusMinutes: 0,
        todayFeedCount: 0,
        isFocusingNow: false,
      ),
    );
  }
  void offline() => state = state.copyWith(isOnline: false);
}

class _RecordingSink implements WidgetSnapshotSink {
  final calls = <Map<String, Object>?>[];
  Completer<void>? gate;
  bool failNext = false;
  @override
  Future<void> replace(Map<String, Object>? snapshot) async {
    calls.add(snapshot);
    if (gate != null) {
      final current = gate!;
      gate = null;
      await current.future;
    }
    if (failNext) {
      failNext = false;
      throw StateError('fixture storage error');
    }
  }
}

Future<void> _flush() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final observed = DateTime.utc(2026, 12, 28, 6);
  final cat = WidgetCatEvidence.fromVerifiedDashboard(_cat(), observed)!;
  WidgetSnapshot snapshot(
    WidgetCatEvidence evidence, {
    WidgetFocusEvidence? focus,
    DateTime? now,
  }) => WidgetSnapshot.project(
    currentSecureHousehold: true,
    cat: evidence,
    focus: focus,
    now: now ?? observed,
  )!;

  test('wire has only allowlisted full-cat breed, gentle status, observation and original deadline', () {
    final focus = WidgetFocusEvidence.fromConfirmedRun(
      confirmedAt: observed,
      deadline: observed.add(const Duration(minutes: 25)),
      targetMinutes: 25,
    )!;
    final data = snapshot(cat, focus: focus).toWire();
    expect(data, {
      'schema': 1,
      'breed': 'calico',
      'vibe': 'playful',
      'cat_observed_at_ms': observed.millisecondsSinceEpoch,
      'focus_confirmed_at_ms': observed.millisecondsSinceEpoch,
      'focus_deadline_ms': observed
          .add(const Duration(minutes: 25))
          .millisecondsSinceEpoch,
    });
    final json = jsonEncode(data);
    expect(json, isNot(contains('private')));
    for (final breed in widgetBreeds) {
      expect(
        WidgetCatEvidence.fromVerifiedDashboard(
          _cat(breed: breed),
          observed,
        )?.breed,
        breed,
      );
    }
    expect(
      WidgetCatEvidence.fromVerifiedDashboard(
        _cat(breed: 'unsupported'),
        observed,
      ),
      isNull,
    );
    expect(
      WidgetCatEvidence.fromVerifiedDashboard(
        {..._cat()}..remove('mood'),
        observed,
      ),
      isNull,
    );
    expect(
      WidgetCatEvidence.fromVerifiedDashboard(
        _cat(status: 'unknown'),
        observed,
      ),
      isNull,
    );
    expect(
      WidgetCatEvidence.fromVerifiedDashboard(
        _cat(satiety: 0, status: 'hiding_box'),
        observed,
      )!.vibe,
      WidgetCatVibe.needsCare,
    );
  });
  test('clock rollback, stale cat, missing secure household and expired focus cannot fabricate time', () {
    final end = observed.add(const Duration(minutes: 10));
    final focus = WidgetFocusEvidence.fromConfirmedRun(
      confirmedAt: observed,
      deadline: end,
      targetMinutes: 10,
    )!;
    final data = snapshot(cat, focus: focus);
    expect(data.estimatedRemainingSeconds(observed), 600);
    expect(
      data.estimatedRemainingSeconds(
        end.subtract(const Duration(milliseconds: 1)),
      ),
      1,
    );
    expect(data.estimatedRemainingSeconds(end), 0);
    expect(
      data.estimatedRemainingSeconds(end.add(const Duration(hours: 1))),
      0,
    );
    expect(
      data.estimatedRemainingSeconds(
        observed.subtract(const Duration(seconds: 1)),
      ),
      isNull,
    );
    expect(
      WidgetFocusEvidence.fromConfirmedRun(
        confirmedAt: observed,
        deadline: observed,
        targetMinutes: 10,
      ),
      isNull,
    );
    expect(
      WidgetFocusEvidence.fromConfirmedRun(
        confirmedAt: observed,
        deadline: end.add(const Duration(minutes: 1)),
        targetMinutes: 10,
      ),
      isNull,
    );
    expect(
      WidgetSnapshot.project(
        currentSecureHousehold: false,
        cat: cat,
        focus: focus,
        now: observed,
      ),
      isNull,
    );
    expect(
      WidgetSnapshot.project(
        currentSecureHousehold: true,
        cat: cat,
        focus: focus,
        now: observed.add(const Duration(hours: 24)),
      ),
      isNull,
    );
    expect(
      WidgetSnapshot.project(
        currentSecureHousehold: true,
        cat: cat,
        focus: focus,
        now: observed.subtract(const Duration(seconds: 1)),
      ),
      isNull,
    );
    final futureFocus = WidgetFocusEvidence.fromConfirmedRun(
      confirmedAt: observed.add(const Duration(minutes: 1)),
      deadline: end,
      targetMinutes: 10,
    )!;
    expect(snapshot(cat, focus: futureFocus).focus, isNull);
  });
  test('serial publisher deduplicates ticks, preserves clear barrier, drops queued stale writes', () async {
    final sink = _RecordingSink();
    final publisher = WidgetSnapshotPublisher(sink);
    final a = snapshot(cat);
    final b = snapshot(
      WidgetCatEvidence.fromVerifiedDashboard(_cat(breed: 'orange'), observed)!,
    );
    final c = snapshot(
      WidgetCatEvidence.fromVerifiedDashboard(
        _cat(breed: 'ragdoll'),
        observed,
      )!,
    );
    final gate = Completer<void>();
    sink.gate = gate;
    final first = publisher.update(a);
    await _flush();
    expect(sink.calls, hasLength(1));
    final stale = publisher.update(b);
    final clear = publisher.update(null);
    final latest = publisher.update(c);
    gate.complete();
    expect(await first, isTrue);
    expect(await stale, isFalse);
    expect(await clear, isTrue);
    expect(await latest, isTrue);
    expect(sink.calls, [a.toWire(), null, c.toWire()]);
    expect(await publisher.update(c), isTrue);
    expect(sink.calls, hasLength(3));
    sink.failNext = true;
    expect(await publisher.update(null), isFalse);
    expect(await publisher.update(null), isTrue); // retry clear on next trigger
    expect(sink.calls.sublist(3), [null, null]);
  });
  test('actual method channel replace has strict snapshot and explicit clear, no network payload', () async {
    const channel = MethodChannel('meow_focus/widget');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const sink = AndroidWidgetSnapshotSink();
    await sink.replace(snapshot(cat).toWire());
    await sink.replace(null);
    expect(calls.map((c) => c.method), ['replaceSnapshot', 'replaceSnapshot']);
    expect(calls.first.arguments, snapshot(cat).toWire());
    expect(calls.last.arguments, isNull);
  });
  test('real dashboard evidence excludes incomplete/legacy/demo and clears on sync failure and logout', () async {
    final client = _WidgetClient(() => DateTime.now().toUtc());
    final app = _WidgetApp(client);
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
    );
    addTearDown(timer.dispose);
    addTearDown(app.dispose);
    expect(
      projectCurrentWidget(app, timer, now: DateTime.now()),
      isNull,
    ); // no verified dashboard
    expect(await app.syncFromServer(), isTrue);
    expect(
      projectCurrentWidget(app, timer, now: DateTime.now())?.cat.breed,
      'calico',
    );
    client.cat = {..._cat()}..remove('mood');
    expect(await app.syncFromServer(), isTrue);
    expect(projectCurrentWidget(app, timer, now: DateTime.now()), isNull);
    client.cat = _cat();
    expect(await app.syncFromServer(), isTrue);
    client.failRead = true;
    expect(await app.syncFromServer(), isFalse);
    expect(projectCurrentWidget(app, timer, now: DateTime.now()), isNull);
    client.failRead = false;
    expect(await app.syncFromServer(), isTrue);
    final logout = app.signOutSecureAccount();
    expect(projectCurrentWidget(app, timer, now: DateTime.now()), isNull);
    await logout;
    expect(projectCurrentWidget(app, timer, now: DateTime.now()), isNull);
    final legacy = _WidgetApp(_WidgetClient(DateTime.now), secure: false);
    final legacyTimer = FocusTimerNotifier(
      app: legacy,
      soundService: NoopSoundService(),
    );
    addTearDown(legacyTimer.dispose);
    addTearDown(legacy.dispose);
    expect(await legacy.syncFromServer(), isTrue);
    expect(
      projectCurrentWidget(legacy, legacyTimer, now: DateTime.now()),
      isNull,
    );
  });
  test('late dashboard during own unbind cannot restore the widget; a verified cancellation can', () async {
    final client = _WidgetClient(DateTime.now);
    final app = _WidgetApp(client);
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
    );
    addTearDown(timer.dispose);
    addTearDown(app.dispose);
    expect(await app.syncFromServer(), isTrue);
    expect(app.currentWidgetCatEvidence, isNotNull);
    final old = client.dashboard();
    final gate = Completer<Map<String, dynamic>>();
    client.dashboardGate = gate;
    final delayed = app.syncFromServer();
    final unbindGate = Completer<void>();
    client.unbindGate = unbindGate;
    final unbind = app.requestUnbind();
    expect(app.currentWidgetCatEvidence, isNull);
    gate.complete(old);
    expect(await delayed, isTrue);
    expect(app.currentWidgetCatEvidence, isNull);
    // Successful dashboard while the write is still pending must not publish.
    client.dashboardGate = null;
    expect(await app.syncFromServer(), isTrue);
    expect(app.currentWidgetCatEvidence, isNull);
    unbindGate.complete();
    await unbind;
    expect(app.currentWidgetCatEvidence, isNull);
    await app.cancelUnbind();
    expect(app.currentWidgetCatEvidence, isNotNull);
  });
  test('only original acknowledged durable focus is projected, loss/recovery and cancel never start a widget timer', () async {
    var now = DateTime.now().toUtc();
    final client = _WidgetClient(() => now)..loseStart = true;
    final app = _WidgetApp(client);
    expect(await app.syncFromServer(), isTrue);
    now = DateTime.now().toUtc();
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(timer.dispose);
    addTearDown(app.dispose);
    timer.selectPreset(10);
    await timer.startDurable();
    expect(timer.state.isPending, isTrue);
    expect(projectCurrentWidget(app, timer, now: now)?.focus, isNull);
    expect(client.starts, 1);
    await timer.recover(userRetry: true);
    expect(timer.state.isRunning, isTrue);
    expect(client.starts, 1);
    final original = projectCurrentWidget(app, timer, now: now)!;
    expect(original.focus!.deadline, now.add(const Duration(minutes: 10)));
    now = now.add(const Duration(minutes: 3));
    timer.syncClock();
    final later = projectCurrentWidget(app, timer, now: now)!;
    expect(later.toWire(), original.toWire());
    expect(later.estimatedRemainingSeconds(now), 420);
    client.failAbort = true;
    await timer.abortDurable();
    expect(timer.state.isPending, isTrue);
    expect(projectCurrentWidget(app, timer, now: now)?.focus, isNull);
    expect(client.aborts, 1);
  });
}
