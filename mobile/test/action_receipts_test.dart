import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';

class _Client extends ApiClient {
  final receipts = <String, Map<String, dynamic>>{};
  final calls = <String>[];
  bool loseResponse = false;
  bool loseBeforeApply = false;
  bool oldBackend = false;
  bool legacyFails = false;
  int legacyWrites = 0;

  DioException _err([int? status, Object? body]) {
    final opts = RequestOptions();
    return DioException(
      requestOptions: opts,
      response: status == null
          ? null
          : Response(requestOptions: opts, statusCode: status, data: body),
      type: status == null
          ? DioExceptionType.connectionError
          : DioExceptionType.badResponse,
    );
  }

  @override
  Future<Map<String, dynamic>> applyRecoverableAction(
    Map<String, dynamic> body,
  ) async {
    final id = body['request_id'] as String;
    calls.add(id);
    if (oldBackend) throw _err(404, '404 page not found');
    if (loseBeforeApply) throw _err();
    final receipt = receipts.putIfAbsent(
      id,
      () => {
        'request_id': id,
        'outcome': 'applied',
        'actual_exp': body['action'] == 'feed' ? 10 : 0,
      },
    );
    if (loseResponse) throw _err();
    return receipt;
  }

  @override
  Future<Map<String, dynamic>> fetchActionReceipt(String requestId) async {
    return receipts[requestId] ?? (throw _err(404, {'error': 'not found'}));
  }

  @override
  Future<Map<String, dynamic>> buyShopItem(
    String itemId, {
    int quantity = 1,
  }) async {
    legacyWrites++;
    if (legacyFails) throw _err();
    return {};
  }
}

class _App extends AppController {
  _App(_Client client, SessionStorage storage, {int? userId})
    : super(apiClient: client, storage: storage) {
    state = state.copyWith(
      isOnline: true,
      serverUrl: client.baseUrl,
      self: userId == null
          ? state.self
          : PartnerSummary(
              userId: userId,
              nickname: "other",
              coins: 0,
              todayFocusMinutes: 0,
              todayFeedCount: 0,
              isFocusingNow: false,
            ),
    );
    client.currentUserId = state.self.userId;
    client.authToken = 'legacy-test-token';
  }
  @override
  Future<bool> syncFromServer() async => true;
}

void main() {
  test('rapid double tap does not send two writes', () async {
    final client = _Client();
    final app = _App(client, InMemorySessionStorage());
    final results = await Future.wait([
      app.buyItem('staple_basic'),
      app.buyItem('staple_basic'),
    ]);
    expect(results, contains('购买成功'));
    expect(results, contains('上一笔操作正在确认，请稍候。'));
    expect(client.calls, hasLength(1));
    expect(app.hasPendingSharedAction, isFalse);
    app.dispose();
  });

  test('lost response survives controller restart and never submits an extra action', () async {
    final client = _Client()..loseResponse = true;
    final storage = InMemorySessionStorage();
    var app = _App(client, storage);
    expect(await app.buyItem('staple_basic'), contains('暂未确认'));
    expect(client.calls, hasLength(1));
    app.dispose();
    client.loseResponse = false;
    app = _App(client, storage);
    expect(await app.confirmPendingSharedAction(), contains('上一笔已确认'));
    expect(client.calls, hasLength(1));
    expect(await app.buyItem('staple_basic'), '购买成功');
    expect(client.calls, hasLength(2));
    expect(client.calls.toSet(), hasLength(2));
    app.dispose();
  });

  test(
    'lost before apply can explicitly retry the exact original request',
    () async {
      final client = _Client()..loseBeforeApply = true;
      final app = _App(client, InMemorySessionStorage());
      expect(await app.feedCat('staple_basic', '加油'), contains('暂未确认'));
      client.loseBeforeApply = false;
      expect(await app.buyItem('staple_basic'), contains('上一笔尚未确认'));
      expect(client.calls, hasLength(1));
      expect(await app.confirmPendingSharedAction(), contains('经验 +10'));
      expect(client.calls, hasLength(2));
      expect(client.calls.toSet(), hasLength(1));
      app.dispose();
    },
  );

  test(
    'old backend only gets one legacy write when its response is lost',
    () async {
      final client = _Client()
        ..oldBackend = true
        ..legacyFails = true;
      final app = _App(client, InMemorySessionStorage());
      expect(await app.buyItem('staple_basic'), contains('暂未确认'));
      expect(client.legacyWrites, 1);
      expect(await app.confirmPendingSharedAction(), contains('请核对'));
      expect(client.legacyWrites, 1);
      app.dispose();
    },
  );

  test('another account cannot replay original account journal', () async {
    final client = _Client()..loseResponse = true;
    final storage = InMemorySessionStorage();
    var app = _App(client, storage);
    await app.buyItem('staple_basic');
    app.dispose();
    client.loseResponse = false;
    app = _App(client, storage, userId: 99);
    expect(await app.confirmPendingSharedAction(), '没有待确认的操作。');
    expect(client.calls, hasLength(1));
    app.dispose();
  });
}
