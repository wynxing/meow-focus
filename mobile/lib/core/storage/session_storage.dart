import 'package:shared_preferences/shared_preferences.dart';

/// Persisted client connection settings and lightweight UI preferences.
class PersistedSession {
  const PersistedSession({
    this.serverUrl,
    this.nickname,
    this.authToken,
    this.userId,
    this.isOnline = false,
    this.secureAccount = false,
    this.secureServerId,
    this.showWelcomeGuide = true,
  });

  final String? serverUrl;
  final String? nickname;
  final String? authToken;
  final int? userId;
  final bool isOnline;
  final bool secureAccount;
  final String? secureServerId;
  final bool showWelcomeGuide;
}

/// Key-value persistence contract for server URL, login token, and onboarding state.
abstract class SessionStorage {
  PersistedSession load();

  Future<void> saveConnection({
    required String serverUrl,
    required String nickname,
    String? authToken,
    int? userId,
    required bool isOnline,
    bool secureAccount = false,
    String? secureServerId,
  });

  /// Switches back to demo mode while keeping the last server URL and nickname.
  Future<void> setOfflineDemo();

  Future<void> setShowWelcomeGuide(bool show);

  /// Device-only completed demo timers. Never mixed with server history.
  String? loadLocalFocusWeek();
  Future<void> saveLocalFocusWeek(String json);

  String? loadAction(String scope);
  Future<void> saveAction(String scope, String? json);

  String? loadFocusRun();
  Future<void> saveFocusRun(String? json);

  /// Dormant journal for an explicitly different account/device demo scope.
  /// It cannot be used by another authenticated owner.
  String? loadParkedFocusRun(String ownerKey);
  Future<void> saveParkedFocusRun(String ownerKey, String? json);
}

class InMemorySessionStorage implements SessionStorage {
  InMemorySessionStorage([PersistedSession initial = const PersistedSession()])
    : _current = initial;

  PersistedSession _current;
  String? _localFocusWeek;
  String? _focusRun;
  final _parkedFocusRuns = <String, String>{};
  final _actions = <String, String>{};

  @override
  String? loadAction(String scope) => _actions[scope];

  @override
  Future<void> saveAction(String scope, String? json) async {
    if (json == null) {
      _actions.remove(scope);
    } else {
      _actions[scope] = json;
    }
  }

  @override
  String? loadFocusRun() => _focusRun;

  @override
  Future<void> saveFocusRun(String? json) async {
    _focusRun = json;
  }

  @override
  String? loadParkedFocusRun(String ownerKey) => _parkedFocusRuns[ownerKey];

  @override
  Future<void> saveParkedFocusRun(String ownerKey, String? json) async {
    if (json == null) {
      _parkedFocusRuns.remove(ownerKey);
    } else {
      _parkedFocusRuns[ownerKey] = json;
    }
  }

  @override
  PersistedSession load() => _current;

  @override
  Future<void> saveConnection({
    required String serverUrl,
    required String nickname,
    String? authToken,
    int? userId,
    required bool isOnline,
    bool secureAccount = false,
    String? secureServerId,
  }) async {
    _current = PersistedSession(
      serverUrl: serverUrl,
      nickname: nickname,
      authToken: secureAccount ? null : authToken,
      secureAccount: secureAccount,
      secureServerId: secureServerId,
      userId: userId,
      isOnline: isOnline,
      showWelcomeGuide: _current.showWelcomeGuide,
    );
  }

  @override
  Future<void> setOfflineDemo() async {
    _current = PersistedSession(
      serverUrl: _current.serverUrl,
      nickname: _current.nickname,
      authToken: null,
      userId: null,
      isOnline: false,
      secureAccount: _current.secureAccount,
      secureServerId: _current.secureServerId,
      showWelcomeGuide: _current.showWelcomeGuide,
    );
  }

  @override
  String? loadLocalFocusWeek() => _localFocusWeek;

  @override
  Future<void> saveLocalFocusWeek(String json) async {
    _localFocusWeek = json;
  }

  @override
  Future<void> setShowWelcomeGuide(bool show) async {
    _current = PersistedSession(
      serverUrl: _current.serverUrl,
      nickname: _current.nickname,
      authToken: _current.authToken,
      userId: _current.userId,
      isOnline: _current.isOnline,
      secureAccount: _current.secureAccount,
      secureServerId: _current.secureServerId,
      showWelcomeGuide: show,
    );
  }
}

class SharedPreferencesSessionStorage implements SessionStorage {
  SharedPreferencesSessionStorage(this._prefs);

  static const _keyServerUrl = 'meow.server_url';
  static const _keyNickname = 'meow.nickname';
  static const _keyAuthToken = 'meow.auth_token';
  static const _keySecureAccount = 'meow.secure_account.v1';
  static const _keySecureServerId = 'meow.secure_server_id.v1';
  static const _keyUserId = 'meow.user_id';
  static const _keyIsOnline = 'meow.is_online';
  static const _keyShowWelcomeGuide = 'meow.show_welcome_guide';
  static const _keyLocalFocusWeek = 'meow.local_focus_week.v1';
  static const _keyFocusRun = 'meow.focus_run.v1';
  static const _parkedFocusRunPrefix = 'meow.focus_parked.v1.';

  final SharedPreferences _prefs;

  @override
  String? loadAction(String scope) => _prefs.getString("meow.action.v1.$scope");

  @override
  Future<void> saveAction(String scope, String? json) async {
    final key = "meow.action.v1.$scope";
    final ok = json == null
        ? await _prefs.remove(key)
        : await _prefs.setString(key, json);
    if (!ok) {
      throw StateError("Could not save pending action");
    }
  }

  @override
  PersistedSession load() {
    final rawUrl = _prefs.getString(_keyServerUrl)?.trim();
    final rawNick = _prefs.getString(_keyNickname)?.trim();
    final rawToken = _prefs.getString(_keyAuthToken)?.trim();
    return PersistedSession(
      serverUrl: (rawUrl == null || rawUrl.isEmpty) ? null : rawUrl,
      nickname: (rawNick == null || rawNick.isEmpty) ? null : rawNick,
      authToken:
          (_prefs.getBool(_keySecureAccount) == true ||
              rawToken == null ||
              rawToken.isEmpty)
          ? null
          : rawToken,
      secureAccount: _prefs.getBool(_keySecureAccount) ?? false,
      secureServerId: _prefs.getString(_keySecureServerId),
      userId: _prefs.getInt(_keyUserId),
      isOnline: _prefs.getBool(_keyIsOnline) ?? false,
      showWelcomeGuide: _prefs.getBool(_keyShowWelcomeGuide) ?? true,
    );
  }

  @override
  Future<void> saveConnection({
    required String serverUrl,
    required String nickname,
    String? authToken,
    int? userId,
    required bool isOnline,
    bool secureAccount = false,
    String? secureServerId,
  }) async {
    if (!await _prefs.setBool(_keySecureAccount, secureAccount)) {
      throw StateError('Could not save account mode');
    }
    if (secureAccount && secureServerId != null) {
      if (!await _prefs.setString(_keySecureServerId, secureServerId)) {
        throw StateError('Could not save service identity');
      }
    } else {
      await _prefs.remove(_keySecureServerId);
    }
    await _prefs.setString(_keyServerUrl, serverUrl);
    await _prefs.setString(_keyNickname, nickname);
    await _prefs.setBool(_keyIsOnline, isOnline);
    if (!secureAccount && authToken != null && authToken.isNotEmpty) {
      await _prefs.setString(_keyAuthToken, authToken);
    } else {
      await _prefs.remove(_keyAuthToken);
    }
    if (userId != null) {
      await _prefs.setInt(_keyUserId, userId);
    } else {
      await _prefs.remove(_keyUserId);
    }
  }

  @override
  Future<void> setOfflineDemo() async {
    await _prefs.setBool(_keyIsOnline, false);
    await _prefs.remove(_keyAuthToken);
    await _prefs.remove(_keyUserId);
  }

  @override
  String? loadLocalFocusWeek() => _prefs.getString(_keyLocalFocusWeek);

  @override
  Future<void> saveLocalFocusWeek(String json) async {
    if (!await _prefs.setString(_keyLocalFocusWeek, json)) {
      throw StateError('Could not save local focus history');
    }
  }

  @override
  String? loadFocusRun() => _prefs.getString(_keyFocusRun);

  @override
  Future<void> saveFocusRun(String? json) async {
    final ok = json == null
        ? await _prefs.remove(_keyFocusRun)
        : await _prefs.setString(_keyFocusRun, json);
    if (!ok) throw StateError('Could not save focus run');
  }

  @override
  String? loadParkedFocusRun(String ownerKey) =>
      _prefs.getString('$_parkedFocusRunPrefix$ownerKey');

  @override
  Future<void> saveParkedFocusRun(String ownerKey, String? json) async {
    final key = '$_parkedFocusRunPrefix$ownerKey';
    final ok = json == null
        ? await _prefs.remove(key)
        : await _prefs.setString(key, json);
    if (!ok) throw StateError('Could not save parked focus run');
  }

  @override
  Future<void> setShowWelcomeGuide(bool show) async {
    await _prefs.setBool(_keyShowWelcomeGuide, show);
  }
}
