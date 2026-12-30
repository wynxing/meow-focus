import 'dart:async';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/models/cat_surprise.dart';
import 'package:meow_focus/core/models/growth_memories.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/features/couple/presentation/growth_memories_sheet.dart';

import 'support/ui_test_harness.dart';

Map<String, dynamic> _feed(
  int id, {
  int couple = 9,
  int cat = 11,
  int actor = 1,
}) => {
  'id': id,
  'couple_id': couple,
  'cat_id': cat,
  'fed_by_user_id': actor,
  'fed_by_name': '小橘同学',
  'item_name': '营养猫粮',
  'note': '一起加油',
  'created_at': '2026-12-27T16:30:00Z',
};
Map<String, dynamic> _dashboard({
  String status = 'active',
  List<Map<String, dynamic>>? feeds,
  int level = 16,
}) => {
  'couple': {'id': 9, 'status': status, 'user_a_id': 1, 'user_b_id': 2},
  'cat': {
    'id': 11,
    'couple_id': 9,
    'name': '奶糖',
    'level': level,
    'stage': level >= 31
        ? 4
        : level >= 16
        ? 3
        : level >= 6
        ? 2
        : 1,
  },
  'self': {'user_id': 1, 'coins': 999, 'today_focus_minutes': 123},
  'partner': {'user_id': 2, 'coins': 777, 'today_focus_minutes': 456},
  'total_dual_syncs': 3,
  'recent_feeds': feeds ?? [_feed(3), _feed(2), _feed(3)],
};

GrowthMemories _parse(Map<String, dynamic> dash) =>
    GrowthMemories.fromDashboard(
      dash,
      userId: 1,
      expectedPartnerId: 2,
      expectedCatId: 11,
    );

class _DashboardClient extends ApiClient {
  Map<String, dynamic> dashboard = _dashboard();
  Completer<Map<String, dynamic>>? pending;
  bool fail = false;
  @override
  Future<Map<String, dynamic>> fetchShop() async => {
    'items': [],
    'inventory': [],
  };
  int reads = 0;
  @override
  Future<Map<String, dynamic>> fetchDashboard() async {
    reads++;
    if (fail) {
      throw DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.connectionError,
      );
    }
    return pending == null ? dashboard : await pending!.future;
  }
}

class _OnlineApp extends AppController {
  _OnlineApp(_DashboardClient client, {bool cooling = false})
    : super(apiClient: client, storage: InMemorySessionStorage()) {
    state = state.copyWith(
      isOnline: true,
      isPaired: true,
      unbindCooling: cooling,
      serverUrl: client.baseUrl,
      cat: const CatState(
        id: 11,
        name: '奶糖',
        breed: 'orange',
        stage: 1,
        level: 1,
        exp: 0,
        nextLevelExp: 30,
        satiety: 80,
        mood: 80,
        visualStatus: 'energetic',
      ),
      self: const PartnerSummary(
        userId: 1,
        nickname: '我',
        coins: 0,
        todayFocusMinutes: 0,
        todayFeedCount: 0,
        isFocusingNow: false,
      ),
      partner: const PartnerSummary(
        userId: 2,
        nickname: '搭档',
        coins: 0,
        todayFocusMinutes: 0,
        todayFeedCount: 0,
        isFocusingNow: false,
      ),
    );
    client.currentUserId = 1;
    client.authToken = 'test-token';
  }
  AppViewState get snapshot => state;

  void archive() {
    state = state.copyWith(isPaired: false, cat: AppController.emptyCat);
  }

  void cooling() {
    state = state.copyWith(unbindCooling: true);
  }

  void switchUser() {
    apiClient.currentUserId = 99;
    apiClient.authToken = 'other';
    state = state.copyWith(isOnline: false);
  }
}

Future<void> _frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  setUpAll(loadMeowFonts);

  test('growth is derived from real level and settled record count; feeds deduplicate', () {
    final report = _parse(_dashboard());
    expect(report.availability, GrowthAvailability.ready);
    expect(report.achieved.map((m) => m.level), [1, 6, 16]);
    expect(report.nextMilestone!.level, 31);
    expect(report.completedDualRecords, 3);
    expect(report.recentFeeds.map((e) => e.id), [3, 2]);
    expect(
      report.recentFeeds.first.createdAt,
      DateTime.utc(2026, 12, 27, 16, 30),
    );
    expect(_parse(_dashboard(level: 1)).achieved.map((m) => m.level), [1]);
  });

  test('cat surprises preserve newest order, deduplicate, and handle older servers', () {
    expect(_parse(_dashboard()).catSurprises, isNull);
    final ready = _dashboard()
      ..['cat_surprises'] = ['together', 'leaf', 'future', 'leaf'];
    expect(_parse(ready).catSurprises, [
      CatSurprise.together,
      CatSurprise.leaf,
    ]);
    final empty = _dashboard()..['cat_surprises'] = [];
    expect(_parse(empty).catSurprises, isEmpty);
    final invalid = _dashboard()
      ..['cat_surprises'] = [
        {'kind': 'leaf'},
      ];
    expect(() => _parse(invalid), throwsFormatException);
    final cooling = _dashboard(status: 'cooling')..['cat_surprises'] = ['leaf'];
    expect(_parse(cooling).catSurprises, isNull);
  });

  test(
    'latest collectible appears only from verified active household sync',
    () async {
      final client = _DashboardClient();
      client.dashboard['cat_surprises'] = ['pebble'];
      final app = _OnlineApp(client);
      expect(await app.syncFromServer(), isTrue);
      expect(app.snapshot.latestCatSurprise, CatSurprise.pebble);
      client.fail = true;
      expect(await app.syncFromServer(), isFalse);
      expect(app.snapshot.catSurprises, isNull);
      client.fail = false;
      expect(await app.syncFromServer(), isTrue);
      app.cooling();
      expect(app.snapshot.catSurprises, isNull);
      app.dispose();
    },
  );

  test('wrong household, actor, cat, cooling or archived data never render shared records', () {
    expect(
      _parse(_dashboard(feeds: [_feed(1, couple: 8)])).availability,
      GrowthAvailability.changed,
    );
    expect(
      _parse(_dashboard(feeds: [_feed(1, cat: 44)])).availability,
      GrowthAvailability.changed,
    );
    expect(
      _parse(_dashboard(feeds: [_feed(1, actor: 99)])).availability,
      GrowthAvailability.changed,
    );
    expect(
      _parse(_dashboard(status: 'cooling')).availability,
      GrowthAvailability.cooling,
    );
    final archived = _parse(_dashboard(status: 'archived'));
    expect(archived.availability, GrowthAvailability.unpaired);
    expect(archived.recentFeeds, isEmpty);
    final changed = _dashboard()..['partner'] = {'user_id': 99};
    expect(_parse(changed).availability, GrowthAvailability.changed);
  });

  test(
    'missing level or impossible timestamp is never replaced with a fake value',
    () {
      final bad = _dashboard();
      (bad['cat'] as Map).remove('level');
      expect(() => _parse(bad), throwsFormatException);
      final badFeed = _feed(1)..['created_at'] = 'not-a-time';
      expect(() => _parse(_dashboard(feeds: [badFeed])), throwsFormatException);
    },
  );

  test('late shared response discarded on account switch or archive', () async {
    final client = _DashboardClient()..pending = Completer();
    final app = _OnlineApp(client);
    final old = app.fetchGrowthMemories();
    app.switchUser();
    client.pending!.complete(_dashboard());
    expect((await old).availability, GrowthAvailability.changed);
    app.dispose();

    final another = _DashboardClient()..pending = Completer();
    final otherApp = _OnlineApp(another);
    final previous = otherApp.fetchGrowthMemories();
    otherApp.archive();
    another.pending!.complete(_dashboard());
    final result = await previous;
    expect(result.availability, GrowthAvailability.changed);
    expect(result.recentFeeds, isEmpty);
    otherApp.dispose();
  });

  test('demo and cooling do not read server', () async {
    final client = _DashboardClient();
    final demo = AppController(
      apiClient: client,
      storage: InMemorySessionStorage(),
    );
    final result = await demo.fetchGrowthMemories();
    expect(result.availability, GrowthAvailability.demo);
    expect(result.achieved, isEmpty);
    expect(client.reads, 0);
    demo.dispose();
    final app = _OnlineApp(client, cooling: true);
    expect(
      (await app.fetchGrowthMemories()).availability,
      GrowthAvailability.cooling,
    );
    expect(client.reads, 0);
    app.dispose();
  });

  testWidgets(
    'entry opens on small large-text phone and does not use seeded demo history',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpMeowRoute(
        tester,
        seeded: roomPairedDay(),
        path: '/couple',
        size: tinyPhone,
        textScale: 1.3,
      );
      final entry = find.text('小屋成长回忆');
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await _frame(tester);
      final sheet = find.byType(GrowthMemoriesSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.textContaining('当前为本地演示')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('同频专注记录')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _frame(tester);
      expect(sheet, findsNothing);
    },
  );

  testWidgets(
    'shared keepsake album appears on the growth sheet and clears on archive',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = tinyPhone;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final client = _DashboardClient();
      client.dashboard['cat_surprises'] = ['leaf', 'together'];
      final app = _OnlineApp(client);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith((ref) => app)],
          child: const MaterialApp(home: Scaffold(body: GrowthMemoriesSheet())),
        ),
      );
      await _frame(tester);
      expect(find.text('猫咪的小礼物'), findsOneWidget);
      expect(find.text('窗边的小叶子'), findsOneWidget);
      expect(find.text('双人同频纪念'), findsOneWidget);
      app.archive();
      await _frame(tester);
      expect(find.text('窗边的小叶子'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frame(tester);
    },
  );

  testWidgets(
    'visible online memories are cleared on unbind or failed refresh',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = tinyPhone;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final client = _DashboardClient();
      final app = _OnlineApp(client);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith((ref) => app)],
          child: const MaterialApp(home: Scaffold(body: GrowthMemoriesSheet())),
        ),
      );
      await _frame(tester);
      expect(find.text('奶糖'), findsOneWidget);
      expect(find.text('当前共养 · 真实记录'), findsOneWidget);
      client.fail = true;
      await tester.tap(find.byTooltip('刷新成长回忆'));
      await _frame(tester);
      expect(find.text('奶糖'), findsNothing);
      expect(find.textContaining('暂时无法确认'), findsOneWidget);
      client.fail = false;
      await tester.tap(find.text('重新读取'));
      await _frame(tester);
      expect(find.text('奶糖'), findsOneWidget);
      app.cooling();
      await _frame(tester);
      expect(find.text('奶糖'), findsNothing);
      expect(find.textContaining('解绑冷静期'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frame(tester);
    },
  );
}
