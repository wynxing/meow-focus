import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/account/secure_account_api.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/core/models/shared_goal.dart';
import 'package:meow_focus/core/notifications/quiet_notification_policy.dart';
import 'package:meow_focus/core/notifications/quiet_notification_bridge.dart';
import 'package:meow_focus/core/notifications/quiet_notification_controller.dart';
import 'package:meow_focus/core/notifications/quiet_notification_panel.dart';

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

class _ReminderClient extends ApiClient {
  _ReminderClient(this.clock);
  final DateTime Function() clock;
  String status = 'active';
  final events = StreamController<SseEvent>.broadcast();
  @override
  Stream<SseEvent> connectRealtimeStream() => events.stream;
  @override
  Future<Map<String, dynamic>> pair(String inviteCode) async => {};
  Map<String, dynamic> cat = _cat();
  bool failRead = false, loseStart = false, failAbort = false;
  bool failFinish = false;
  Completer<void>? finishGate;
  int finishes = 0;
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
  Future<Map<String, dynamic>> finishFocus(int id) async {
    finishes++;
    if (finishGate != null) await finishGate!.future;
    if (failFinish) throw _network();
    session!['status'] = 'completed';
    session!['coins_earned'] = 10;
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

class _ReminderApp extends AppController {
  _ReminderApp(_ReminderClient client, {bool secure = true})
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
  void cooling() => state = state.copyWith(unbindCooling: true);
}

class _Transport implements QuietNotificationTransport {
  bool allowed = true, grant = true, showResult = true;
  int requests = 0, checks = 0, shows = 0, cancels = 0;
  int companionRequests = 0, companionShows = 0, companionCancels = 0;
  bool companionGranted = true, companionAllowed = true;
  @override
  Future<bool> companionPermissionAvailable() async => companionAllowed;
  @override
  Future<bool> requestCompanionPermission() async {
    companionRequests++;
    return companionGranted;
  }

  @override
  Future<bool> showCompanionNudge() async {
    companionShows++;
    return showResult;
  }

  @override
  Future<void> cancelFocus() async {
    cancels++;
  }

  @override
  Future<void> cancelCompanion() async {
    companionCancels++;
  }

  Completer<void>? checkGate, showGate;
  @override
  Future<bool> permissionAvailable() async {
    checks++;
    if (checkGate != null) {
      final gate = checkGate!;
      checkGate = null;
      await gate.future;
    }
    return allowed;
  }

  @override
  Future<bool> requestPermission() async {
    requests++;
    return grant;
  }

  @override
  Future<bool> showFocusCompletion() async {
    shows++;
    if (showGate != null) {
      final gate = showGate!;
      showGate = null;
      await gate.future;
    }
    return showResult;
  }

  @override
  Future<void> cancelManaged() async {
    cancels++;
  }
}

const _scope = (
  serverUrl: 'https://fixture.invalid/api/v1',
  serverId: 'fixture-instance',
  sessionId: 'fixture-session',
  userId: 1,
  coupleId: 9,
  catId: 11,
  partnerId: 2,
  connectionEpoch: 1,
  householdEpoch: 1,
);
FocusCompletionSignal _signal(
  DateTime time, {
  SharedGoalScope scope = _scope,
}) => FocusCompletionSignal(
  scope: scope,
  deadline: time.subtract(const Duration(seconds: 1)),
  confirmedAt: time,
);
Future<void> _flush() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('old settings preserve focus only; independent nudge default off', () {
    final old = QuietNotificationPrefs.decode(
      '{"focus_enabled":true,"quiet_enabled":false,"quiet_start":123,"quiet_end":456}',
    );
    expect(old.focusEnabled, isTrue);
    expect(old.companionEnabled, isFalse);
    expect(old.quietEnabled, isFalse);
    expect(
      QuietNotificationPrefs.decode(
        old.copyWith(companionEnabled: true).encode(),
      ).companionEnabled,
      isTrue,
    );
    expect(
      QuietNotificationPrefs.decode(
        '{"companion_enabled":true,"focus_enabled":true,"quiet_enabled":false,"quiet_start":123}',
      ).companionEnabled,
      isFalse,
    );
  });

  Map<String, dynamic> envelope(
    DateTime at, {
    Object sender = 2,
    Object couple = 9,
  }) => {
    'type': 'cat_nudge',
    'couple_id': couple,
    'data': {'from_user_id': sender},
    'timestamp': at.toUtc().toIso8601String(),
  };

  test('strict outer SSE, peer identity, scope, UTC freshness and rollover validation', () {
    final now = DateTime.utc(2026, 12, 28, 14);
    CompanionNudgeSignal? parse(
      Map<String, dynamic> wire, {
      String type = 'cat_nudge',
      SharedGoalScope? scope = _scope,
      SharedGoalScope? stream = _scope,
    }) => parseCompanionNudge(
      type: type,
      envelope: wire,
      subscriptionScope: stream,
      currentScope: scope,
      now: now,
    );
    expect(parse(envelope(now)), isNotNull);
    expect(parse(envelope(now, sender: 1)), isNull);
    expect(parse(envelope(now, sender: 2.0)), isNull);
    expect(parse(envelope(now, couple: 8)), isNull);
    expect(parse(envelope(now, couple: 9.0)), isNull);
    expect(parse(envelope(now), type: 'cat_fed'), isNull);
    expect(parse(envelope(now), stream: null), isNull);
    expect(parse(envelope(now), scope: null), isNull);
    expect(parse(envelope(now.add(const Duration(seconds: 1)))), isNull);
    expect(parse(envelope(now.subtract(const Duration(seconds: 31)))), isNull);
    expect(
      parse({...envelope(now), 'timestamp': '2026-12-28T14:00:00'}),
      isNull,
    );
    expect(
      parse({...envelope(now), 'timestamp': '2026-11-58T14:00:00Z'}),
      isNull,
    );
    expect(parse({...envelope(now), 'data': 2}), isNull);
    expect(parse({...envelope(now), 'type': 'cat_fed'}), isNull);
  });

  test('actual realtime subscription emits only validated peer nudges; cooling suppresses', () async {
    final api = _ReminderClient(DateTime.now);
    final app = _ReminderApp(api);
    final received = <CompanionNudgeSignal>[];
    final sub = app.companionNudges.listen(received.add);
    addTearDown(() async {
      await sub.cancel();
      app.dispose();
      await api.events.close();
    });
    expect(await app.completePairing('fixture'), isNull);
    final now = DateTime.now().toUtc().subtract(
      const Duration(milliseconds: 10),
    );
    void send(Map<String, dynamic> wire) =>
        api.events.add(SseEvent(type: 'cat_nudge', data: wire));
    send(envelope(now, sender: 1));
    send(envelope(now, couple: 8));
    send(envelope(now));
    await _flush();
    expect(received, hasLength(1));
    expect(received.single.scope, app.currentReminderScope);
    app.cooling();
    send(envelope(now));
    await _flush();
    expect(received, hasLength(1));
  });

  test('nudge opt-in independent, no replay, device limit survives restart and rollback', () async {
    final storage = InMemorySessionStorage();
    final transport = _Transport();
    var now = DateTime(2026, 12, 28, 14);
    QuietNotificationController make() {
      final c = QuietNotificationController(
        storage: storage,
        transport: transport,
        now: () => now,
      );
      c.bindScope(_scope);
      c.setBackground(true);
      addTearDown(c.dispose);
      return c;
    }

    final a = make();
    CompanionNudgeSignal event() =>
        CompanionNudgeSignal(scope: _scope, eventAt: now);
    final suppressed = event();
    expect(await a.companionNudge(suppressed), isFalse);
    expect(transport.companionRequests, 0);
    transport.companionGranted = false;
    expect(await a.setCompanionEnabled(true), contains('系统未允许'));
    expect(a.state.companionEnabled, isFalse);
    transport.companionGranted = true;
    expect(await a.setCompanionEnabled(true), contains('已开启'));
    expect(a.state.focusEnabled, isFalse);
    expect(await a.companionNudge(suppressed), isFalse);
    expect(await a.companionNudge(event()), isTrue);
    expect(transport.companionShows, 1);
    await a.setFocusEnabled(false);
    expect(a.state.companionEnabled, isTrue);
    expect(transport.companionCancels, 0);
    final b = make();
    expect(b.state.companionEnabled, isTrue);
    expect(await b.companionNudge(event()), isFalse);
    now = now.subtract(const Duration(minutes: 1));
    expect(await b.companionNudge(event()), isFalse);
    now = now.add(const Duration(minutes: 31));
    expect(await b.companionNudge(event()), isTrue);
    expect(transport.companionShows, 2);
    expect(
      storage.loadAction(companionLastAttemptKey),
      now.millisecondsSinceEpoch.toString(),
    );
    await b.setCompanionEnabled(false);
    expect(transport.companionCancels, 1);
    expect(await b.companionNudge(event()), isFalse);
  });

  test('nudge foreground, quiet, blocked channel, malformed limit and old scope do not deliver', () async {
    final storage = InMemorySessionStorage();
    final transport = _Transport();
    var now = DateTime(2026, 12, 28, 14);
    final c = QuietNotificationController(
      storage: storage,
      transport: transport,
      now: () => now,
    );
    addTearDown(c.dispose);
    c.bindScope(_scope);
    await c.setCompanionEnabled(true);
    CompanionNudgeSignal event() =>
        CompanionNudgeSignal(scope: _scope, eventAt: now);
    final foreground = event();
    expect(await c.companionNudge(foreground), isFalse);
    c.setBackground(true);
    expect(await c.companionNudge(foreground), isFalse);
    transport.companionAllowed = false;
    expect(await c.companionNudge(event()), isFalse);
    transport.companionAllowed = true;
    now = DateTime(2026, 12, 28, 23);
    expect(await c.companionNudge(event()), isFalse);
    now = DateTime(2026, 12, 29, 14);
    await storage.saveAction(companionLastAttemptKey, 'broken');
    expect(await c.companionNudge(event()), isFalse);
    await storage.saveAction(companionLastAttemptKey, null);
    c.bindScope(null);
    expect(await c.companionNudge(event()), isFalse);
    expect(transport.companionShows, 0);
  });

  test('default-off, local cross-midnight quiet hours and exact edges, malformed settings fail closed', () {
    const defaults = QuietNotificationPrefs();
    expect(defaults.focusEnabled, isFalse);
    expect(defaults.quietAt(DateTime(2026, 12, 28, 21, 59)), isFalse);
    expect(defaults.quietAt(DateTime(2026, 12, 28, 22)), isTrue);
    expect(defaults.quietAt(DateTime(2026, 12, 29, 7, 59)), isTrue);
    expect(defaults.quietAt(DateTime(2026, 12, 29, 8)), isFalse);
    final allDay = defaults.copyWith(quietStart: 60, quietEnd: 60);
    expect(allDay.quietAt(DateTime(2026, 12, 28, 14)), isTrue);
    expect(
      allDay.copyWith(quietEnabled: false).quietAt(DateTime(2026, 12, 28, 14)),
      isFalse,
    );
    final sameDay = defaults.copyWith(quietStart: 8 * 60, quietEnd: 9 * 60);
    expect(sameDay.quietAt(DateTime(2026, 12, 28, 8)), isTrue);
    expect(sameDay.quietAt(DateTime(2026, 12, 28, 9)), isFalse);
    expect(
      QuietNotificationPrefs.decode(
        defaults.copyWith(focusEnabled: true).encode(),
      ).focusEnabled,
      isTrue,
    );
    expect(
      QuietNotificationPrefs.decode('{"focus_enabled":true}').focusEnabled,
      isFalse,
    );
    expect(
      QuietNotificationPrefs.decode(
        '{"focus_enabled":true,"quiet_enabled":false,"quiet_start":9000,"quiet_end":0}',
      ).focusEnabled,
      isFalse,
    );
  });

  test('only confirmed prompt event in current background scope can offer reminder', () {
    final now = DateTime(2026, 12, 28, 14);
    final event = _signal(now);
    final prefs = const QuietNotificationPrefs().copyWith(focusEnabled: true);
    bool allowed({
      QuietNotificationPrefs? config,
      SharedGoalScope? scope = _scope,
      bool background = true,
      DateTime? clock,
      FocusCompletionSignal? e,
    }) => mayNotifyFocus(
      prefs: config ?? prefs,
      signal: e ?? event,
      currentScope: scope,
      background: background,
      now: clock ?? now,
    );
    expect(allowed(), isTrue);
    expect(allowed(background: false), isFalse);
    expect(allowed(scope: null), isFalse);
    expect(
      allowed(
        scope: (
          serverUrl: _scope.serverUrl,
          serverId: _scope.serverId,
          sessionId: _scope.sessionId,
          userId: 3,
          coupleId: 9,
          catId: 11,
          partnerId: 2,
          connectionEpoch: 1,
          householdEpoch: 1,
        ),
      ),
      isFalse,
    );
    expect(allowed(config: const QuietNotificationPrefs()), isFalse);
    expect(allowed(clock: now.add(const Duration(seconds: 16))), isFalse);
    expect(allowed(clock: now.subtract(const Duration(seconds: 1))), isFalse);
    expect(
      allowed(
        e: FocusCompletionSignal(
          scope: _scope,
          deadline: now.subtract(const Duration(minutes: 3)),
          confirmedAt: now,
        ),
      ),
      isFalse,
    );
    final night = DateTime(2026, 12, 28, 23);
    expect(allowed(clock: night, e: _signal(night)), isFalse);
  });

  test('permission asked only explicitly; denial/default/foreground/quiet are consumed, not replayed', () async {
    final storage = InMemorySessionStorage();
    final transport = _Transport()..grant = false;
    var now = DateTime(2026, 12, 28, 14);
    final c = QuietNotificationController(
      storage: storage,
      transport: transport,
      now: () => now,
    );
    addTearDown(c.dispose);
    c.bindScope(_scope);
    c.setBackground(true);
    final event = _signal(now);
    expect(await c.completion(event), isFalse);
    expect(transport.requests, 0);
    expect(transport.shows, 0);
    expect(await c.setFocusEnabled(true), contains('系统未允许'));
    expect(c.state.focusEnabled, isFalse);
    expect(transport.requests, 1);
    transport.grant = true;
    expect(await c.setFocusEnabled(true), contains('已开启'));
    expect(c.state.focusEnabled, isTrue);
    expect(await c.completion(event), isFalse);
    c.setBackground(false);
    final foreground = _signal(now);
    expect(await c.completion(foreground), isFalse);
    c.setBackground(true);
    expect(await c.completion(foreground), isFalse);
    now = DateTime(2026, 12, 28, 23);
    final night = _signal(now);
    expect(await c.completion(night), isFalse);
    now = DateTime(2026, 12, 29, 14);
    transport.allowed = false;
    final denied = _signal(now);
    expect(await c.completion(denied), isFalse);
    transport.allowed = true;
    expect(await c.completion(denied), isFalse);
    final good = _signal(now);
    expect(await c.completion(good), isTrue);
    expect(await c.completion(good), isFalse);
    expect(transport.shows, 1);
    expect(transport.requests, 2); // never silently asks again
    final persisted = jsonDecode(storage.loadAction(quietNotificationPrefKey)!);
    expect(persisted.keys.toSet(), {
      'focus_enabled',
      'companion_enabled',
      'quiet_enabled',
      'quiet_start',
      'quiet_end',
    });
  });

  test('late permission response after scope change and in-flight notify after disabling cannot survive clear', () async {
    final transport = _Transport();
    final now = DateTime(2026, 12, 28, 14);
    final c = QuietNotificationController(
      storage: InMemorySessionStorage(),
      transport: transport,
      now: () => now,
    );
    addTearDown(c.dispose);
    c.bindScope(_scope);
    c.setBackground(true);
    await c.setFocusEnabled(true);
    final check = Completer<void>();
    transport.checkGate = check;
    final pending = c.completion(_signal(now));
    await _flush();
    expect(transport.checks, 1);
    c.bindScope(null);
    check.complete();
    expect(await pending, isFalse);
    expect(transport.shows, 0);
    c.bindScope(_scope);
    final show = Completer<void>();
    transport.showGate = show;
    final delivered = c.completion(_signal(now));
    await _flush();
    expect(transport.shows, 1);
    final disable = c.setFocusEnabled(false);
    expect(c.state.focusEnabled, isFalse);
    final before = transport.cancels;
    show.complete();
    await delivered;
    expect(await disable, contains('已关闭'));
    expect(transport.cancels, greaterThan(before));
    expect(await c.completion(_signal(now)), isFalse);
    expect(transport.shows, 1);
  });

  test(
    'method channel uses fixed operations and no free text or IDs',
    () async {
      const channel = MethodChannel('meow_focus/notifications');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method.startsWith('cancel') ? null : true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const bridge = AndroidQuietNotificationTransport();
      expect(await bridge.permissionAvailable(), isTrue);
      expect(await bridge.requestPermission(), isTrue);
      expect(await bridge.showFocusCompletion(), isTrue);
      expect(await bridge.companionPermissionAvailable(), isTrue);
      expect(await bridge.requestCompanionPermission(), isTrue);
      expect(await bridge.showCompanionNudge(), isTrue);
      await bridge.cancelFocus();
      await bridge.cancelCompanion();
      await bridge.cancelManaged();
      expect(calls.map((c) => c.method), [
        'permissionAvailable',
        'requestPermission',
        'showFocusCompletion',
        'companionPermissionAvailable',
        'requestCompanionPermission',
        'showCompanionNudge',
        'cancelFocus',
        'cancelCompanion',
        'cancelManaged',
      ]);
      expect(calls.every((c) => c.arguments == null), isTrue);
    },
  );

  test('live durable server completion creates exactly one signal; overdue recovery cannot mint notification', () async {
    var now = DateTime.now().toUtc();
    final api = _ReminderClient(() => now);
    final app = _ReminderApp(api);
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
    expect(timer.state.notificationCompletion, isNull);
    now = now.add(const Duration(minutes: 10));
    timer.syncClock();
    await _flush();
    final event = timer.state.notificationCompletion;
    expect(event, isNotNull);
    expect(event!.scope, app.currentGoalScope);
    expect(event.deadline, now);
    expect(api.finishes, 1);
    await timer.recover();
    expect(identical(timer.state.notificationCompletion, event), isTrue);
    expect(api.finishes, 1);
    await timer.startDurable();
    expect(timer.state.notificationCompletion, isNull);
    api.failFinish = true;
    now = now.add(const Duration(minutes: 10));
    timer.syncClock();
    await _flush();
    expect(timer.state.isPending, isTrue);
    expect(timer.state.notificationCompletion, isNull);
    api.failFinish = false;
    await timer.recover(userRetry: true);
    expect(timer.state.completedNotice, isNotNull);
    expect(timer.state.notificationCompletion, isNull);
  });

  test(
    'cooling during delayed finish and demo cannot mint notification',
    () async {
      var now = DateTime.now().toUtc();
      final api = _ReminderClient(() => now);
      final app = _ReminderApp(api);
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
      final gate = Completer<void>();
      api.finishGate = gate;
      now = now.add(const Duration(minutes: 10));
      timer.syncClock();
      await _flush();
      app.cooling();
      api.status = 'cooling';
      gate.complete();
      await _flush();
      expect(timer.state.completedNotice, isNotNull);
      expect(timer.state.notificationCompletion, isNull);
      final demo = AppController(storage: InMemorySessionStorage());
      final demoTimer = FocusTimerNotifier(
        app: demo,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(demoTimer.dispose);
      addTearDown(demo.dispose);
      demoTimer.selectPreset(10);
      await demoTimer.startDurable();
      now = now.add(const Duration(minutes: 10));
      demoTimer.syncClock();
      await _flush();
      expect(demoTimer.state.notificationCompletion, isNull);
    },
  );

  testWidgets(
    'small settings opens default off and requests OS only on explicit switch',
    (tester) async {
      tester.view.physicalSize = tinyPhone;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final t = _Transport()..grant = false;
      final storage = InMemorySessionStorage();
      final app = AppController(storage: storage);
      final c = QuietNotificationController(storage: storage, transport: t);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith((_) => app),
            quietNotificationProvider.overrideWith((_) => c),
          ],
          child: const MaterialApp(
            home: Scaffold(body: QuietNotificationPanel()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final toggle = find.byKey(const ValueKey('quiet-focus-switch'));
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('quiet-companion-switch')),
            )
            .value,
        isFalse,
      );
      expect(t.companionRequests, 0);
      expect(t.requests, 0);
      await tester.ensureVisible(toggle);
      await tester.pump();
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.requests, 1);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(find.textContaining('系统未允许通知'), findsOneWidget);
      t.grant = true;
      await tester.ensureVisible(toggle);
      await tester.pump();
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.requests, 2);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(t.shows, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  test('native template guards low-importance, lockscreen privacy, DND and user permission', () {
    final native = File('tool/android_update/QuietFocusNotifications.kt')
        .readAsStringSync();
    final activity = File('tool/android_update/MainActivity.kt')
        .readAsStringSync();
    expect(native, contains('IMPORTANCE_LOW'));
    expect(native, contains('VISIBILITY_SECRET'));
    expect(native, contains('INTERRUPTION_FILTER_ALL'));
    expect(native, contains('setBypassDnd(false)'));
    expect(native, contains('setSound(null, null)'));
    expect(native, isNot(contains('AlarmManager')));
    expect(native, isNot(contains('startService')));
    expect(activity, contains('Manifest.permission.POST_NOTIFICATIONS'));
    expect(activity, contains('"requestPermission" ->'));
    expect(activity, contains('"requestCompanionPermission" ->'));
    expect(native, contains('meow_companion_nudge_quiet_v1'));
    expect(native, contains('COMPANION_NOTICE_ID = 4139'));
    expect(native, contains('MeowWidgetProvider.open(context, !companion)'));
  });
}
