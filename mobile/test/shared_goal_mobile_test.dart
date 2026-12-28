import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/account/secure_account_api.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/models/shared_goal.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/providers/shared_goal_controller.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/features/couple/presentation/shared_goal_sheet.dart';

import 'support/ui_test_harness.dart';

const _base = 'https://goal.example.invalid/api/v1';
SecureAccountSession _session(int uid, String server) => SecureAccountSession(
  baseUrl: _base,
  serverId: server,
  userId: uid,
  login: 'fixture',
  sessionId: List.filled(64, 'a').join(),
  accessToken: List.filled(43, 'A').join(),
  refreshToken: List.filled(43, 'B').join(),
  accessExpiresAt: DateTime.now().toUtc().add(const Duration(minutes: 15)),
  absoluteExpiresAt: DateTime.utc(2099),
);

Map<String, dynamic> _none(int cp) => {
  'couple_id': cp,
  'revision': 0,
  'state': 'none',
};
Map<String, dynamic> _proposed(int cp, {bool mine = false, int rev = 1}) => {
  'couple_id': cp,
  'revision': rev,
  'state': 'proposed',
  'target_minutes': 30,
  'timezone': 'Asia/Shanghai',
  'proposed_by_self': mine,
};
Map<String, dynamic> _active(int cp, {int rev = 2}) => {
  'couple_id': cp,
  'revision': rev,
  'state': 'active',
  'target_minutes': 30,
  'timezone': 'Asia/Shanghai',
  'active_from': '2026-12-27T16:00:00Z',
  'progress': {
    'date': '2026-12-28',
    'total_minutes': 25,
    'self_minutes': 10,
    'reached': false,
  },
};

class _GoalClient extends ApiClient {
  _GoalClient({
    this.uid = 1,
    this.cp = 9,
    this.cat = 11,
    this.partner = 2,
    this.server = 'fixture-instance-one',
  }) {
    view = _none(cp);
  }
  final int uid, cp, cat, partner;
  final String server;
  late Map<String, dynamic> view;
  int? dashboardCatCouple;
  bool oldBackend = false,
      failRead = false,
      loseBefore = false,
      loseAfter = false,
      oldReceipt = false,
      malformed = false;
  int reads = 0, lookups = 0;
  final writes = <SharedGoalCommand>[];
  final receipts = <String, Map<String, dynamic>>{};
  Completer<Map<String, dynamic>>? delayedRead;

  DioException _error([int? status, Object? body]) {
    final opts = RequestOptions();
    return DioException(
      requestOptions: opts,
      type: status == null
          ? DioExceptionType.connectionError
          : DioExceptionType.badResponse,
      response: status == null
          ? null
          : Response(requestOptions: opts, statusCode: status, data: body),
    );
  }

  @override
  Future<Map<String, dynamic>> fetchDashboard() async => {
    'couple': {
      'id': cp,
      'status': 'active',
      'user_a_id': uid,
      'user_b_id': partner,
    },
    'cat': {
      'id': cat,
      'couple_id': dashboardCatCouple ?? cp,
      'name': '奶糖',
      'level': 1,
      'stage': 1,
    },
    'self': {'user_id': uid, 'nickname': '我'},
    'partner': {'user_id': partner, 'nickname': '搭档'},
  };
  @override
  Future<Map<String, dynamic>> fetchShop() async => {};
  @override
  Future<Map<String, dynamic>> fetchSharedGoal() async {
    reads++;
    if (oldBackend) throw _error(404, '404 page not found');
    if (failRead) throw _error();
    return delayedRead == null ? Map.of(view) : await delayedRead!.future;
  }

  @override
  Future<Map<String, dynamic>> applySharedGoal(SharedGoalCommand cmd) async {
    writes.add(cmd);
    if (oldBackend) throw _error(404, '404 page not found');
    if (loseBefore) throw _error();
    final receipt = receipts.putIfAbsent(cmd.requestId, () {
      if (cmd.expectedRevision != view['revision']) {
        return {
          'request_id': cmd.requestId,
          'outcome': 'conflict',
          'revision': view['revision'],
        };
      }
      final rev = cmd.expectedRevision + 1;
      view = switch (cmd.action) {
        SharedGoalAction.propose => {
          'couple_id': cp,
          'revision': rev,
          'state': 'proposed',
          'target_minutes': cmd.targetMinutes,
          'timezone': cmd.timezone,
          'proposed_by_self': true,
        },
        SharedGoalAction.confirm => _active(cp, rev: rev),
        SharedGoalAction.pause => {
          'couple_id': cp,
          'revision': rev,
          'state': 'paused',
          'target_minutes': 30,
          'timezone': 'Asia/Shanghai',
        },
      };
      return {
        'request_id': cmd.requestId,
        'outcome': 'applied',
        'revision': rev,
      };
    });
    if (loseAfter) throw _error();
    if (malformed) return {...receipt, 'request_id': 'wrong'};
    return receipt;
  }

  @override
  Future<Map<String, dynamic>> fetchSharedGoalReceipt(
    SharedGoalCommand cmd,
  ) async {
    lookups++;
    if (oldReceipt) throw _error(404, '404 page not found');
    return receipts[cmd.requestId] ??
        (throw _error(404, {'error': 'receipt_not_found'}));
  }
}

class _GoalApp extends AppController {
  _GoalApp(_GoalClient client, SessionStorage storage, {bool secure = true})
    : super(apiClient: client, storage: storage) {
    if (secure) {
      client.bindAccount(
        _session(client.uid, client.server),
        refresh: (s) async => s,
        onInvalid: () => offline(),
      );
    } else {
      client.currentUserId = client.uid;
      client.authToken = 'legacy-token';
      client.updateBaseUrl(_base);
    }
    state = state.copyWith(
      isOnline: true,
      secureAccount: secure,
      serverUrl: client.baseUrl,
      self: PartnerSummary(
        userId: client.uid,
        nickname: '我',
        coins: 0,
        todayFocusMinutes: 0,
        todayFeedCount: 0,
        isFocusingNow: false,
      ),
    );
  }
  void cooling() => state = state.copyWith(unbindCooling: true);
  void offline() => state = state.copyWith(isOnline: false);
}

Future<_GoalApp> _online(
  _GoalClient client,
  SessionStorage storage, {
  bool secure = true,
}) async {
  final app = _GoalApp(client, storage, secure: secure);
  expect(await app.syncFromServer(), isTrue);
  return app;
}

class _FailJournal extends InMemorySessionStorage {
  @override
  Future<void> saveAction(String scope, String? json) async =>
      throw StateError('fixture storage failure');
}

class _CaptureAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final result = options.method == 'GET'
        ? _none(9)
        : {
            'request_id': (options.data as Map)['request_id'],
            'outcome': 'applied',
            'revision': 1,
          };
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  setUpAll(loadMeowFonts);

  test('models reject unsolicited progress, identities, fuzzy dates and malformed receipts', () {
    expect(SharedGoalView.fromJson(_active(9)).progress!.selfMinutes, 10);
    expect(
      () => SharedGoalView.fromJson({
        ..._proposed(9),
        'progress': _active(9)['progress'],
      }),
      throwsFormatException,
    );
    expect(
      () => SharedGoalView.fromJson({..._none(9), 'proposed_by_self': false}),
      throwsFormatException,
    );
    expect(
      () => SharedGoalView.fromJson({
        ..._active(9),
        'progress': {
          'date': '2026-02-31',
          'total_minutes': 25,
          'self_minutes': 26,
          'reached': false,
        },
      }),
      throwsFormatException,
    );
    final cmd = SharedGoalCommand.create(
      requestId: List.filled(32, 'a').join(),
      view: SharedGoalView.fromJson(_none(9)),
      action: SharedGoalAction.propose,
      targetMinutes: 30,
      timezone: 'UTC',
    );
    expect(SharedGoalCommand.decode(cmd.encode()).toJson(), cmd.toJson());
    expect(
      () => SharedGoalReceipt.fromJson({
        'request_id': cmd.requestId,
        'outcome': 'applied',
        'revision': 2,
      }, cmd),
      throwsFormatException,
    );
  });

  test(
    'actual HTTP client refuses legacy writes and pins secure goal requests',
    () async {
      final api = ApiClient();
      final adapter = _CaptureAdapter();
      api.dio.httpClientAdapter = adapter;
      api.authToken = 'legacy-token';
      final cmd = SharedGoalCommand.create(
        requestId: List.filled(32, 'a').join(),
        view: SharedGoalView.fromJson(_none(9)),
        action: SharedGoalAction.propose,
        targetMinutes: 30,
        timezone: 'Asia/Shanghai',
      );
      await expectLater(api.fetchSharedGoal(), throwsA(isA<AccountFailure>()));
      await expectLater(
        api.applySharedGoal(cmd),
        throwsA(isA<AccountFailure>()),
      );
      expect(adapter.requests, isEmpty);
      final s = _session(1, 'fixture-instance-one');
      api.bindAccount(s, refresh: (s) async => s, onInvalid: () {});
      await api.fetchSharedGoal();
      await api.applySharedGoal(cmd);
      await api.fetchSharedGoalReceipt(cmd);
      expect(adapter.requests.map((r) => r.uri.path), [
        '/api/v1/couples/shared-goal',
        '/api/v1/couples/shared-goal/command',
        '/api/v1/couples/shared-goal/receipts/9/${cmd.requestId}',
      ]);
      expect(
        adapter.requests.every(
          (r) =>
              r.uri.scheme == 'https' &&
              !r.followRedirects &&
              r.headers['Authorization'] == 'Bearer ${s.accessToken}',
        ),
        isTrue,
      );
      expect(adapter.requests[1].data, cmd.toJson());
    },
  );

  test(
    'only verified household matches: cat ID must not substitute for couple ID',
    () async {
      final client = _GoalClient()..dashboardCatCouple = 8;
      final app = await _online(client, InMemorySessionStorage());
      final goal = SharedGoalController(app);
      expect((await goal.fetch()).availability, SharedGoalAvailability.changed);
      expect(client.reads, 0);
      client.dashboardCatCouple = null;
      expect(await app.syncFromServer(), isTrue);
      expect(app.currentGoalScope!.coupleId, 9);
      expect(app.currentGoalScope!.catId, 11);
      expect((await goal.fetch()).availability, SharedGoalAvailability.ready);
      client.view = _none(11);
      expect((await goal.fetch()).availability, SharedGoalAvailability.changed);
      app.dispose();
    },
  );

  test('legacy and unsupported backend do not authorize any writes', () async {
    final legacy = _GoalClient();
    final oldApp = await _online(
      legacy,
      InMemorySessionStorage(),
      secure: false,
    );
    final old = SharedGoalController(oldApp);
    final blocked = await old.fetch();
    expect(blocked.availability, SharedGoalAvailability.secureRequired);
    await old.submit(
      blocked,
      SharedGoalAction.propose,
      targetMinutes: 30,
      timezone: 'UTC',
    );
    expect(legacy.reads, 0);
    expect(legacy.writes, isEmpty);
    oldApp.dispose();
    final client = _GoalClient()..oldBackend = true;
    final app = await _online(client, InMemorySessionStorage());
    final goal = SharedGoalController(app);
    final unavailable = await goal.fetch();
    expect(unavailable.availability, SharedGoalAvailability.unsupported);
    await goal.submit(
      unavailable,
      SharedGoalAction.propose,
      targetMinutes: 30,
      timezone: 'UTC',
    );
    expect(client.writes, isEmpty);
    app.dispose();
  });

  test('durably saved lost response reconciles via receipt without replay or automatic writes', () async {
    final storage = InMemorySessionStorage();
    final client = _GoalClient()..loseAfter = true;
    var app = await _online(client, storage);
    var goal = SharedGoalController(app);
    final initial = await goal.fetch();
    expect(
      await goal.submit(
        initial,
        SharedGoalAction.propose,
        targetMinutes: 30,
        timezone: 'Asia/Shanghai',
      ),
      contains('暂未确认'),
    );
    expect(goal.hasPending, isTrue);
    final id = client.writes.single.requestId;
    goal.dispose();
    app.dispose();
    client.loseAfter = false;
    app = await _online(client, storage);
    goal = SharedGoalController(app);
    final readCount = client.reads;
    expect((await goal.fetch()).availability, SharedGoalAvailability.pending);
    expect(client.reads, readCount);
    expect(goal.hasPending, isTrue);
    expect(client.writes, hasLength(1));
    expect(client.lookups, 0);
    expect(await goal.reconcile(), contains('上一笔已确认'));
    expect(client.lookups, 1);
    expect(client.writes, hasLength(1));
    expect(client.writes.single.requestId, id);
    expect(goal.hasPending, isFalse);
    final current = await goal.fetch();
    expect(current.view!.proposedBySelf, isTrue);
    expect(
      await goal.submit(current, SharedGoalAction.confirm),
      contains('只能同意搭档'),
    );
    expect(client.writes, hasLength(1));
    app.dispose();
  });

  test('only explicit receipt-not-found permits the same intent; plain 404 never replays', () async {
    final client = _GoalClient()..loseBefore = true;
    final app = await _online(client, InMemorySessionStorage());
    final goal = SharedGoalController(app);
    final initial = await goal.fetch();
    await goal.submit(
      initial,
      SharedGoalAction.propose,
      targetMinutes: 40,
      timezone: 'UTC',
    );
    expect(goal.hasPending, isTrue);
    final raw = client.writes.single.toJson();
    client.loseBefore = false;
    client.oldReceipt = true;
    expect(await goal.reconcile(), contains('未重新提交'));
    expect(client.writes, hasLength(1));
    client.oldReceipt = false;
    expect(await goal.reconcile(), contains('等待搭档同意'));
    expect(client.writes, hasLength(2));
    expect(client.writes.last.toJson(), raw);
    expect(goal.hasPending, isFalse);
    app.dispose();
  });

  test('old response after cooling and same-household restoration cannot become current', () async {
    final client = _GoalClient();
    final app = await _online(client, InMemorySessionStorage());
    final goal = SharedGoalController(app);
    final first = await goal.fetch();
    client.delayedRead = Completer();
    final pending = goal.fetch();
    app.cooling();
    expect(await app.syncFromServer(), true);
    client.delayedRead!.complete(_active(9));
    expect((await pending).availability, SharedGoalAvailability.changed);
    expect(goal.isCurrent(first), isFalse);
    expect(
      await goal.submit(
        first,
        SharedGoalAction.propose,
        targetMinutes: 30,
        timezone: 'UTC',
      ),
      contains('账号或小屋已变化'),
    );
    expect(client.writes, isEmpty);
    app.dispose();
  });

  test('new account, server identity or household cannot access or resend stored intent', () async {
    final storage = InMemorySessionStorage();
    final client = _GoalClient()..loseBefore = true;
    var app = await _online(client, storage);
    final old = SharedGoalController(app);
    await old.submit(
      await old.fetch(),
      SharedGoalAction.propose,
      targetMinutes: 30,
      timezone: 'UTC',
    );
    expect(old.hasPending, isTrue);
    old.dispose();
    app.dispose();
    for (final changed in [
      _GoalClient(uid: 3),
      _GoalClient(server: 'fixture-instance-two'),
      _GoalClient(cp: 10, cat: 12),
      _GoalClient(partner: 3),
    ]) {
      app = await _online(changed, storage);
      final c = SharedGoalController(app);
      expect(c.hasPending, isFalse);
      expect(await c.reconcile(), contains('没有待确认'));
      expect(changed.writes, isEmpty);
      expect(changed.lookups, 0);
      app.dispose();
    }
  });

  test('persistence failure cannot submit and rapid taps do not allocate duplicate intent', () async {
    final client = _GoalClient();
    final bad = await _online(client, _FailJournal());
    final broken = SharedGoalController(bad);
    expect(
      await broken.submit(
        await broken.fetch(),
        SharedGoalAction.propose,
        targetMinutes: 30,
        timezone: 'UTC',
      ),
      contains('未能安全保存'),
    );
    expect(client.writes, isEmpty);
    bad.dispose();
    final app = await _online(client, InMemorySessionStorage());
    final goal = SharedGoalController(app);
    final snapshot = await goal.fetch();
    final replies = await Future.wait([
      goal.submit(
        snapshot,
        SharedGoalAction.propose,
        targetMinutes: 30,
        timezone: 'UTC',
      ),
      goal.submit(
        snapshot,
        SharedGoalAction.propose,
        targetMinutes: 30,
        timezone: 'UTC',
      ),
    ]);
    expect(replies, contains('上一笔目标操作正在确认，请稍候。'));
    expect(client.writes, hasLength(1));
    app.dispose();
  });

  test(
    'invalid receipt preserves pending and UI does not claim completion',
    () async {
      final client = _GoalClient()..malformed = true;
      final app = await _online(client, InMemorySessionStorage());
      final goal = SharedGoalController(app);
      expect(
        await goal.submit(
          await goal.fetch(),
          SharedGoalAction.propose,
          targetMinutes: 30,
          timezone: 'UTC',
        ),
        contains('暂未确认'),
      );
      expect(goal.hasPending, isTrue);
      expect(await goal.reconcile(), contains('上一笔已确认'));
      expect(client.writes, hasLength(1));
      app.dispose();
    },
  );

  testWidgets(
    'demo entry opens, shows no fake progress, and Back returns to We',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpMeowRoute(
        tester,
        seeded: roomPairedDay(),
        path: '/couple',
        size: tinyPhone,
        textScale: 1.3,
      );
      final entry = find.text('一起的小目标');
      await tester.scrollUntilVisible(
        entry,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await _frame(tester);
      final sheet = find.byType(SharedGoalSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(
          of: sheet,
          matching: find.textContaining('本地演示没有真实共同目标'),
        ),
        findsOneWidget,
      );
      expect(find.text('同意共同目标'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(await tester.binding.handlePopRoute(), true);
      await _frame(tester);
      expect(sheet, findsNothing);
    },
  );

  testWidgets(
    'two-person consent and pause require explicit confirmation; small large-text view hides stale data',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = tinyPhone;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final client = _GoalClient()..view = _proposed(9);
      final app = await _online(client, InMemorySessionStorage());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith((ref) => app)],
          child: const MaterialApp(home: Scaffold(body: SharedGoalSheet())),
        ),
      );
      await _frame(tester);
      expect(find.text('搭档提出了小目标'), findsOneWidget);
      expect(find.textContaining('不展示任何共享贡献'), findsOneWidget);
      final consent = find.text('同意共同目标');
      await tester.scrollUntilVisible(
        consent,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(consent);
      await _frame(tester);
      expect(find.text('同意共同目标？'), findsOneWidget);
      expect(client.writes, isEmpty);
      await tester.tap(find.text('同意并开始'));
      await _frame(tester);
      expect(client.writes.single.action, SharedGoalAction.confirm);
      final own = find.text('我的贡献：10 分钟');
      await tester.scrollUntilVisible(
        own,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(own, findsOneWidget);
      client.failRead = true;
      await tester.tap(find.byTooltip('刷新共同目标'));
      await _frame(tester);
      expect(own, findsNothing);
      expect(find.textContaining('暂时无法确认目标'), findsOneWidget);
      client.failRead = false;
      await tester.tap(find.text('重新读取'));
      await _frame(tester);
      final pause = find.text('暂停目标');
      await tester.scrollUntilVisible(
        pause,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(pause);
      await _frame(tester);
      expect(find.text('暂停共同目标？'), findsOneWidget);
      expect(client.writes, hasLength(1));
      client.loseAfter = true;
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('暂停目标'),
        ),
      );
      await _frame(tester);
      expect(client.writes.last.action, SharedGoalAction.pause);
      expect(find.text('确认或重试上一笔'), findsOneWidget);
      expect(own, findsNothing);
      client.loseAfter = false;
      await tester.tap(find.text('确认或重试上一笔'));
      await _frame(tester);
      expect(client.writes, hasLength(2));
      expect(client.lookups, 1);
      expect(find.text('共同目标已暂停'), findsOneWidget);
      expect(own, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frame(tester);
    },
  );
  testWidgets(
    'proposal dialog displays shared timezone and waits for explicit submit',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = tinyPhone;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const channel = MethodChannel('meow_focus/device');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => 'Asia/Shanghai');
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final client = _GoalClient();
      final app = await _online(client, InMemorySessionStorage());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith((ref) => app)],
          child: const MaterialApp(home: Scaffold(body: SharedGoalSheet())),
        ),
      );
      await _frame(tester);
      final propose = find.text('提出共同目标');
      await tester.scrollUntilVisible(
        propose,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(propose);
      await _frame(tester);
      expect(find.text('提议一起专注'), findsOneWidget);
      expect(find.textContaining('双方将以 Asia/Shanghai'), findsOneWidget);
      expect(client.writes, isEmpty);
      await tester.tap(find.text('提出目标'));
      await _frame(tester);
      expect(client.writes.single.action, SharedGoalAction.propose);
      expect(client.writes.single.timezone, 'Asia/Shanghai');
      expect(client.writes.single.expectedRevision, 0);
      expect(find.text('等待搭档同意'), findsOneWidget);
      expect(find.textContaining('我的贡献'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frame(tester);
    },
  );
}
