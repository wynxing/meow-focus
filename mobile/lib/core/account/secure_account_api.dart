import 'dart:convert';

import 'package:dio/dio.dart';

/// Deliberately excludes legacy nickname authentication. All requests are made
/// against the immutable, explicitly probed HTTPS endpoint, without redirects.
class AccountFailure implements Exception {
  const AccountFailure(this.code, {this.reason});
  final String code;
  final String? reason;
  String get message => switch (code) {
    'https_required' => '安全登录必须使用有效的 HTTPS 服务器地址。',
    'secure_server_required' => '此后端尚未启用安全账号，请先更新服务端。',
    'different_server' => '服务器身份已变化，请重新确认后登录。',
    'password_policy' => switch (reason) {
      'too_short' => '密码太短，请满足下方长度要求。',
      'too_long' => '密码太长，最多 128 个字符。',
      'missing_letter' => '密码缺少英文字母。',
      'missing_digit' => '密码缺少数字。',
      'common' => '这个密码太常见或曾泄漏，请换一个。',
      'invalid_encoding' => '密码含有无法识别的字符，请重新输入。',
      _ => '服务器拒绝了此密码，请检查长度和常见密码规则。',
    },
    'login_policy' => '登录名需要 3～64 个英文字母、数字、点、下划线或连字符。',
    'invalid_credentials_or_invitation' => '账号凭据无效或已过期，请核对后重试。',
    'try_later' => '请求过于频繁，请稍后重试。',
    'session_expired' => '登录状态已失效，请重新登录。',
    'vault_unavailable' => '无法安全保存登录状态，请重新登录或检查设备存储。',
    _ => '暂时无法完成安全认证，请检查网络和服务器。',
  };
  @override
  String toString() => message; // Never print Dio request options or secret bodies.
}

/// Password creation policy; old servers omit the capability. A new client
/// must never present an 8-character minimum to a server still requiring 15.
enum AccountPasswordPolicy {
  legacy,
  v2,
  unknown;

  static AccountPasswordPolicy fromHealth(Object? value) => switch (value) {
    null => AccountPasswordPolicy.legacy,
    'v2' => AccountPasswordPolicy.v2,
    _ => AccountPasswordPolicy.unknown,
  };

  int get minLength => this == AccountPasswordPolicy.v2 ? 8 : 15;
  bool get requiresLetterAndDigit => this == AccountPasswordPolicy.v2;
  bool validLength(String password) =>
      password.runes.length >= minLength && password.runes.length <= 128;
  bool hasLetter(String password) => RegExp(r'[a-zA-Z]').hasMatch(password);
  bool hasDigit(String password) => RegExp(r'[0-9]').hasMatch(password);
  bool allows(String password) =>
      this != AccountPasswordPolicy.unknown &&
      validLength(password) &&
      (!requiresLetterAndDigit || (hasLetter(password) && hasDigit(password)));
}

final _tokenPattern = RegExp(r'^[a-zA-Z0-9_-]{43}$');
final _sessionPattern = RegExp(r'^[a-f0-9]{64}$');
final _serverPattern = RegExp(r'^[a-zA-Z0-9_-]{16,128}$');

Uri secureAccountBase(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !const ['', '/', '/api/v1', '/api/v1/'].contains(uri.path)) {
    throw const AccountFailure('https_required');
  }
  return uri.replace(path: '/api/v1');
}

class SecureAccountSession {
  const SecureAccountSession({
    required this.baseUrl,
    required this.serverId,
    required this.userId,
    required this.login,
    required this.sessionId,
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAt,
    required this.absoluteExpiresAt,
  });

  final String baseUrl, serverId, login, sessionId, accessToken, refreshToken;
  final int userId;
  final DateTime accessExpiresAt, absoluteExpiresAt;

  static SecureAccountSession fromServer(
    Map<String, dynamic> json, {
    required String baseUrl,
    required String serverId,
    required String login,
  }) {
    final uid = json['user_id'];
    final sid = json['session_id'];
    final access = json['access_token'];
    final refresh = json['refresh_token'];
    final accessExpiry = DateTime.tryParse('${json['access_expires_at']}');
    final absoluteExpiry = DateTime.tryParse('${json['absolute_expires_at']}');
    if (uid is! int ||
        uid <= 0 ||
        sid is! String ||
        !_sessionPattern.hasMatch(sid) ||
        access is! String ||
        !_tokenPattern.hasMatch(access) ||
        refresh is! String ||
        !_tokenPattern.hasMatch(refresh) ||
        access == refresh ||
        !_serverPattern.hasMatch(serverId) ||
        accessExpiry == null ||
        absoluteExpiry == null ||
        accessExpiry.isAfter(absoluteExpiry)) {
      throw const AccountFailure('unexpected_response');
    }
    return SecureAccountSession(
      baseUrl: secureAccountBase(baseUrl).toString(),
      serverId: serverId,
      userId: uid,
      login: login,
      sessionId: sid,
      accessToken: access,
      refreshToken: refresh,
      accessExpiresAt: accessExpiry.toUtc(),
      absoluteExpiresAt: absoluteExpiry.toUtc(),
    );
  }

  factory SecureAccountSession.decode(String raw) {
    final json = jsonDecode(raw);
    if (json is! Map<String, dynamic> ||
        json['base_url'] is! String ||
        json['server_id'] is! String ||
        json['login'] is! String) {
      throw const AccountFailure('vault_unavailable');
    }
    return fromServer(
      json,
      baseUrl: json['base_url'] as String,
      serverId: json['server_id'] as String,
      login: json['login'] as String,
    );
  }

  String encode() => jsonEncode({
    'base_url': baseUrl,
    'server_id': serverId,
    'login': login,
    'user_id': userId,
    'session_id': sessionId,
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'access_expires_at': accessExpiresAt.toIso8601String(),
    'absolute_expires_at': absoluteExpiresAt.toIso8601String(),
  });

  bool sameAccount(SecureAccountSession other) =>
      baseUrl == other.baseUrl &&
      serverId == other.serverId &&
      userId == other.userId;
}

class AccountEnrollment {
  const AccountEnrollment(this.userId, this.recoveryCode);
  final int userId;
  final String recoveryCode;
  factory AccountEnrollment.fromJson(Map<String, dynamic> json) {
    final id = json['user_id'];
    final code = json['recovery_code'];
    if (id is! int ||
        id <= 0 ||
        code is! String ||
        !_tokenPattern.hasMatch(code)) {
      throw const AccountFailure('unexpected_response');
    }
    return AccountEnrollment(id, code);
  }
}

class SecureAccountApi {
  SecureAccountApi._(this.base, this.serverId, this.passwordPolicy, this._dio);
  final Uri base;
  final String serverId;
  final AccountPasswordPolicy passwordPolicy;
  final Dio _dio;

  /// Probe is unauthenticated and happens before any token/password is sent.
  static Future<SecureAccountApi> connect(
    String raw, {
    String? expectedServerId,
    Dio? dio,
  }) async {
    final base = secureAccountBase(raw);
    final client =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 8),
          ),
        );
    final data = await _request(client, base.replace(path: '/healthz'), 'GET');
    final id = data['server_id'];
    if (data['status'] != 'ok' ||
        data['auth_mode'] != 'account' ||
        id is! String ||
        !_serverPattern.hasMatch(id)) {
      throw const AccountFailure('secure_server_required');
    }
    if (expectedServerId != null && id != expectedServerId) {
      throw const AccountFailure('different_server');
    }
    return SecureAccountApi._(
      base,
      id,
      AccountPasswordPolicy.fromHealth(data['password_policy']),
      client,
    );
  }

  static Future<Map<String, dynamic>> _request(
    Dio client,
    Uri target,
    String method, {
    Map<String, dynamic>? data,
    String? access,
  }) async {
    try {
      final res = await client.requestUri<dynamic>(
        target,
        data: data,
        options: Options(
          method: method,
          contentType: 'application/json',
          followRedirects: false,
          maxRedirects: 0,
          headers: {
            'Accept': 'application/json',
            if (access != null) 'Authorization': 'Bearer $access',
          },
          validateStatus: (status) =>
              status != null && status >= 200 && status < 300,
        ),
      );
      if (res.statusCode == 204) return {};
      final value = res.data;
      if (value is! Map) {
        throw const AccountFailure('unexpected_response');
      }
      return Map<String, dynamic>.from(value);
    } on DioException catch (error) {
      final data = error.response?.data;
      final serverCode = data is Map ? data['error'] : null;
      const acceptedCodes = {
        'https_required',
        'password_policy',
        'login_policy',
        'try_later',
        'invalid_credentials_or_invitation',
      };
      if (serverCode is String && acceptedCodes.contains(serverCode)) {
        final reason = data is Map ? data['reason'] : null;
        throw AccountFailure(
          serverCode,
          reason: reason is String ? reason : null,
        );
      }
      if (error.response?.statusCode == 401) {
        throw const AccountFailure('session_expired');
      }
      if (error.response?.statusCode == 426) {
        throw const AccountFailure('secure_server_required');
      }
      // Never return or log the original exception (it may include request data).
      throw const AccountFailure('connection_failed');
    }
  }

  Uri _url(String path) => base.replace(path: '${base.path}/$path');

  void _check(SecureAccountSession session) {
    if (session.baseUrl != base.toString() || session.serverId != serverId) {
      throw const AccountFailure('different_server');
    }
  }

  Future<SecureAccountSession> login(String login, String password) async {
    final data = await _request(
      _dio,
      _url('auth/account/login'),
      'POST',
      data: {'login': login, 'password': password},
    );
    return SecureAccountSession.fromServer(
      data,
      baseUrl: base.toString(),
      serverId: serverId,
      login: login,
    );
  }

  Future<AccountEnrollment> claim(
    String login,
    String password,
    String code,
  ) async => AccountEnrollment.fromJson(
    await _request(
      _dio,
      _url('auth/account/claim'),
      'POST',
      data: {'login': login, 'password': password, 'code': code},
    ),
  );

  Future<AccountEnrollment> recover(
    String login,
    String password,
    String code,
  ) async => AccountEnrollment.fromJson(
    await _request(
      _dio,
      _url('auth/account/recover'),
      'POST',
      data: {'login': login, 'password': password, 'recovery_code': code},
    ),
  );

  Future<SecureAccountSession> refresh(SecureAccountSession session) async {
    _check(session);
    final data = await _request(
      _dio,
      _url('auth/account/refresh'),
      'POST',
      data: {'refresh_token': session.refreshToken},
    );
    final next = SecureAccountSession.fromServer(
      data,
      baseUrl: base.toString(),
      serverId: serverId,
      login: session.login,
    );
    if (!next.sameAccount(session) ||
        next.sessionId != session.sessionId ||
        next.absoluteExpiresAt != session.absoluteExpiresAt) {
      throw const AccountFailure('different_server');
    }
    return next;
  }

  Future<Map<String, dynamic>> me(SecureAccountSession session) async {
    _check(session);
    final data = await _request(
      _dio,
      _url('auth/me'),
      'GET',
      access: session.accessToken,
    );
    final user = data['user'];
    if (user is! Map || user['id'] != session.userId) {
      throw const AccountFailure('different_server');
    }
    return Map<String, dynamic>.from(user);
  }

  Future<AccountEnrollment> changePassword(
    SecureAccountSession session,
    String oldPassword,
    String newPassword,
  ) async {
    _check(session);
    final en = AccountEnrollment.fromJson(
      await _request(
        _dio,
        _url('auth/account/change-password'),
        'POST',
        access: session.accessToken,
        data: {
          'login': session.login,
          'old_password': oldPassword,
          'new_password': newPassword,
        },
      ),
    );
    if (en.userId != session.userId) {
      throw const AccountFailure('different_server');
    }
    return en;
  }

  Future<void> logout(SecureAccountSession session) async {
    _check(session);
    await _request(
      _dio,
      _url('auth/account/logout'),
      'POST',
      access: session.accessToken,
    );
  }
}
