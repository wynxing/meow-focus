import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../account/secure_account_api.dart';
import '../models/shared_goal.dart';
import '../models/quiet_note.dart';

class SseEvent {
  const SseEvent({required this.type, required this.data});
  final String type;
  final Map<String, dynamic> data;
}

class ApiClient {
  ApiClient({String baseUrl = 'http://localhost:8080/api/v1'})
    : dio = Dio(
        BaseOptions(
          baseUrl: normalizeBaseUrl(baseUrl),
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 8),
        ),
      ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: _guardAccountRequest,
        onResponse: (response, handler) {
          final generation =
              response.requestOptions.extra['_account_generation'];
          if (generation != null && generation != _accountGeneration) {
            handler.reject(
              DioException(
                requestOptions: response.requestOptions,
                error: const AccountFailure('different_server'),
              ),
            );
          } else {
            handler.next(response);
          }
        },
        onError: (error, handler) {
          final generation = error.requestOptions.extra['_account_generation'];
          if (generation != null &&
              generation == _accountGeneration &&
              error.response?.statusCode == 401) {
            _onAccountInvalid?.call();
          }
          // Business mutations are never automatically replayed after a 401.
          handler.next(error);
        },
      ),
    );
  }

  final Dio dio;
  SecureAccountSession? _account;
  String? _previousAccountAccessToken;
  Future<SecureAccountSession>? _refreshInFlight;
  Future<SecureAccountSession> Function(SecureAccountSession)? _refreshAccount;
  void Function()? _onAccountInvalid;
  int _accountGeneration = 0;

  SecureAccountSession? get accountSession => _account;

  void bindAccount(
    SecureAccountSession session, {
    required Future<SecureAccountSession> Function(SecureAccountSession)
    refresh,
    required void Function() onInvalid,
  }) {
    _accountGeneration++;
    _account = session;
    _previousAccountAccessToken = null;
    _refreshInFlight = null;
    _refreshAccount = refresh;
    _onAccountInvalid = onInvalid;
    dio.options.baseUrl = session.baseUrl;
    authToken = session.accessToken;
    currentUserId = session.userId;
  }

  void clearAccount() {
    _accountGeneration++;
    _account = null;
    _previousAccountAccessToken = null;
    _refreshInFlight = null;
    _refreshAccount = null;
    _onAccountInvalid = null;
    authToken = null;
    currentUserId = null;
  }

  Future<SecureAccountSession> _freshAccount(
    SecureAccountSession original,
    int generation,
  ) async {
    if (original.accessExpiresAt.isAfter(
      DateTime.now().toUtc().add(const Duration(seconds: 30)),
    )) {
      return original;
    }
    final refresh = _refreshAccount;
    if (refresh == null) throw const AccountFailure('session_expired');
    final task = _refreshInFlight ??= refresh(original);
    try {
      final result = await task;
      if (generation != _accountGeneration ||
          !result.sameAccount(original) ||
          result.sessionId != original.sessionId) {
        throw const AccountFailure('different_server');
      }
      if (_account?.accessToken != result.accessToken) {
        _previousAccountAccessToken = original.accessToken;
      }
      _account = result;
      authToken = result.accessToken;
      return result;
    } finally {
      if (identical(_refreshInFlight, task)) _refreshInFlight = null;
    }
  }

  Future<void> _guardAccountRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final original = _account;
    options.extra['_account_generation'] = _accountGeneration;
    final header = options.headers['Authorization']?.toString();
    if (original == null) {
      // A queued request from a detached secure session must not escape via
      // the legacy client. Legacy tokens are a different format.
      if (header != null &&
          RegExp(r'^Bearer [a-zA-Z0-9_-]{43}$').hasMatch(header)) {
        handler.reject(
          DioException(
            requestOptions: options,
            error: const AccountFailure('session_expired'),
          ),
        );
        return;
      }
      handler.next(options);
      return;
    }
    final generation = _accountGeneration;
    options.extra['_account_generation'] = generation;
    try {
      final expected = Uri.parse(original.baseUrl);
      final target = options.uri;
      if (target.scheme != 'https' ||
          target.origin != expected.origin ||
          target.userInfo.isNotEmpty ||
          !target.path.startsWith('${expected.path}/') ||
          (header != 'Bearer ${original.accessToken}' &&
              (_previousAccountAccessToken == null ||
                  header != 'Bearer ${_previousAccountAccessToken!}'))) {
        throw const AccountFailure('different_server');
      }
      final fresh = await _freshAccount(original, generation);
      if (generation != _accountGeneration) {
        throw const AccountFailure('different_server');
      }
      options.headers['Authorization'] = 'Bearer ${fresh.accessToken}';
      options.followRedirects = false;
      options.maxRedirects = 0;
      handler.next(options);
    } catch (error) {
      if (generation == _accountGeneration &&
          error is AccountFailure &&
          (error.code == 'session_expired' ||
              error.code == 'invalid_credentials_or_invitation' ||
              error.code == 'vault_unavailable')) {
        _onAccountInvalid?.call();
      }
      handler.reject(
        DioException(
          requestOptions: options,
          error: error is AccountFailure
              ? error
              : const AccountFailure('connection_failed'),
        ),
      );
    }
  }

  int? currentUserId;
  String? authToken;

  String get baseUrl => dio.options.baseUrl;

  void updateBaseUrl(String baseUrl) {
    if (_account != null && normalizeBaseUrl(baseUrl) != _account!.baseUrl) {
      throw const AccountFailure('different_server');
    }
    if (dio.options.baseUrl != normalizeBaseUrl(baseUrl)) _accountGeneration++;
    dio.options.baseUrl = normalizeBaseUrl(baseUrl);
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isEmpty) {
      return 'http://localhost:8080/api/v1';
    }
    if (!trimmed.endsWith('/api/v1')) {
      trimmed = '$trimmed/api/v1';
    }
    return trimmed;
  }

  Options _authOptions({Duration? receiveTimeout}) => Options(
    receiveTimeout: receiveTimeout,
    headers: authToken != null && authToken!.isNotEmpty
        ? {'Authorization': 'Bearer $authToken'}
        : null,
  );

  static bool isNotPairedError(Object error) {
    if (error is! DioException) return false;
    final data = error.response?.data;
    if (error.response?.statusCode == 422 && data is Map<String, dynamic>) {
      final errText = data['error'] as String? ?? '';
      return errText.contains('no active couple');
    }
    return false;
  }

  static String describeError(Object error) {
    if (error is AccountFailure) return error.message;
    if (error is DioException) {
      if (error.error is AccountFailure) {
        return (error.error as AccountFailure).message;
      }
      if (error.response?.statusCode == 401) {
        return '登录状态已失效，请重新连接登录';
      }
      if (error.response?.statusCode == 403) {
        return '没有权限执行该操作';
      }
      final data = error.response?.data;
      if (data is Map<String, dynamic>) {
        if (data['message'] is String &&
            (data['message'] as String).isNotEmpty) {
          return data['message'] as String;
        }
        if (data['error'] is String && (data['error'] as String).isNotEmpty) {
          final errText = data['error'] as String;
          if (errText.contains('own invite code')) {
            return '不能输入自己的配对码哦';
          }
          if (errText.contains('already paired')) {
            return '当前已有共养中的猫咪，或该配对码已被使用';
          }
          if (errText.contains('no active couple')) {
            return '当前还没有领养或配对猫咪，先去配对设置吧';
          }
          if (errText.contains('insufficient coins')) {
            return '金币不够啦，先专注一个番茄钟赚点吧';
          }
          if (errText.contains('insufficient inventory')) {
            return '共享背包里没有这份食物了，先去商店买点吧';
          }
          if (errText.contains('nudge is on cooldown')) {
            return '6 小时内已经轻戳过 TA 啦，稍后再试';
          }
          if (errText.contains('already owned')) {
            return '这项小屋物品已经拥有啦，可直接摆放到小屋';
          }
          if (errText.contains('not in unbind cooling')) {
            return '当前已不在解绑冷静期中';
          }
          if (errText.contains('target minutes must be between')) {
            return '单次专注时长需在 10 到 120 分钟之间';
          }
          if (errText.contains('not found')) {
            return '未找到对应记录或配对码不存在';
          }
          return errText;
        }
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.connectionError) {
        return '无法连接后端服务，请确认地址和网络';
      }
      return error.message ?? '请求失败';
    }
    return error.toString();
  }

  Future<bool> pingHealth() async {
    try {
      final root = baseUrl.replaceFirst(RegExp(r'/api/v1$'), '');
      final res = await dio.get<Map<String, dynamic>>('$root/healthz');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> login(String nickname) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/auth/login',
      data: {'nickname': nickname},
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchMe() async {
    final res = await dio.get<Map<String, dynamic>>(
      '/auth/me',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> adopt(String catName, String breed) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/adopt',
      data: {'cat_name': catName, 'breed': breed},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> pair(String inviteCode) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/pair',
      data: {'invite_code': inviteCode},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> requestUnbind({bool immediate = false}) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/unbind',
      data: {'immediate': immediate},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> cancelUnbind() async {
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/unbind/cancel',
      data: const <String, dynamic>{},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  void _requireGoalAccount() {
    // The existing secure transport also pins HTTPS origin and generation on
    // queued requests. Never call a goal route using the legacy token.
    if (_account == null) throw const AccountFailure('secure_server_required');
  }

  Future<Map<String, dynamic>> fetchSharedGoal() async {
    _requireGoalAccount();
    final res = await dio.get<Map<String, dynamic>>(
      '/couples/shared-goal',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> applySharedGoal(
    SharedGoalCommand command,
  ) async {
    _requireGoalAccount();
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/shared-goal/command',
      data: command.toJson(),
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchSharedGoalReceipt(
    SharedGoalCommand command,
  ) async {
    _requireGoalAccount();
    final res = await dio.get<Map<String, dynamic>>(
      '/couples/shared-goal/receipts/${command.coupleId}/${command.requestId}',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchQuietNotes() async {
    _requireGoalAccount();
    final res = await dio.get<Map<String, dynamic>>(
      '/couples/quiet-notes',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> applyQuietNote(
    QuietNoteIntent intent,
    String? body,
  ) async {
    _requireGoalAccount();
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/quiet-notes/command',
      data: intent.command(body),
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchQuietNoteReceipt(
    QuietNoteIntent intent,
  ) async {
    _requireGoalAccount();
    final res = await dio.get<Map<String, dynamic>>(
      '/couples/quiet-notes/receipts/${intent.coupleId}/${intent.requestId}',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchDashboard() async {
    final res = await dio.get<Map<String, dynamic>>(
      '/couples/dashboard',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchCat() async {
    final res = await dio.get<Map<String, dynamic>>(
      '/cat',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> applyRecoverableAction(
    Map<String, dynamic> body,
  ) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/actions',
      data: body,
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchActionReceipt(String requestId) async {
    final res = await dio.get<Map<String, dynamic>>(
      '/actions/$requestId',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> feedCat(String itemId, String note) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/cat/feed',
      data: {'item_id': itemId, 'note': note},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> petCat() async {
    final res = await dio.post<Map<String, dynamic>>(
      '/cat/pet',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> nudgePartner() async {
    final res = await dio.post<Map<String, dynamic>>(
      '/cat/nudge',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> toggleVacation(bool enable) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/cat/vacation',
      data: {'enable': enable},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> startFocus({
    required String tag,
    required String mode,
    required int targetMinutes,
  }) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/focus/start',
      data: {'tag': tag, 'mode': mode, 'target_minutes': targetMinutes},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> startRecoverableFocus({
    required String requestId,
    required String tag,
    required int targetMinutes,
  }) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/focus/start-recoverable',
      data: {
        'request_id': requestId,
        'tag': tag,
        'mode': 'countdown',
        'target_minutes': targetMinutes,
      },
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchFocusSession(int id) async {
    final res = await dio.get<Map<String, dynamic>>(
      '/focus/session/$id',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchFocusRequest(String id) async {
    final res = await dio.get<Map<String, dynamic>>(
      '/focus/request/$id',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  // A plain 404 from an old router is not the JSON "not found" response of
  // the recovery API. Only that explicit version mismatch permits fallback.
  static bool isUnsupportedFocusRecovery(Object err) =>
      err is DioException &&
      err.response?.statusCode == 404 &&
      err.response?.data is String &&
      (err.response!.data as String).trim() == '404 page not found';

  Future<Map<String, dynamic>> finishFocus(int sessionId) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/focus/finish',
      data: {'session_id': sessionId},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> abortFocus(int sessionId) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/focus/abort',
      data: {'session_id': sessionId},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchFocusWeek({String timezone = "UTC"}) async {
    final res = await dio.get<Map<String, dynamic>>(
      '/focus/weekly',
      queryParameters: timezone == 'UTC' ? null : {'timezone': timezone},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchShop() async {
    final res = await dio.get<Map<String, dynamic>>(
      '/shop/items',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> buyShopItem(
    String itemId, {
    int quantity = 1,
  }) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/shop/buy',
      data: {'item_id': itemId, 'quantity': quantity},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> equipDecor(String itemId, bool equipped) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/shop/decor/equip',
      data: {'item_id': itemId, 'equipped': equipped},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Stream<SseEvent> connectRealtimeStream() async* {
    final res = await dio.get<ResponseBody>(
      '/realtime/stream',
      options: Options(
        responseType: ResponseType.stream,
        receiveTimeout: Duration.zero,
        headers: {
          'Accept': 'text/event-stream',
          if (authToken != null && authToken!.isNotEmpty)
            'Authorization': 'Bearer $authToken',
        },
      ),
    );
    final body = res.data;
    if (body == null) return;

    String eventType = 'message';
    final lines = body.stream
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lines) {
      if (line.isEmpty) {
        eventType = 'message';
        continue;
      }
      if (line.startsWith('event:')) {
        eventType = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        final raw = line.substring(5).trim();
        if (raw.isEmpty) continue;
        try {
          final parsed = jsonDecode(raw);
          final data = parsed is Map<String, dynamic>
              ? parsed
              : <String, dynamic>{'payload': parsed};
          final actualType = (data['type'] as String?) ?? eventType;
          yield SseEvent(type: actualType, data: data);
        } catch (_) {
          // Ignore malformed keepalive or partial SSE payloads
        }
      }
    }
  }
}
