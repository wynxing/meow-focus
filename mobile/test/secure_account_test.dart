import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/account/account_vault.dart';
import 'package:meow_focus/core/account/secure_account_api.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/models/focus_run.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _base = 'https://example.invalid/api/v1';
const _instance = 'fixture-instance-001';
String _token(String c) => List.filled(43, c).join();
String _id() => List.filled(64, 'a').join();

Map<String, dynamic> _sessionJson({
  int uid = 7,
  String access = 'A',
  String refresh = 'B',
  DateTime? expiry,
  DateTime? absolute,
}) {
  return {
    'user_id': uid,
    'session_id': _id(),
    'access_token': _token(access),
    'refresh_token': _token(refresh),
    'access_expires_at':
        (expiry ?? DateTime.now().toUtc().add(const Duration(minutes: 15)))
            .toIso8601String(),
    'absolute_expires_at': (absolute ?? DateTime.utc(2099)).toIso8601String(),
  };
}

SecureAccountSession _session({DateTime? expiry}) =>
    SecureAccountSession.fromServer(
      _sessionJson(expiry: expiry),
      baseUrl: _base,
      serverId: _instance,
      login: 'test-login',
    );

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final FutureOr<ResponseBody> Function(RequestOptions request) respond;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object object, [int status = 200]) =>
    ResponseBody.fromString(
      jsonEncode(object),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

ResponseBody _health([String instance = _instance]) =>
    _json({'status': 'ok', 'auth_mode': 'account', 'server_id': instance});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('secure URL rejects plaintext, userinfo, query and fragments', () {
    for (final url in [
      'http://example.invalid',
      'https://u:p@example.invalid',
      'https://example.invalid?x=a',
      'https://example.invalid/#token',
      'https://example.invalid/other',
    ]) {
      expect(() => secureAccountBase(url), throwsA(isA<AccountFailure>()));
    }
    expect(secureAccountBase('https://example.invalid/').toString(), _base);
  });

  test('capability probe prevents submitting credentials to a legacy or replaced server', () async {
    final dio = Dio();
    final fake = _Adapter(
      (request) => _json({'status': 'ok', 'auth_mode': 'legacy'}),
    );
    dio.httpClientAdapter = fake;
    await expectLater(
      SecureAccountApi.connect(_base, dio: dio),
      throwsA(isA<AccountFailure>()),
    );
    expect(fake.requests.single.uri.path, '/healthz');
    expect(fake.requests.single.headers.containsKey('Authorization'), false);
    expect(fake.requests.single.followRedirects, false);

    final other = Dio();
    final mismatch = _Adapter((_) => _health('fixture-instance-002'));
    other.httpClientAdapter = mismatch;
    await expectLater(
      SecureAccountApi.connect(_base, dio: other, expectedServerId: _instance),
      throwsA(isA<AccountFailure>()),
    );
    expect(mismatch.requests.length, 1);
  });

  test('password policy is negotiated and reason codes are specific', () async {
    for (final value in [null, 'v2', 'v3']) {
      final dio = Dio();
      dio.httpClientAdapter = _Adapter((r) {
        if (r.uri.path == '/healthz') {
          return _json({
            'status': 'ok',
            'auth_mode': 'account',
            'server_id': _instance,
            if (value != null) 'password_policy': value,
          });
        }
        return _json({'error': 'password_policy', 'reason': 'common'}, 400);
      });
      final api = await SecureAccountApi.connect(_base, dio: dio);
      expect(api.passwordPolicy, AccountPasswordPolicy.fromHealth(value));
      expect(api.passwordPolicy.allows('luna7cat'), value == 'v2');
      if (value == 'v2') {
        expect(api.passwordPolicy.allows('lettersOnly'), false);
        expect(api.passwordPolicy.allows('87654321'), false);
        expect(api.passwordPolicy.allows('a1short'), false);
      }
      await expectLater(
        api.claim('fixture', 'password123', _token('C')),
        throwsA(
          isA<AccountFailure>()
              .having((e) => e.reason, 'reason', 'common')
              .having((e) => e.message, 'message', '这个密码太常见或曾泄漏，请换一个。'),
        ),
      );
    }
  });

  test('secure transport pins origin, refuses redirects and scopes refresh to the original account', () async {
    final dio = Dio();
    final fixture = _Adapter((r) {
      if (r.uri.path == '/healthz') return _health();
      if (r.uri.path.endsWith('/login')) return _json(_sessionJson());
      if (r.uri.path.endsWith('/refresh')) {
        return _json(_sessionJson(uid: 8, access: 'C', refresh: 'D'));
      }
      if (r.uri.path.endsWith('/me')) {
        return _json({
          'user': {'id': 7, 'nickname': '旧猫主'},
        });
      }
      return _json({}, 404);
    });
    dio.httpClientAdapter = fixture;
    final api = await SecureAccountApi.connect(_base, dio: dio);
    final session = await api.login('test-login', 'fixture long password');
    expect(session.userId, 7);
    expect((await api.me(session))['nickname'], '旧猫主');
    await expectLater(api.refresh(session), throwsA(isA<AccountFailure>()));
    expect(
      fixture.requests.every(
        (r) => r.uri.origin == 'https://example.invalid' && !r.followRedirects,
      ),
      true,
    );
    expect(fixture.requests.first.headers.containsKey('Authorization'), false);
    final otherSession = SecureAccountSession.fromServer(
      _sessionJson(),
      baseUrl: 'https://other.invalid/api/v1',
      serverId: _instance,
      login: 'test',
    );
    final n = fixture.requests.length;
    await expectLater(
      api.refresh(otherSession),
      throwsA(isA<AccountFailure>()),
    );
    expect(fixture.requests.length, n);
  });

  test('business client never transmits secure token to an external origin or after detaching', () async {
    final client = ApiClient();
    final fixture = _Adapter(
      (_) => _json({
        'user': {'id': 7},
      }),
    );
    client.dio.httpClientAdapter = fixture;
    final session = _session();
    client.bindAccount(session, refresh: (s) async => s, onInvalid: () {});
    await client.fetchMe();
    expect(
      fixture.requests.single.headers['Authorization'],
      'Bearer ${session.accessToken}',
    );
    expect(fixture.requests.single.followRedirects, false);
    await expectLater(
      client.dio.get(
        'https://other.invalid/api/v1/auth/me',
        options: Options(
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
        ),
      ),
      throwsA(isA<DioException>()),
    );
    expect(fixture.requests.length, 1);
    client.clearAccount();
    await expectLater(
      client.dio.get(
        'https://other.invalid/api/v1/auth/me',
        options: Options(
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
        ),
      ),
      throwsA(isA<DioException>()),
    );
    expect(fixture.requests.length, 1);
  });

  test('expired secure session refreshes once before concurrent requests; no writes replayed', () async {
    final client = ApiClient();
    final fixture = _Adapter(
      (_) => _json({
        'user': {'id': 7},
      }),
    );
    client.dio.httpClientAdapter = fixture;
    final expired = _session(
      expiry: DateTime.now().toUtc().subtract(const Duration(seconds: 1)),
    );
    final refreshed = SecureAccountSession.fromServer(
      _sessionJson(
        access: 'C',
        refresh: 'D',
        absolute: expired.absoluteExpiresAt,
      ),
      baseUrl: _base,
      serverId: _instance,
      login: 'test-login',
    );
    final gate = Completer<SecureAccountSession>();
    var count = 0;
    client.bindAccount(
      expired,
      refresh: (_) {
        count++;
        return gate.future;
      },
      onInvalid: () {},
    );
    final a = client.fetchMe();
    final b = client.fetchMe();
    await Future<void>.delayed(Duration.zero);
    gate.complete(refreshed);
    await Future.wait([a, b]);
    expect(count, 1);
    expect(fixture.requests.length, 2);
    expect(
      fixture.requests.every(
        (r) => r.headers['Authorization'] == 'Bearer ${refreshed.accessToken}',
      ),
      true,
    );
  });

  test('ordinary preferences preserve only account identity, remove previous token', () async {
    SharedPreferences.setMockInitialValues({'meow.auth_token': 'legacy-token'});
    final prefs = await SharedPreferences.getInstance();
    final storage = SharedPreferencesSessionStorage(prefs);
    final session = _session();
    await storage.saveConnection(
      serverUrl: _base,
      nickname: '猫主',
      userId: 7,
      authToken: session.accessToken,
      isOnline: true,
      secureAccount: true,
      secureServerId: _instance,
    );
    final saved = storage.load();
    expect(saved.secureAccount, true);
    expect(saved.secureServerId, _instance);
    expect(saved.authToken, isNull);
    expect(prefs.containsKey('meow.auth_token'), false);
    expect(
      prefs.getKeys().any(
        (key) =>
            prefs.get(key) == session.accessToken ||
            prefs.get(key) == session.refreshToken,
      ),
      false,
    );
    final vault = InMemoryAccountVault();
    await vault.write(session);
    expect((await vault.read())?.sameAccount(session), true);
    await vault.clear();
    expect(await vault.read(), isNull);
    await storage.setOfflineDemo();
    expect(storage.load().secureAccount, true);
    expect(storage.load().isOnline, false);
  });

  test('app adopts server user only after verified login; persists encrypted-vault contract and denies downgrade', () async {
    final storage = InMemorySessionStorage();
    final vault = InMemoryAccountVault();
    final accountDio = Dio();
    accountDio.httpClientAdapter = _Adapter((request) {
      if (request.uri.path == '/healthz') return _health();
      if (request.uri.path.endsWith('/login')) return _json(_sessionJson());
      if (request.uri.path.endsWith('/me')) {
        return _json({
          'user': {'id': 7, 'nickname': '老猫主', 'coins': 137},
        });
      }
      if (request.uri.path.endsWith('/logout')) return _json({}, 204);
      return _json({}, 404);
    });
    final business = ApiClient();
    business.dio.httpClientAdapter = _Adapter((request) {
      if (request.uri.path.endsWith('/dashboard')) {
        return _json({'error': 'no active couple'}, 422);
      }
      if (request.uri.path.endsWith('/me')) {
        return _json({
          'user': {'id': 7, 'nickname': '老猫主', 'coins': 137},
        });
      }
      return _json({'items': []});
    });
    final controller = AppController(
      apiClient: business,
      storage: storage,
      accountVault: vault,
      secureConnector: (url, {expectedServerId}) => SecureAccountApi.connect(
        url,
        dio: accountDio,
        expectedServerId: expectedServerId,
      ),
    );
    addTearDown(controller.dispose);
    final result = await controller.connectSecureAccount(
      serverUrl: _base,
      login: 'test-login',
      password: 'fictional password',
    );
    expect(result, contains('已安全登录'));
    FocusRun journal(String? serverId) => FocusRun(
      key: FocusRun.newKey(),
      online: true,
      userId: 7,
      serverUrl: _base,
      serverId: serverId,
      minutes: 25,
      tag: '学习',
      noise: '关闭',
      dualSync: false,
      phase: 'running',
      endsAt: DateTime.now().toUtc().add(const Duration(minutes: 25)),
      sessionId: 42,
    );
    final run = journal(_instance);
    expect(FocusRun.decode(run.encode()).serverId, _instance);
    expect(controller.matchesFocusRun(run), true);
    expect(controller.matchesFocusRun(journal('fixture-instance-002')), false);
    expect(controller.matchesFocusRun(journal(null)), false);
    expect(storage.load().userId, 7);
    expect(storage.load().authToken, isNull);
    expect((await vault.read())?.userId, 7);
    expect(
      await controller.connectAndLogin(
        serverUrl: 'http://example.invalid',
        nickname: 'old',
      ),
      contains('安全账号'),
    );
    await controller.signOutSecureAccount();
    expect(await vault.read(), isNull);
    expect(storage.load().secureAccount, true);
    expect(storage.load().isOnline, false);
  });
}
