import 'package:dio/dio.dart';
// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/core/audio/sound_service.dart';
import 'package:meow_focus/core/config/android_manifest_patcher.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/features/room/presentation/room_screen.dart';
import 'package:meow_focus/features/room/presentation/widgets/cat_room_stage.dart';
import 'package:meow_focus/main.dart';

import 'support/ui_test_harness.dart';

class _FakeSoundService implements SoundService {
  String? activeNoise;
  int stopCount = 0;
  int chimeCount = 0;

  @override
  Future<void> playWhiteNoise(String label) async {
    if (label == '关闭') {
      activeNoise = null;
      stopCount++;
    } else {
      activeNoise = label;
    }
  }

  @override
  Future<void> stopWhiteNoise() async {
    activeNoise = null;
    stopCount++;
  }

  @override
  Future<void> playCompletionChime() async {
    chimeCount++;
  }

  @override
  void dispose() {}
}

// Session restoration tests exercise HTTP interceptors, not an outstanding
// network stream. Keep realtime deterministic so teardown cannot receive a
// delayed Dio error after the test has completed.
class _QuietRealtimeApiClient extends ApiClient {
  @override
  Stream<SseEvent> connectRealtimeStream() => const Stream<SseEvent>.empty();
}

class _UnpairedFakeApiClient extends _QuietRealtimeApiClient {
  @override
  Future<Map<String, dynamic>> fetchMe() async => {
        'user': {'id': 1, 'nickname': '小橘', 'coins': 50},
      };

  @override
  Future<Map<String, dynamic>> fetchDashboard() async {
    throw DioException(
      requestOptions: RequestOptions(path: '/couples/dashboard'),
      response: Response(
        requestOptions: RequestOptions(path: '/couples/dashboard'),
        statusCode: 422,
        data: {'error': 'user has no active couple or cat'},
      ),
      type: DioExceptionType.badResponse,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchShop() async => {'items': [], 'inventory': []};
}

void main() {
  testWidgets('MeowFocus boots to 2.5D room home shell', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(_FakeSoundService()),
        ],
        child: const MeowFocusApp(),
      ),
    );
    await tester.pump();

    expect(find.text('开始专注'), findsOneWidget);
    expect(find.text('喂食'), findsOneWidget);
    expect(find.text('小屋'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
  });

  test('AssetManifest resolves v2 sprites and shop icons', () {
    expect(
      AssetManifest.catSpriteAsset('orange', CatActionState.idleNap),
      'assets/images/room/cat_orange_idle_nap.png',
    );
    expect(
      AssetManifest.catSpriteAsset('ragdoll', CatActionState.hungryBox),
      'assets/images/room/cat_ragdoll_hungry_box.png',
    );
    expect(
      AssetManifest.itemIconAsset('staple_basic'),
      'assets/images/room/food_kibble.png',
    );
  });

  test('ApiClient normalizes base URL and parses backend models', () {
    final client = ApiClient(baseUrl: 'http://10.0.2.2:8080/');
    expect(client.baseUrl, 'http://10.0.2.2:8080/api/v1');

    final inv = InventoryItem.fromJson({
      'item_id': 'staple_basic',
      'item_name': '营养猫粮',
      'category': 'staple',
      'quantity': 4,
      'is_equipped': false,
    });
    expect(inv.quantity, 4);

    final log = FeedingLogEntry.fromJson({
      'fed_by_name': '阿丸',
      'item_name': '营养猫粮',
      'note': '加油',
      'created_at': '2026-12-14T10:30:00Z',
    });
    expect(log.fedByName, '阿丸');
    expect(log.note, '加油');
  });

  test('FocusTimerNotifier controls white noise lifecycle', () {
    final sound = _FakeSoundService();
    final timer = FocusTimerNotifier(soundService: sound);
    addTearDown(timer.dispose);

    timer.selectNoise('雨声');
    expect(sound.activeNoise, isNull);

    timer.start(() {});
    expect(sound.activeNoise, '雨声');

    timer.selectNoise('猫呼噜');
    expect(sound.activeNoise, '猫呼噜');

    timer.abort();
    expect(sound.activeNoise, isNull);
    expect(sound.stopCount, greaterThan(0));
  });

  test('patchAndroidManifestXml injects INTERNET, cleartext, and label idempotently', () {
    const raw = '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="meow_focus"
        android:name="\${applicationName}">
    </application>
</manifest>
''';
    final once = patchAndroidManifestXml(raw);
    expect(once, contains('android.permission.INTERNET'));
    expect(once, contains('android:usesCleartextTraffic="true"'));
    expect(once, contains('android.permission.REQUEST_INSTALL_PACKAGES'));
    expect(once, contains('androidx.core.content.FileProvider'));
    expect(once, contains(r'${applicationId}.updatefiles'));
    expect(once, contains('android:exported="false"'));

    expect(once, contains('android:label="喵时 MeowFocus"'));
    expect(patchAndroidManifestXml(once), equals(once));
  });

  test('SharedPreferencesSessionStorage persists connection and preserves URL in demo', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = SharedPreferencesSessionStorage(prefs);

    expect(storage.load().isOnline, isFalse);
    expect(storage.load().serverUrl, isNull);
    expect(storage.load().showWelcomeGuide, isTrue);

    await storage.saveConnection(
      serverUrl: 'http://example.com:8080/api/v1',
      nickname: '小橘',
      authToken: 'tok_abc',
      userId: 7,
      isOnline: true,
    );
    await storage.setShowWelcomeGuide(false);

    final reloaded = SharedPreferencesSessionStorage(prefs).load();
    expect(reloaded.isOnline, isTrue);
    expect(reloaded.serverUrl, 'http://example.com:8080/api/v1');
    expect(reloaded.nickname, '小橘');
    expect(reloaded.authToken, 'tok_abc');
    expect(reloaded.userId, 7);
    expect(reloaded.showWelcomeGuide, isFalse);

    await storage.setOfflineDemo();
    final afterDemo = SharedPreferencesSessionStorage(prefs).load();
    expect(afterDemo.isOnline, isFalse);
    expect(afterDemo.authToken, isNull);
    expect(afterDemo.userId, isNull);
    expect(afterDemo.serverUrl, 'http://example.com:8080/api/v1');
    expect(afterDemo.nickname, '小橘');
  });

  test('AppController restores persisted online session and refreshes expired token', () async {
    final storage = InMemorySessionStorage(
      const PersistedSession(
        serverUrl: 'http://example.com:8080',
        nickname: '小橘',
        authToken: 'expired_tok',
        userId: 3,
        isOnline: true,
        showWelcomeGuide: false,
      ),
    );
    final client = _QuietRealtimeApiClient();
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/auth/me') {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 401),
                type: DioExceptionType.badResponse,
              ),
            );
            return;
          }
          if (options.path == '/auth/login') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'token': 'fresh_tok',
                  'user': {
                    'id': 3,
                    'nickname': '小橘',
                    'coins': 88,
                    'daily_focus_minutes': 25,
                    'daily_feed_count': 1,
                  },
                },
              ),
            );
            return;
          }
          if (options.path == '/couples/dashboard') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'couple': {'status': 'active', 'invite_code': 'MEOW99'},
                  'cat': {
                    'id': 9,
                    'name': '云朵',
                    'breed': 'ragdoll',
                    'stage': 2,
                    'level': 6,
                    'exp': 10,
                    'next_level_exp': 180,
                    'satiety': 85,
                    'mood': 92,
                    'visual_status': 'energetic',
                  },
                  'self': {
                    'user_id': 3,
                    'nickname': '小橘',
                    'coins': 88,
                    'today_focus_minutes': 25,
                    'today_feed_count': 1,
                    'is_focusing_now': false,
                  },
                  'partner': {
                    'user_id': 4,
                    'nickname': '小花',
                    'coins': 40,
                    'today_focus_minutes': 50,
                    'today_feed_count': 2,
                    'is_focusing_now': false,
                  },
                  'recent_feeds': [],
                  'days_together': 3,
                  'total_dual_syncs': 2,
                },
              ),
            );
            return;
          }
          if (options.path == '/shop/items') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'items': [], 'inventory': []},
              ),
            );
            return;
          }
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
            ),
          );
        },
      ),
    );

    final controller = AppController(apiClient: client, storage: storage);
    addTearDown(controller.dispose);
    expect(controller.state.serverUrl, 'http://example.com:8080/api/v1');
    expect(controller.state.showWelcomeGuide, isFalse);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(controller.state.isOnline, isTrue);
    expect(controller.state.cat.name, '云朵');
    expect(controller.state.self.coins, 88);
    expect(storage.load().authToken, 'fresh_tok');

    controller.disconnectToDemo();
    expect(controller.state.isOnline, isFalse);
    expect(controller.state.serverUrl, 'http://example.com:8080/api/v1');
    expect(controller.state.self.nickname, '小橘');
  });

  test('AppController requestUnbind, cancelUnbind, and 422 reset clear ghost cat', () async {
    var coupleStatus = 'active';
    final storage = InMemorySessionStorage(
      const PersistedSession(
        serverUrl: 'http://example.com:8080/api/v1',
        nickname: '小橘',
        authToken: 'tok_1',
        userId: 1,
        isOnline: true,
        showWelcomeGuide: false,
      ),
    );
    final client = _QuietRealtimeApiClient();
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/auth/me') {
            handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: {'user': {'id': 1, 'nickname': '小橘', 'coins': 50}},
            ));
            return;
          }
          if (options.path == '/couples/unbind') {
            coupleStatus = 'cooling';
            handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: {'couple': {'id': 1, 'status': coupleStatus}},
            ));
            return;
          }
          if (options.path == '/couples/unbind/cancel') {
            coupleStatus = 'active';
            handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: {'couple': {'id': 1, 'status': coupleStatus}},
            ));
            return;
          }
          if (options.path == '/couples/dashboard') {
            if (coupleStatus == 'archived') {
              handler.reject(
                DioException(
                  requestOptions: options,
                  response: Response(
                    requestOptions: options,
                    statusCode: 422,
                    data: {'error': 'user has no active couple or cat'},
                  ),
                  type: DioExceptionType.badResponse,
                ),
              );
              return;
            }
            handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'couple': {'status': coupleStatus, 'invite_code': 'MEOW01'},
                'cat': {
                  'id': 1, 'name': '团子', 'breed': 'orange', 'stage': 1,
                  'level': 1, 'exp': 0, 'next_level_exp': 30,
                  'satiety': 80, 'mood': 80, 'visual_status': 'energetic',
                },
                'self': {
                  'user_id': 1, 'nickname': '小橘', 'coins': 50,
                  'today_focus_minutes': 0, 'today_feed_count': 0, 'is_focusing_now': false,
                },
                'recent_feeds': [],
                'days_together': 1,
                'total_dual_syncs': 0,
              },
            ));
            return;
          }
          if (options.path == '/shop/items') {
            handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: {'items': [], 'inventory': []},
            ));
            return;
          }
          handler.reject(DioException(requestOptions: options, type: DioExceptionType.connectionError));
        },
      ),
    );

    final controller = AppController(apiClient: client, storage: storage);
    addTearDown(controller.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(controller.state.isOnline, isTrue);
    expect(controller.state.unbindCooling, isFalse);
    expect(controller.state.hasAdoptedCat, isTrue);

    final unbindMsg = await controller.requestUnbind();
    expect(unbindMsg, contains('冷静期'));
    expect(controller.state.unbindCooling, isTrue);

    final cancelMsg = await controller.cancelUnbind();
    expect(cancelMsg, contains('撤销解绑'));
    expect(controller.state.unbindCooling, isFalse);

    // After archival, 422 resets ghost cat and disables room cat interaction
    coupleStatus = 'archived';
    final synced = await controller.syncFromServer();
    expect(synced, isFalse);
    expect(controller.state.isPaired, isFalse);
    expect(controller.state.hasAdoptedCat, isFalse);
    expect(controller.state.cat.id, 0);
    expect(controller.state.inventory, isEmpty);
  });

  testWidgets('RoomScreen hides cat stage and feed button when online user has no cat', (tester) async {
    final storage = InMemorySessionStorage(
      const PersistedSession(
        serverUrl: 'http://example.com:8080/api/v1',
        nickname: '小橘',
        authToken: 'tok_1',
        userId: 1,
        isOnline: false,
        showWelcomeGuide: false,
      ),
    );
    final controller = AppController(
      apiClient: _UnpairedFakeApiClient(),
      storage: storage,
    );
    await storage.saveConnection(
      serverUrl: 'http://example.com:8080/api/v1',
      nickname: '小橘',
      authToken: 'tok_1',
      userId: 1,
      isOnline: true,
    );
    await controller.restoreSession();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(_FakeSoundService()),
          appControllerProvider.overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: RoomScreen()),
      ),
    );
    await tester.pump();

    expect(controller.state.isOnline, isTrue);
    expect(controller.state.hasAdoptedCat, isFalse);
    expect(find.byType(CatRoomStage), findsNothing);
    expect(find.text('喂食'), findsNothing);
    expect(find.text('去领养或配对'), findsOneWidget);
    expect(find.text('开始专注'), findsNothing, reason: 'empty room keeps a single CTA instead of duplicate bottom actions');
  });

  testWidgets('Focus study cat accepts body rubs without disrupting the timer', (tester) async {
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/focus');
    final zone = find.byKey(const ValueKey('study-cat-pet-zone'));
    expect(zone, findsOneWidget);

    final center = tester.getCenter(zone);
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(36, -6));
    await tester.pump(const Duration(milliseconds: 120));
    await gesture.moveBy(const Offset(-64, 4));
    await tester.pump(const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 600));

    expect(tester.takeException(), isNull);
    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('陪学中'), findsNothing);
    expect(find.text('开始番茄钟'), findsOneWidget);
  });

  test('ApiClient maps backend errors to friendly Chinese messages', () {
    final err = DioException(
      requestOptions: RequestOptions(path: '/shop/buy'),
      response: Response(
        requestOptions: RequestOptions(path: '/shop/buy'),
        statusCode: 422,
        data: {'error': 'insufficient coins'},
      ),
      type: DioExceptionType.badResponse,
    );
    expect(ApiClient.describeError(err), contains('金币不够'));

    final notPaired = DioException(
      requestOptions: RequestOptions(path: '/couples/dashboard'),
      response: Response(
        requestOptions: RequestOptions(path: '/couples/dashboard'),
        statusCode: 422,
        data: {'error': 'user has no active couple or cat'},
      ),
      type: DioExceptionType.badResponse,
    );
    expect(ApiClient.isNotPairedError(notPaired), isTrue);
    expect(ApiClient.describeError(notPaired), contains('配对'));
  });
}
