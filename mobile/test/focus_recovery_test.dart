@Timeout(Duration(seconds: 20))
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/models/focus_run.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';

import 'support/ui_test_harness.dart';

class _RecoveryClient extends ApiClient {
  _RecoveryClient(this.clock);
  DateTime Function() clock;
  String? requestKey;
  Map<String, dynamic>? session;
  bool loseStart = false;
  bool loseFinish = false;
  bool failAbort = false;
  bool missingRequest = false;
  bool missingSession = false;
  bool failRead = false;
  bool conflictStart = false;
  int starts = 0;
  int finishes = 0;
  int aborts = 0;
  int reads = 0;
  DioException _network() => DioException(
    requestOptions: RequestOptions(),
    type: DioExceptionType.connectionError,
  );
  DioException _http(int status, String error) {
    final options = RequestOptions();
    return DioException(
      requestOptions: options,
      response: Response(
        requestOptions: options,
        statusCode: status,
        data: {'error': error},
      ),
      type: DioExceptionType.badResponse,
    );
  }

  Map<String, dynamic> _response() => {
    'session': Map<String, dynamic>.of(session!),
  };
  @override
  Future<Map<String, dynamic>> startRecoverableFocus({
    required String requestId,
    required String tag,
    required int targetMinutes,
  }) async {
    starts++;
    if (conflictStart) throw _http(409, 'focus already running');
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
    if (failRead) throw _network();
    if (missingRequest) throw _http(404, 'not found');
    return _response();
  }

  @override
  Future<Map<String, dynamic>> fetchFocusSession(int id) async {
    reads++;
    expect(id, 21);
    if (failRead) throw _network();
    if (missingSession) throw _http(404, 'not found');
    return _response();
  }

  @override
  Future<Map<String, dynamic>> finishFocus(int id) async {
    finishes++;
    expect(id, 21);
    session!['status'] = 'completed';
    session!['coins_earned'] = 10;
    if (loseFinish) throw _network();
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

class _OnlineApp extends AppController {
  _OnlineApp(_RecoveryClient client, SessionStorage storage)
    : super(apiClient: client, storage: storage) {
    state = state.copyWith(isOnline: true, serverUrl: client.baseUrl);
    client.currentUserId = state.self.userId;
    client.authToken = 'test-token';
  }
  @override
  Future<bool> syncFromServer() async => true;
  void changeAccount() {
    apiClient.currentUserId = 99;
    state = state.copyWith(isOnline: false);
  }

  void switchOnlineUser(int id) {
    apiClient.currentUserId = id;
    apiClient.authToken = 'test-token';
    state = state.copyWith(
      isOnline: true,
      self: PartnerSummary(
        userId: id,
        nickname: 'fixture',
        coins: 0,
        todayFocusMinutes: 0,
        todayFeedCount: 0,
        isFocusingNow: false,
      ),
    );
  }
}

class _FailOnceClearStorage extends InMemorySessionStorage {
  bool failClear = true;
  @override
  Future<void> saveFocusRun(String? json) async {
    if (json == null && failClear) {
      failClear = false;
      throw StateError('test disk error');
    }
    await super.saveFocusRun(json);
  }
}

Future<void> _flush() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('focus journal validates fields and deadline uses ceiling', () {
    final now = DateTime.utc(2026, 12, 28);
    final run = FocusRun(
      key: '0123456789abcdef0123456789abcdef',
      online: false,
      userId: 1,
      serverUrl: 'demo',
      minutes: 10,
      tag: '学习',
      noise: '关闭',
      dualSync: false,
      phase: 'running',
      endsAt: now.add(const Duration(minutes: 10)),
    );
    final restored = FocusRun.decode(run.encode());
    expect(restored.remaining(now.add(const Duration(milliseconds: 1))), 600);
    expect(restored.remaining(now.subtract(const Duration(hours: 1))), 600);
    expect(restored.remaining(now.add(const Duration(minutes: 11))), 0);
    expect(
      () => FocusRun.decode(
        run.encode().replaceFirst('"minutes":10', '"minutes":0'),
      ),
      throwsFormatException,
    );
  });
  test(
    'local timer restarts with original deadline and settles exactly once',
    () async {
      var now = DateTime.now().toUtc();
      final storage = InMemorySessionStorage();
      final app = AppController(storage: storage);
      addTearDown(() {
        if (app.mounted) app.dispose();
      });
      final timer = FocusTimerNotifier(
        app: app,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(() {
        if (timer.mounted) timer.dispose();
      });
      timer.selectPreset(10);
      await timer.startDurable();
      expect(timer.state.isRunning, true);
      final end = FocusRun.decode(storage.loadFocusRun()!).endsAt;
      timer.dispose();
      app.dispose();
      now = now.add(const Duration(minutes: 3));
      final app2 = AppController(storage: storage);
      addTearDown(() {
        if (app2.mounted) app2.dispose();
      });
      final timer2 = FocusTimerNotifier(
        app: app2,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(() {
        if (timer2.mounted) timer2.dispose();
      });
      await _flush();
      expect(timer2.state.isRunning, true);
      expect(timer2.state.remainingSeconds, 420);
      expect(FocusRun.decode(storage.loadFocusRun()!).endsAt, end);
      now = end;
      timer2.syncClock();
      await _flush();
      expect((await app2.fetchPersonalFocusWeek()).totalMinutes, 10);
      expect(storage.loadFocusRun(), isNull);
      await timer2.recover();
      expect((await app2.fetchPersonalFocusWeek()).totalSessions, 1);
      timer2.dispose();
      app2.dispose();
    },
  );
  test('crash window after local receipt does not duplicate history', () async {
    var now = DateTime.now().toUtc();
    final storage = _FailOnceClearStorage();
    final app = AppController(storage: storage);
    addTearDown(() {
      if (app.mounted) app.dispose();
    });
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(() {
      if (timer.mounted) timer.dispose();
    });
    timer.selectPreset(10);
    await timer.startDurable();
    now = now.add(const Duration(minutes: 10));
    timer.syncClock();
    await _flush();
    expect(timer.state.isPending, true);
    expect((await app.fetchPersonalFocusWeek()).totalSessions, 1);
    timer.dispose();
    app.dispose();
    final app2 = AppController(storage: storage);
    addTearDown(() {
      if (app2.mounted) app2.dispose();
    });
    final timer2 = FocusTimerNotifier(
      app: app2,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(() {
      if (timer2.mounted) timer2.dispose();
    });
    await _flush();
    expect(storage.loadFocusRun(), isNull);
    expect((await app2.fetchPersonalFocusWeek()).totalSessions, 1);
    timer2.dispose();
    app2.dispose();
  });
  test(
    'lost online start and finish responses reconcile original session',
    () async {
      var now = DateTime.now().toUtc();
      final storage = InMemorySessionStorage();
      final api = _RecoveryClient(() => now)
        ..loseStart = true
        ..loseFinish = true;
      final app = _OnlineApp(api, storage);
      addTearDown(() {
        if (app.mounted) app.dispose();
      });
      final timer = FocusTimerNotifier(
        app: app,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(() {
        if (timer.mounted) timer.dispose();
      });
      timer.selectPreset(10);
      await timer.startDurable();
      expect(timer.state.isPending, true);
      expect(api.starts, 1);
      await timer.recover(userRetry: true);
      expect(timer.state.isRunning, true);
      expect(api.starts, 1);
      expect(FocusRun.decode(storage.loadFocusRun()!).sessionId, 21);
      now = now.add(const Duration(minutes: 10));
      timer.syncClock();
      await _flush();
      expect(api.finishes, 1);
      expect(storage.loadFocusRun(), isNull);
      expect(timer.state.completedNotice, contains('10 金币'));
      timer.dispose();
      app.dispose();
    },
  );
  test(
    'online restart restores remaining time with the original owner and ID',
    () async {
      var now = DateTime.now().toUtc();
      final storage = InMemorySessionStorage();
      final api = _RecoveryClient(() => now);
      final app = _OnlineApp(api, storage);
      addTearDown(() {
        if (app.mounted) app.dispose();
      });
      final timer = FocusTimerNotifier(
        app: app,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(() {
        if (timer.mounted) timer.dispose();
      });
      timer.selectPreset(10);
      await timer.startDurable();
      timer.dispose();
      app.dispose();
      now = now.add(const Duration(minutes: 3));
      final app2 = _OnlineApp(api, storage);
      addTearDown(() {
        if (app2.mounted) app2.dispose();
      });
      final timer2 = FocusTimerNotifier(
        app: app2,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(() {
        if (timer2.mounted) timer2.dispose();
      });
      await _flush();
      expect(timer2.state.isRunning, true);
      expect(timer2.state.remainingSeconds, 420);
      expect(api.starts, 1);
      now = now.add(const Duration(minutes: 7));
      timer2.syncClock();
      await _flush();
      expect(api.finishes, 1);
      expect(storage.loadFocusRun(), isNull);
      timer2.dispose();
      app2.dispose();
    },
  );
  test(
    'lost cancellation stays cancellation even after original deadline',
    () async {
      var now = DateTime.now().toUtc();
      final storage = InMemorySessionStorage();
      final api = _RecoveryClient(() => now)..failAbort = true;
      final app = _OnlineApp(api, storage);
      addTearDown(() {
        if (app.mounted) app.dispose();
      });
      final timer = FocusTimerNotifier(
        app: app,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(() {
        if (timer.mounted) timer.dispose();
      });
      timer.selectPreset(10);
      await timer.startDurable();
      await timer.abortDurable();
      expect(timer.state.isPending, true);
      expect(FocusRun.decode(storage.loadFocusRun()!).phase, 'abort');
      now = now.add(const Duration(minutes: 12));
      api.failAbort = false;
      await timer.recover(userRetry: true);
      expect(api.finishes, 0);
      expect(api.aborts, 2);
      expect(storage.loadFocusRun(), isNull);
      timer.dispose();
      app.dispose();
    },
  );
  test(
    'switching account cannot settle or overwrite the original run',
    () async {
      var now = DateTime.now().toUtc();
      final storage = InMemorySessionStorage();
      final api = _RecoveryClient(() => now);
      final app = _OnlineApp(api, storage);
      addTearDown(() {
        if (app.mounted) app.dispose();
      });
      final timer = FocusTimerNotifier(
        app: app,
        soundService: NoopSoundService(),
        now: () => now,
      );
      addTearDown(() {
        if (timer.mounted) timer.dispose();
      });
      timer.selectPreset(10);
      await timer.startDurable();
      final saved = storage.loadFocusRun();
      app.changeAccount();
      timer.onConnectionChanged();
      now = now.add(const Duration(minutes: 10));
      await timer.recover(userRetry: true);
      await timer.startDurable();
      expect(api.finishes, 0);
      expect(api.starts, 1);
      expect(storage.loadFocusRun(), saved);
      expect(timer.state.isPending, true);
      timer.dispose();
      app.dispose();
    },
  );
  test('stale demo journal at 15:07 cannot lock new online account', () async {
    var now = DateTime.utc(2026, 12, 29, 13, 24);
    final storage = InMemorySessionStorage();
    final demo = FocusRun(
      key: FocusRun.newKey(),
      online: false,
      userId: 1,
      serverUrl: 'demo',
      minutes: 25,
      tag: '学习',
      noise: '关闭',
      dualSync: false,
      phase: 'running',
      endsAt: now.add(const Duration(minutes: 15, seconds: 7)),
    );
    await storage.saveFocusRun(demo.encode());
    final api = _RecoveryClient(() => now);
    final app = _OnlineApp(api, storage);
    app.switchOnlineUser(42);
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(() {
      if (timer.mounted) timer.dispose();
      if (app.mounted) app.dispose();
    });
    await _flush();
    expect(timer.state.isPending, false);
    expect(timer.state.isRunning, false);
    expect(timer.state.remainingSeconds, 25 * 60);
    expect(storage.loadFocusRun(), isNull);
    expect(storage.loadParkedFocusRun(demo.ownerKey), demo.encode());
    expect(api.starts, 0);
    expect(api.reads, 0);
    expect(api.aborts, 0);
    timer.selectPreset(10);
    await timer.startDurable();
    expect(timer.state.isRunning, true);
    expect(api.starts, 1);
    expect(FocusRun.decode(storage.loadFocusRun()!).userId, 42);
    expect(storage.loadParkedFocusRun(demo.ownerKey), demo.encode());
    timer.dispose();
    app.dispose();
  });

  test('switch to another authenticated owner parks previous online journal and restores it only for original owner', () async {
    var now = DateTime.utc(2026, 12, 29);
    final storage = InMemorySessionStorage();
    final api = _RecoveryClient(() => now);
    final app = _OnlineApp(api, storage);
    app.switchOnlineUser(41);
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(() {
      if (timer.mounted) timer.dispose();
      if (app.mounted) app.dispose();
    });
    await timer.startDurable();
    final old = FocusRun.decode(storage.loadFocusRun()!);
    app.switchOnlineUser(42);
    timer.onConnectionChanged();
    await _flush();
    expect(timer.state.isPending, false);
    expect(storage.loadFocusRun(), isNull);
    expect(storage.loadParkedFocusRun(old.ownerKey), old.encode());
    expect(api.reads, 0);
    expect(api.aborts, 0);
    expect(api.finishes, 0);
    now = now.add(const Duration(minutes: 5));
    app.switchOnlineUser(41);
    timer.onConnectionChanged();
    await _flush();
    expect(timer.state.isRunning, true);
    expect(timer.state.remainingSeconds, 20 * 60);
    expect(FocusRun.decode(storage.loadFocusRun()!).key, old.key);
    expect(storage.loadParkedFocusRun(old.ownerKey), isNull);
    expect(api.starts, 1);
    expect(api.reads, 1);
    timer.dispose();
    app.dispose();
  });

  test('pending start can cancel confirmed missing receipt without replay or reward', () async {
    var now = DateTime.utc(2026, 12, 29);
    final storage = InMemorySessionStorage();
    final api = _RecoveryClient(() => now)..loseStart = true;
    final app = _OnlineApp(api, storage);
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(() {
      if (timer.mounted) timer.dispose();
      if (app.mounted) app.dispose();
    });
    await timer.startDurable();
    expect(timer.state.isPending, true);
    api.missingRequest = true;
    api.failRead = true;
    await timer.cancelPending();
    expect(timer.state.isPending, true);
    expect(storage.loadFocusRun(), isNotNull);
    api.failRead = false;
    await timer.cancelPending();
    expect(timer.state.isPending, false);
    expect(storage.loadFocusRun(), isNull);
    expect(api.starts, 1);
    expect(api.finishes, 0);
    expect(api.aborts, 0);
    timer.dispose();
    app.dispose();
  });

  test('expired missing start never creates a new timer, and conflict retry unlocks', () async {
    var now = DateTime.utc(2026, 12, 29);
    final storage = InMemorySessionStorage();
    final api = _RecoveryClient(() => now)..loseStart = true;
    final app = _OnlineApp(api, storage);
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(() {
      if (timer.mounted) timer.dispose();
      if (app.mounted) app.dispose();
    });
    await timer.startDurable();
    api.missingRequest = true;
    now = now.add(const Duration(minutes: 26));
    await timer.recover(userRetry: true);
    expect(storage.loadFocusRun(), isNull);
    expect(api.starts, 1);
    await timer.startDurable();
    api.conflictStart = true;
    await timer.recover(userRetry: true);
    expect(timer.state.isPending, false);
    expect(storage.loadFocusRun(), isNull);
    expect(api.starts, 3);
    expect(api.finishes, 0);
    timer.dispose();
    app.dispose();
  });

  test('pending cancellation preserves confirmed server completion and aborts only matching running receipt', () async {
    var now = DateTime.utc(2026, 12, 29);
    final storage = InMemorySessionStorage();
    final api = _RecoveryClient(() => now)..loseStart = true;
    final app = _OnlineApp(api, storage);
    final timer = FocusTimerNotifier(
      app: app,
      soundService: NoopSoundService(),
      now: () => now,
    );
    addTearDown(() {
      if (timer.mounted) timer.dispose();
      if (app.mounted) app.dispose();
    });
    await timer.startDurable();
    api.session!['status'] = 'completed';
    api.session!['coins_earned'] = 10;
    await timer.cancelPending();
    expect(api.aborts, 0);
    expect(timer.state.completedNotice, contains('10'));
    expect(storage.loadFocusRun(), isNull);
    await timer.startDurable();
    await timer.cancelPending();
    expect(api.aborts, 1);
    expect(api.session!['status'], 'aborted');
    expect(storage.loadFocusRun(), isNull);
    timer.dispose();
    app.dispose();
  });
}
