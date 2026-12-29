import 'dart:async';

import 'package:dio/dio.dart';
// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:meow_focus/core/models/focus_week.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/features/focus/presentation/focus_week_sheet.dart';

import 'support/ui_test_harness.dart';

class _PendingWeekClient extends ApiClient {
  final response = Completer<Map<String, dynamic>>();
  @override
  Future<Map<String, dynamic>> fetchFocusWeek({String timezone = "UTC"}) =>
      response.future;
}

class _StartOnlyClient extends ApiClient {
  int startCalls = 0;
  int? lastTarget;
  bool returnsSession = true;

  @override
  Future<Map<String, dynamic>> startFocus({
    required String tag,
    required String mode,
    required int targetMinutes,
  }) async {
    startCalls++;
    lastTarget = targetMinutes;
    return returnsSession
        ? {
            'session': {'id': 7},
          }
        : {};
  }
}

class _AccountController extends AppController {
  _AccountController(
    ApiClient client, {
    bool online = true,
    super.reportTimezone,
  }) : super(apiClient: client, storage: InMemorySessionStorage()) {
    state = state.copyWith(isOnline: online);
    client.currentUserId = state.self.userId;
    client.authToken = 'test-account-token';
  }

  void switchToLocal() {
    apiClient.currentUserId = null;
    apiClient.authToken = null;
    state = state.copyWith(isOnline: false);
  }
}

class _PendingTimer extends FocusTimerNotifier {
  _PendingTimer() : super(soundService: NoopSoundService()) {
    state = const FocusTimerState(
      remainingSeconds: 15 * 60 + 7,
      isPending: true,
      notice: '专注结果未确认，请重试或取消',
    );
  }
  int cancels = 0;
  @override
  Future<void> cancelPending() async {
    cancels++;
    state = const FocusTimerState();
  }
}

Future<void> _frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  setUpAll(loadMeowFonts);

  test(
    'arbitrary durations are allowed within 10-120 and locked while active',
    () {
      final timer = FocusTimerNotifier(soundService: NoopSoundService());
      addTearDown(timer.dispose);
      timer.selectPreset(9);
      expect(timer.state.targetMinutes, 25);
      timer.selectPreset(10);
      expect(timer.state.remainingSeconds, 600);
      timer.selectPreset(37);
      expect(timer.state.remainingSeconds, 2220);
      timer.selectPreset(120);
      expect(timer.state.remainingSeconds, 7200);
      timer.selectPreset(121);
      expect(timer.state.targetMinutes, 120);
      timer.setStarting(true);
      timer.selectPreset(25);
      expect(timer.state.targetMinutes, 120);
      timer.setStarting(false);
      timer.start(() {});
      timer.selectPreset(15);
      expect(timer.state.targetMinutes, 120);
      timer.abort();
      timer.selectPreset(25);
      expect(timer.state.targetMinutes, 25);
    },
  );

  test(
    'local report persists actual completions, not seeded or quick demo data',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesSessionStorage(prefs);
      final controller = AppController(storage: storage);
      expect((await controller.fetchPersonalFocusWeek()).totalMinutes, 0);
      await controller.completeFocusSession(
        minutes: 25,
        dualSync: true,
        recordLocalHistory: false,
      );
      expect((await controller.fetchPersonalFocusWeek()).totalSessions, 0);
      await controller.completeFocusSession(minutes: 37, dualSync: true);
      final local = await controller.fetchPersonalFocusWeek();
      expect(local.totalMinutes, 37);
      expect(local.totalSessions, 1);
      expect(local.totalCoins, 55);
      expect(local.totalDualSyncs, 0);
      controller.dispose();

      final restored = AppController(
        storage: SharedPreferencesSessionStorage(prefs),
      );
      addTearDown(restored.dispose);
      expect((await restored.fetchPersonalFocusWeek()).totalMinutes, 37);
    },
  );

  test(
    'online report uses only authenticated endpoint and server buckets',
    () async {
      final client = ApiClient()..authToken = 'test-token';
      var count = 0;
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            count++;
            expect(request.path, '/focus/weekly');
            expect(request.headers['Authorization'], 'Bearer test-token');
            expect(request.queryParameters, isEmpty);
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: FocusWeek.empty(DateTime.utc(2026, 12, 27)).toJson(),
              ),
            );
          },
        ),
      );
      final response = await client.fetchFocusWeek();
      expect(FocusWeek.fromJson(response).days, hasLength(7));
      expect(count, 1);
    },
  );

  test('online device timezone is requested; old backend UTC buckets remain honest', () async {
    final client = ApiClient();
    final controller = _AccountController(
      client,
      reportTimezone: () async => 'Asia/Shanghai',
    );
    addTearDown(controller.dispose);
    var oldBackend = false;
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          expect(request.queryParameters['timezone'], 'Asia/Shanghai');
          final body = FocusWeek.empty(DateTime.utc(2026, 12, 26)).toJson();
          if (!oldBackend) body['timezone'] = 'Asia/Shanghai';
          handler.resolve(
            Response(requestOptions: request, statusCode: 200, data: body),
          );
        },
      ),
    );
    final local = await controller.fetchPersonalFocusWeek();
    expect(local.timezone, 'Asia/Shanghai');
    expect(local.usedUtcFallback, isFalse);
    oldBackend = true;
    final utc = await controller.fetchPersonalFocusWeek();
    expect(utc.timezone, 'UTC');
    expect(utc.usedUtcFallback, isTrue);
    expect(utc.days.last.date, '2026-12-26');
  });

  test('late report response from prior account is rejected', () async {
    final api = _PendingWeekClient();
    final controller = _AccountController(api);
    addTearDown(controller.dispose);
    final request = controller.fetchPersonalFocusWeek();
    final expectation = expectLater(request, throwsStateError);
    controller.switchToLocal();
    api.response.complete(FocusWeek.empty(DateTime.now()).toJson());
    await expectation;
    expect((await controller.fetchPersonalFocusWeek()).totalMinutes, 0);
  });

  test(
    'a timer from a previous connection cannot create local history',
    () async {
      final controller = _AccountController(ApiClient());
      addTearDown(controller.dispose);
      final original = controller.focusRunScope;
      controller.switchToLocal();
      final result = await controller.completeFocusSession(
        minutes: 25,
        dualSync: false,
        runScope: original,
      );
      expect(result, contains('未结算'));
      expect((await controller.fetchPersonalFocusWeek()).totalSessions, 0);
    },
  );

  test(
    'server focus rejects invalid duration and missing original session',
    () async {
      final api = _StartOnlyClient();
      final controller = _AccountController(api);
      addTearDown(controller.dispose);
      expect(
        await controller.startFocusOnServer(tag: '学习', targetMinutes: 9),
        isNotNull,
      );
      expect(
        await controller.startFocusOnServer(tag: '学习', targetMinutes: 121),
        isNotNull,
      );
      expect(api.startCalls, 0);
      final missing = await controller.completeFocusSession(
        minutes: 25,
        dualSync: false,
      );
      expect(missing, contains('未找到原专注记录'));
      expect(
        api.startCalls,
        0,
        reason: 'completion must not invent a fresh session',
      );
      api.returnsSession = false;
      expect(
        await controller.startFocusOnServer(tag: '学习', targetMinutes: 37),
        isNotNull,
      );
      expect(api.lastTarget, 37);
      api.returnsSession = true;
      expect(
        await controller.startFocusOnServer(tag: '学习', targetMinutes: 120),
        isNull,
      );
      expect(api.lastTarget, 120);
      expect(controller.state.activeFocusSessionId, 7);
    },
  );

  testWidgets(
    'custom slider works on small screen and locks during countdown',
    (tester) async {
      await pumpMeowRoute(
        tester,
        seeded: roomPairedDay(),
        path: '/focus',
        size: tinyPhone,
        textScale: 1.3,
      );
      await tester.tap(find.byTooltip('专注设置'));
      await _frame(tester);
      final slider = find.byKey(const ValueKey('focus-duration-slider'));
      expect(tester.widget<Slider>(slider).min, 10);
      expect(tester.widget<Slider>(slider).max, 120);

      await tester.tapAt(tester.getCenter(slider));
      await _frame(tester);
      final center = tester.widget<Slider>(slider).value.round();
      expect(center, inInclusiveRange(40, 90));
      await tester.tap(find.byTooltip('增加一分钟'));
      await _frame(tester);
      final selected = tester.widget<Slider>(slider).value.round();
      expect(selected, center + 1);
      await tester.tap(find.text('完成'));
      await _frame(tester);
      expect(
        find.text('${selected.toString().padLeft(2, '0')}:00'),
        findsOneWidget,
      );

      await tester.tap(find.text('开始番茄钟'));
      await _frame(tester);
      await tester.tap(find.byTooltip('专注设置'));
      await _frame(tester);
      expect(tester.widget<Slider>(slider).onChanged, isNull);
      await tester.tap(find.text('完成'));
      await _frame(tester);
      await tester.tap(find.text('放弃本次专注'));
      await _frame(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'weekly report is reachable from We and closes back to same page',
    (tester) async {
      await pumpMeowRoute(
        tester,
        seeded: roomPairedDay(),
        path: '/couple',
        size: tinyPhone,
        textScale: 1.3,
      );
      final entry = find.text('我的七日专注');
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await _frame(tester);
      final sheet = find.byType(FocusWeekSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('本机 · 演示模式')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('专注分钟')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('完成次数')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _frame(tester);
      expect(sheet, findsNothing);
      expect(entry, findsOneWidget);
    },
  );
  testWidgets(
    'pending focus shows a persistent reason and cancel escape on a small phone',
    (tester) async {
      final timer = _PendingTimer();
      await pumpMeowRoute(
        tester,
        seeded: roomPairedDay(),
        path: '/focus',
        size: tinyPhone,
        textScale: 1.3,
        focusTimer: timer,
      );
      expect(find.text('15:07'), findsOneWidget);
      expect(find.text('待同步'), findsOneWidget);
      expect(find.text('专注结果未确认，请重试或取消'), findsOneWidget);
      expect(find.text('重试同步'), findsOneWidget);
      await tester.tap(find.text('取消待同步'));
      await _frame(tester);
      expect(find.text('取消待同步专注？'), findsOneWidget);
      await tester.tap(find.text('确认取消'));
      await _frame(tester);
      expect(timer.cancels, 1);
      expect(find.text('开始番茄钟'), findsOneWidget);
      await tester.tap(find.byTooltip('专注设置'));
      await _frame(tester);
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('focus-duration-slider')))
            .onChanged,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
