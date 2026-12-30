import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assets/asset_manifest.dart';
import '../config/device_timezone.dart';
import '../account/secure_account_api.dart';
import '../account/account_vault.dart';
import '../audio/sound_service.dart';
import '../models/app_models.dart';
import '../models/cat_surprise.dart';
import '../models/focus_week.dart';
import '../models/growth_memories.dart';
import '../models/shared_goal.dart';
import '../models/focus_run.dart';
import '../network/api_client.dart';
import '../storage/session_storage.dart';
import '../widget/widget_snapshot.dart';
import '../notifications/quiet_notification_policy.dart';

class AppViewState {
  const AppViewState({
    required this.cat,
    required this.self,
    required this.partner,
    required this.shopCatalog,
    required this.inventory,
    required this.feedLogs,
    required this.inviteCode,
    required this.isPaired,
    required this.lightingMode,
    required this.daysTogether,
    required this.totalDualSyncs,
    this.petCountToday = 0,
    this.unbindCooling = false,
    this.isOnline = false,
    this.secureAccount = false,
    this.serverUrl = 'http://localhost:8080/api/v1',
    this.activeFocusSessionId,
    this.activeCoupleId,
    this.widgetCatEvidence,
    this.catSurprises,
    this.householdEpoch = 0,
    this.lastRealtimeNotice,
    this.showWelcomeGuide = true,
  });

  final CatState cat;
  final PartnerSummary self;
  final PartnerSummary partner;
  final List<ShopItem> shopCatalog;
  final List<InventoryItem> inventory;
  final List<FeedingLogEntry> feedLogs;
  final String inviteCode;
  final bool isPaired;
  final RoomLightingMode lightingMode;
  final int daysTogether;
  final int totalDualSyncs;
  final int petCountToday;
  final bool unbindCooling;
  final bool isOnline;
  final bool secureAccount;
  final String serverUrl;
  final int? activeFocusSessionId;
  final int? activeCoupleId;
  final WidgetCatEvidence? widgetCatEvidence;
  final List<CatSurprise>? catSurprises;
  CatSurprise? get latestCatSurprise =>
      catSurprises == null || catSurprises!.isEmpty
      ? null
      : catSurprises!.first;
  final int householdEpoch;
  final String? lastRealtimeNotice;
  final bool showWelcomeGuide;

  bool get hasAdoptedCat => !isOnline || isPaired || inviteCode.isNotEmpty;

  CatActionState get currentCatAction {
    if (cat.satiety <= 0 || cat.visualStatus == 'hiding_box') {
      return CatActionState.hungryBox;
    }
    if (cat.mood >= 90) {
      return CatActionState.happyPet;
    }
    return CatActionState.idleNap;
  }

  String get latestNote =>
      feedLogs.isEmpty ? '刚留了一碗小鱼干，加油！' : feedLogs.first.note;

  bool isDecorEquipped(String itemId) {
    for (final entry in inventory) {
      if (entry.itemId == itemId && entry.quantity > 0 && entry.isEquipped) return true;
    }
    return false;
  }

  AppViewState copyWith({
    CatState? cat,
    PartnerSummary? self,
    PartnerSummary? partner,
    List<ShopItem>? shopCatalog,
    List<InventoryItem>? inventory,
    List<FeedingLogEntry>? feedLogs,
    String? inviteCode,
    bool? isPaired,
    RoomLightingMode? lightingMode,
    int? daysTogether,
    int? totalDualSyncs,
    int? petCountToday,
    bool? unbindCooling,
    bool? isOnline,
    bool? secureAccount,
    String? serverUrl,
    int? activeFocusSessionId,
    int? activeCoupleId,
    bool clearActiveCouple = false,
    WidgetCatEvidence? widgetCatEvidence,
    bool clearWidgetCat = false,
    List<CatSurprise>? catSurprises,
    bool clearCatSurprises = false,
    bool clearActiveFocusSession = false,
    String? lastRealtimeNotice,
    bool clearRealtimeNotice = false,
    bool? showWelcomeGuide,
  }) {
    final nextOnline = isOnline ?? this.isOnline;
    final nextPaired = isPaired ?? this.isPaired;
    final nextCooling = unbindCooling ?? this.unbindCooling;
    final nextSecure = secureAccount ?? this.secureAccount;
    final nextUrl = serverUrl ?? this.serverUrl;
    final identityChanged =
        (cat?.id ?? this.cat.id) != this.cat.id ||
        (self?.userId ?? this.self.userId) != this.self.userId ||
        (partner?.userId ?? this.partner.userId) != this.partner.userId ||
        nextUrl != this.serverUrl ||
        nextSecure != this.secureAccount;
    final nextCouple =
        clearActiveCouple || !nextOnline || !nextPaired || nextCooling
        ? null
        : activeCoupleId ?? (identityChanged ? null : this.activeCoupleId);
    final epochChanged =
        identityChanged ||
        nextCouple != this.activeCoupleId ||
        nextOnline != this.isOnline ||
        nextPaired != this.isPaired ||
        nextCooling != this.unbindCooling;
    return AppViewState(
      activeCoupleId: nextCouple,
      widgetCatEvidence:
          clearWidgetCat ||
              !nextOnline ||
              !nextSecure ||
              !nextPaired ||
              nextCooling ||
              nextCouple == null
          ? null
          : (widgetCatEvidence ??
                (epochChanged ? null : this.widgetCatEvidence)),
      catSurprises:
          clearCatSurprises ||
              !nextOnline ||
              !nextPaired ||
              nextCooling ||
              nextCouple == null
          ? null
          : catSurprises ?? (epochChanged ? null : this.catSurprises),
      householdEpoch: householdEpoch + (epochChanged ? 1 : 0),
      cat: cat ?? this.cat,
      self: self ?? this.self,
      partner: partner ?? this.partner,
      shopCatalog: shopCatalog ?? this.shopCatalog,
      inventory: inventory ?? this.inventory,
      feedLogs: feedLogs ?? this.feedLogs,
      inviteCode: inviteCode ?? this.inviteCode,
      isPaired: isPaired ?? this.isPaired,
      lightingMode: lightingMode ?? this.lightingMode,
      daysTogether: daysTogether ?? this.daysTogether,
      totalDualSyncs: totalDualSyncs ?? this.totalDualSyncs,
      petCountToday: petCountToday ?? this.petCountToday,
      unbindCooling: unbindCooling ?? this.unbindCooling,
      isOnline: isOnline ?? this.isOnline,
      secureAccount: secureAccount ?? this.secureAccount,
      serverUrl: serverUrl ?? this.serverUrl,
      activeFocusSessionId: clearActiveFocusSession
          ? null
          : (activeFocusSessionId ?? this.activeFocusSessionId),
      lastRealtimeNotice: clearRealtimeNotice
          ? null
          : (lastRealtimeNotice ?? this.lastRealtimeNotice),
      showWelcomeGuide: showWelcomeGuide ?? this.showWelcomeGuide,
    );
  }
}

/// Binding between a running timer and the connection it started under.
/// It contains no credentials and must not be persisted as an auth token.
typedef FocusRunScope = ({
  bool online,
  int userId,
  String serverUrl,
  String? serverId,
  int epoch,
});

class AppController extends StateNotifier<AppViewState> {
  AppController({
    ApiClient? apiClient,
    SessionStorage? storage,
    AccountVault? accountVault,
    Future<String> Function()? reportTimezone,
    Future<SecureAccountApi> Function(String, {String? expectedServerId})?
    secureConnector,
  }) : apiClient = apiClient ?? ApiClient(),
       storage = storage ?? InMemorySessionStorage(),
       accountVault = accountVault ?? InMemoryAccountVault(),
       reportTimezone = reportTimezone ?? readDeviceReportTimezone,
       secureConnector =
           secureConnector ??
           ((raw, {expectedServerId}) => SecureAccountApi.connect(
             raw,
             expectedServerId: expectedServerId,
           )),
       super(_initialStateFromStorage(storage, apiClient)) {
    final saved = this.storage.load();
    if (saved.serverUrl != null) {
      this.apiClient.updateBaseUrl(saved.serverUrl!);
    }
    if (saved.isOnline &&
        saved.serverUrl != null &&
        (saved.secureAccount ||
            (saved.nickname != null && saved.nickname!.trim().isNotEmpty))) {
      unawaited(restoreSession());
    }
  }

  static const CatState emptyCat = CatState(
    id: 0,
    name: '等待领养的小猫',
    breed: 'orange',
    stage: 1,
    level: 1,
    exp: 0,
    nextLevelExp: 30,
    satiety: 0,
    mood: 0,
    visualStatus: 'energetic',
  );

  final ApiClient apiClient;
  bool _petInFlight = false;
  bool _actionInFlight = false;
  final SessionStorage storage;
  final AccountVault accountVault;
  final Future<String> Function() reportTimezone;
  final Future<SecureAccountApi> Function(String, {String? expectedServerId})
  secureConnector;
  SecureAccountApi? _secureApi;
  bool _restoringSecure = false;
  StreamSubscription<SseEvent>? _sseSub;
  final _companionNudges = StreamController<CompanionNudgeSignal>.broadcast(
    sync: true,
  );
  Stream<CompanionNudgeSignal> get companionNudges => _companionNudges.stream;
  int _realtimeGeneration = 0;
  SharedGoalScope? _streamReminderScope;
  Timer? _sseReconnectTimer;
  bool _disposed = false;
  int _connectionEpoch = 0;
  int _widgetSyncGeneration = 0;
  int _widgetUnbindsInFlight = 0;

  // Invalidate older in-flight dashboard reads without touching the
  // existing business/navigation state. A logout begins before its IO.
  void _clearWidgetEvidence() {
    _widgetSyncGeneration++;
    if (!_disposed &&
        (state.widgetCatEvidence != null || state.catSurprises != null)) {
      state = state.copyWith(clearWidgetCat: true, clearCatSurprises: true);
    }
  }

  WidgetCatEvidence? get currentWidgetCatEvidence =>
      currentGoalScope == null ? null : state.widgetCatEvidence;

  // A known sync failure or an in-progress unbind must revoke queued local
  // reminders before the asynchronous business request finishes.
  SharedGoalScope? get currentReminderScope =>
      _widgetUnbindsInFlight == 0 && currentWidgetCatEvidence != null
      ? currentGoalScope
      : null;

  FocusRunScope get focusRunScope => (
    online: state.isOnline,
    userId: state.self.userId,
    serverUrl: state.serverUrl,
    serverId: apiClient.accountSession?.serverId,
    epoch: _connectionEpoch,
  );

  SharedGoalAvailability get goalAvailability {
    if (_disposed) return SharedGoalAvailability.disconnected;
    if (!state.isOnline) {
      return storage.load().isOnline
          ? SharedGoalAvailability.disconnected
          : SharedGoalAvailability.demo;
    }
    if (!state.secureAccount) return SharedGoalAvailability.secureRequired;
    if (state.unbindCooling) return SharedGoalAvailability.cooling;
    if (!state.isPaired) return SharedGoalAvailability.unpaired;
    return currentGoalScope == null
        ? SharedGoalAvailability.changed
        : SharedGoalAvailability.ready;
  }

  SharedGoalScope? get currentGoalScope {
    if (_disposed ||
        !state.isOnline ||
        !state.secureAccount ||
        !state.isPaired ||
        state.unbindCooling) {
      return null;
    }
    final account = apiClient.accountSession;
    final cp = state.activeCoupleId;
    if (cp == null ||
        cp <= 0 ||
        account == null ||
        account.userId != state.self.userId ||
        account.userId != apiClient.currentUserId ||
        account.baseUrl != state.serverUrl ||
        account.baseUrl != apiClient.baseUrl ||
        (apiClient.authToken?.isNotEmpty != true) ||
        state.cat.id <= 0 ||
        state.partner.userId <= 0 ||
        state.partner.userId == account.userId) {
      return null;
    }
    return (
      serverUrl: account.baseUrl,
      serverId: account.serverId,
      sessionId: account.sessionId,
      userId: account.userId,
      coupleId: cp,
      catId: state.cat.id,
      partnerId: state.partner.userId,
      connectionEpoch: _connectionEpoch,
      householdEpoch: state.householdEpoch,
    );
  }

  bool _connectionMatches(FocusRunScope scope, String? legacyToken) {
    if (_disposed ||
        focusRunScope != scope ||
        apiClient.baseUrl != scope.serverUrl) {
      return false;
    }
    if (scope.serverId != null) {
      final account = apiClient.accountSession;
      return account != null &&
          account.serverId == scope.serverId &&
          account.userId == scope.userId;
    }
    return apiClient.authToken == legacyToken;
  }

  // Match both logical owner and the live authenticated transport. A saved
  // online login that is temporarily offline is not an explicit demo login.
  bool matchesFocusRun(FocusRun run) {
    if (_disposed || run.online != state.isOnline) return false;
    if (!run.online) return !storage.load().isOnline;
    return run.userId == state.self.userId &&
        run.serverUrl == state.serverUrl &&
        run.serverId == apiClient.accountSession?.serverId &&
        apiClient.currentUserId == run.userId &&
        apiClient.baseUrl == run.serverUrl &&
        (apiClient.authToken?.isNotEmpty ?? false);
  }

  Future<String> settleLocalRecoveredRun(FocusRun run) async {
    if (!matchesFocusRun(run) || run.online) {
      throw StateError('Connection changed');
    }
    final raw = storage.loadLocalFocusWeek();
    final data = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
    // The receipt marker is written atomically with the history aggregate.
    // A crash before clearing the journal cannot add the same completion twice.
    if (data?['last_recovery_key'] == run.key) return '本次专注记录已保存';
    final earned = run.dualSync ? (run.minutes * 3) ~/ 2 : run.minutes;
    final week =
        (data == null ? FocusWeek.empty(run.endsAt) : FocusWeek.fromJson(data))
            .addLocalCompletion(
              endedAt: run.endsAt,
              minutes: run.minutes,
              coins: earned,
            )
            .rollTo(DateTime.now());
    await storage.saveLocalFocusWeek(
      jsonEncode({...week.toJson(), 'last_recovery_key': run.key}),
    );
    if (!matchesFocusRun(run)) return '本机专注记录已保存';
    return completeFocusSession(
      minutes: run.minutes,
      dualSync: run.dualSync,
      recordLocalHistory: false,
    );
  }

  static PartnerSummary _withNickname(PartnerSummary base, String nickname) {
    return PartnerSummary(
      userId: base.userId,
      nickname: nickname,
      coins: base.coins,
      todayFocusMinutes: base.todayFocusMinutes,
      todayFeedCount: base.todayFeedCount,
      isFocusingNow: base.isFocusingNow,
    );
  }

  static AppViewState _initialStateFromStorage(
    SessionStorage? storage,
    ApiClient? apiClient,
  ) {
    final demo = _initialDemoState();
    final saved = storage?.load();
    final resolvedUrl = (saved?.serverUrl != null)
        ? ApiClient.normalizeBaseUrl(saved!.serverUrl!)
        : (apiClient?.baseUrl ?? demo.serverUrl);
    final resolvedNick =
        (saved?.nickname != null && saved!.nickname!.trim().isNotEmpty)
        ? saved.nickname!.trim()
        : demo.self.nickname;
    return demo.copyWith(
      serverUrl: resolvedUrl,
      self: _withNickname(demo.self, resolvedNick),
      showWelcomeGuide: saved?.showWelcomeGuide ?? true,
      secureAccount: saved?.secureAccount ?? false,
    );
  }

  static AppViewState _initialDemoState() {
    const catalog = [
      ShopItem(
        id: 'staple_basic',
        category: 'staple',
        name: '营养猫粮',
        description: '1个番茄钟即可买1份，日常兜底刚需',
        price: 20,
        satietyDelta: 35,
        expDelta: 10,
        moodDelta: 0,
      ),
      ShopItem(
        id: 'staple_can',
        category: 'staple',
        name: '鲜肉主食罐头',
        description: '大口吃肉，迅速补饱腹感',
        price: 45,
        satietyDelta: 60,
        expDelta: 25,
        moodDelta: 5,
      ),
      ShopItem(
        id: 'snack_fish',
        category: 'snack',
        name: '冻干小鱼干',
        description: '香脆加餐，经验心情双丰收',
        price: 50,
        satietyDelta: 20,
        expDelta: 35,
        moodDelta: 15,
      ),
      ShopItem(
        id: 'snack_strip',
        category: 'snack',
        name: '诱猫条',
        description: '触发开心撒娇动画与高额经验',
        price: 80,
        satietyDelta: 15,
        expDelta: 50,
        moodDelta: 25,
      ),
      ShopItem(
        id: 'toy_feather',
        category: 'toy',
        name: '羽毛逗猫棒',
        description: '摆在小屋里陪猫玩耍解闷',
        price: 120,
        satietyDelta: 0,
        expDelta: 0,
        moodDelta: 10,
      ),
      ShopItem(
        id: 'decor_sunflower_bed',
        category: 'decor',
        name: '太阳花猫窝',
        description: '软乎乎的暖桃色花瓣猫窝',
        price: 200,
        satietyDelta: 0,
        expDelta: 0,
        moodDelta: 0,
      ),
      ShopItem(
        id: 'decor_window',
        category: 'decor',
        name: '晴天落地窗',
        description: '让小屋清晨充满斜阳窗光',
        price: 500,
        satietyDelta: 0,
        expDelta: 0,
        moodDelta: 0,
      ),
      ShopItem(
        id: 'decor_starry_wall',
        category: 'decor',
        name: '星空壁纸',
        description: '夜晚陪读时亮起温柔星点',
        price: 900,
        satietyDelta: 0,
        expDelta: 0,
        moodDelta: 0,
      ),
    ];

    return AppViewState(
      cat: const CatState(
        id: 1,
        name: '团子',
        breed: 'orange',
        stage: 1,
        level: 3,
        exp: 42,
        nextLevelExp: 90,
        satiety: 72,
        mood: 84,
        visualStatus: 'energetic',
      ),
      self: const PartnerSummary(
        userId: 1,
        nickname: '小橘同学',
        coins: 125,
        todayFocusMinutes: 25,
        todayFeedCount: 1,
        isFocusingNow: false,
      ),
      partner: const PartnerSummary(
        userId: 2,
        nickname: '阿丸',
        coins: 95,
        todayFocusMinutes: 50,
        todayFeedCount: 2,
        isFocusingNow: true,
      ),
      shopCatalog: catalog,
      inventory: const [
        InventoryItem(
          itemId: 'staple_basic',
          itemName: '营养猫粮',
          category: 'staple',
          quantity: 3,
          isEquipped: false,
        ),
        InventoryItem(
          itemId: 'snack_fish',
          itemName: '冻干小鱼干',
          category: 'snack',
          quantity: 1,
          isEquipped: false,
        ),
        InventoryItem(
          itemId: 'decor_sunflower_bed',
          itemName: '太阳花猫窝',
          category: 'decor',
          quantity: 1,
          isEquipped: true,
          purchasedByName: '阿丸',
        ),
      ],
      feedLogs: const [
        FeedingLogEntry(
          fedByName: '阿丸',
          itemName: '营养猫粮',
          note: '刚留了一碗小鱼干，加油！',
          timeLabel: '14:20',
        ),
      ],
      inviteCode: 'MEOW01',
      isPaired: true,
      lightingMode: DateTime.now().hour >= 19 || DateTime.now().hour < 6
          ? RoomLightingMode.night
          : RoomLightingMode.day,
      daysTogether: 12,
      totalDualSyncs: 7,
    );
  }

  void toggleLighting() {
    state = state.copyWith(
      lightingMode: state.lightingMode == RoomLightingMode.day
          ? RoomLightingMode.night
          : RoomLightingMode.day,
    );
  }

  void clearRealtimeNotice() {
    state = state.copyWith(clearRealtimeNotice: true);
  }

  void dismissWelcomeGuide() {
    state = state.copyWith(showWelcomeGuide: false);
    unawaited(storage.setShowWelcomeGuide(false));
  }

  PartnerSummary _enterOnlineUser(
    Map<String, dynamic> userMap, {
    required String fallbackNickname,
  }) {
    final uid = (userMap['id'] as num).toInt();
    apiClient.currentUserId = uid;

    final self = PartnerSummary(
      userId: uid,
      nickname: userMap['nickname'] as String? ?? fallbackNickname,
      coins: (userMap['coins'] as num?)?.toInt() ?? 0,
      todayFocusMinutes: (userMap['daily_focus_minutes'] as num?)?.toInt() ?? 0,
      todayFeedCount: (userMap['daily_feed_count'] as num?)?.toInt() ?? 0,
      isFocusingNow: false,
    );

    state = state.copyWith(
      isOnline: true,
      serverUrl: apiClient.baseUrl,
      cat: emptyCat,
      self: self,
      inventory: const [],
      feedLogs: const [],
      isPaired: false,
      unbindCooling: false,
      inviteCode: '',
      partner: const PartnerSummary(
        userId: 0,
        nickname: '等待搭档加入',
        coins: 0,
        todayFocusMinutes: 0,
        todayFeedCount: 0,
        isFocusingNow: false,
      ),
      clearActiveFocusSession: true,
      clearRealtimeNotice: true,
    );
    return self;
  }

  Future<void> restoreSession() async {
    final saved = storage.load();
    if (saved.secureAccount) {
      await _restoreSecureAccount(saved);
      return;
    }
    final savedUrl = saved.serverUrl;
    final savedNick = saved.nickname?.trim() ?? '';
    if (!saved.isOnline || savedUrl == null || savedNick.isEmpty) return;

    final epoch = ++_connectionEpoch;
    apiClient.updateBaseUrl(savedUrl);
    apiClient.authToken = saved.authToken;
    apiClient.currentUserId = saved.userId;

    try {
      Map<String, dynamic> userRes;
      if (saved.authToken != null && saved.authToken!.isNotEmpty) {
        try {
          userRes = await apiClient.fetchMe();
        } on DioException catch (e) {
          if (e.response?.statusCode == 401) {
            userRes = await apiClient.login(savedNick);
            final refreshedToken = userRes['token'] as String?;
            if (refreshedToken != null && refreshedToken.isNotEmpty) {
              apiClient.authToken = refreshedToken;
            }
          } else {
            rethrow;
          }
        }
      } else {
        userRes = await apiClient.login(savedNick);
        final refreshedToken = userRes['token'] as String?;
        if (refreshedToken != null && refreshedToken.isNotEmpty) {
          apiClient.authToken = refreshedToken;
        }
      }

      if (_disposed || epoch != _connectionEpoch) return;
      final userMap = userRes['user'] as Map<String, dynamic>?;
      if (userMap == null) return;

      final self = _enterOnlineUser(userMap, fallbackNickname: savedNick);
      await storage.saveConnection(
        serverUrl: apiClient.baseUrl,
        nickname: self.nickname,
        authToken: apiClient.authToken,
        userId: self.userId,
        isOnline: true,
      );
      if (_disposed || epoch != _connectionEpoch) return;

      final synced = await syncFromServer();
      if (_disposed || epoch != _connectionEpoch) return;
      if (synced) {
        _startRealtimeStream();
      }
    } catch (_) {
      if (_disposed || epoch != _connectionEpoch) return;
      // Keep saved serverUrl/token on disk so temporary offline launches can reconnect later.
      apiClient.currentUserId = null;
      apiClient.authToken = null;
      state = state.copyWith(
        isOnline: false,
        serverUrl: apiClient.baseUrl,
        lastRealtimeNotice: '暂时连不上后端，已保留服务器地址，可点「配对设置」重连',
      );
    }
  }

  Future<String> connectAndLogin({
    required String serverUrl,
    required String nickname,
  }) async {
    if (storage.load().secureAccount ||
        state.secureAccount ||
        apiClient.accountSession != null) {
      return '此设备已经选择安全账号，请使用 HTTPS 安全登录。';
    }
    final trimmedNick = nickname.trim();
    if (trimmedNick.isEmpty) {
      return '请输入昵称后再连接';
    }
    final epoch = ++_connectionEpoch;
    apiClient.updateBaseUrl(serverUrl);
    final ok = await apiClient.pingHealth();
    if (_disposed || epoch != _connectionEpoch) {
      return '连接请求已被更新操作替代';
    }
    if (!ok) {
      return '无法连通后端 ${apiClient.baseUrl}，请检查服务是否启动';
    }

    try {
      final res = await apiClient.login(trimmedNick);
      if (_disposed || epoch != _connectionEpoch) {
        return '连接请求已被更新操作替代';
      }
      final userMap = res['user'] as Map<String, dynamic>?;
      if (userMap == null) {
        return '登录响应格式异常';
      }
      apiClient.authToken = res['token'] as String?;
      final self = _enterOnlineUser(userMap, fallbackNickname: trimmedNick);
      await storage.saveConnection(
        serverUrl: apiClient.baseUrl,
        nickname: self.nickname,
        authToken: apiClient.authToken,
        userId: self.userId,
        isOnline: true,
      );
      if (_disposed || epoch != _connectionEpoch) {
        return '连接请求已被更新操作替代';
      }

      final synced = await syncFromServer();
      if (_disposed || epoch != _connectionEpoch) {
        return '连接请求已被更新操作替代';
      }
      if (synced) {
        _startRealtimeStream();
        return '已连接后端（${self.nickname} #${self.userId}）并同步小屋状态';
      }
      return '已连接后端（${self.nickname} #${self.userId}），请领养猫咪或输入配对码';
    } catch (e) {
      return ApiClient.describeError(e);
    }
  }

  /// Server identity is persisted separately from credentials. Reusing an
  /// address whose server ID changed requires explicit reconfiguration.
  Future<SecureAccountApi> _connectSecure(String raw) async {
    final normalized = secureAccountBase(raw).toString();
    final saved = storage.load();
    final expected = saved.secureAccount && saved.serverUrl == normalized
        ? saved.secureServerId
        : null;
    return secureConnector(normalized, expectedServerId: expected);
  }

  Future<AccountPasswordPolicy> passwordPolicyForServer(
    String serverUrl,
  ) async {
    final api = await _connectSecure(serverUrl);
    return api.passwordPolicy;
  }

  Future<AccountEnrollment> enrollSecureAccount({
    required String serverUrl,
    required String login,
    required String password,
    required String code,
    required bool recover,
  }) async {
    if (state.isOnline) throw const AccountFailure('session_expired');
    final api = await _connectSecure(serverUrl);
    return recover
        ? api.recover(login, password, code)
        : api.claim(login, password, code);
  }

  Future<String> connectSecureAccount({
    required String serverUrl,
    required String login,
    required String password,
  }) async {
    if (state.isOnline) return '请先退出当前连接，再登录其他账号。';
    final epoch = ++_connectionEpoch;
    try {
      final api = await _connectSecure(serverUrl);
      if (_disposed || epoch != _connectionEpoch) return '登录操作已取消';
      final session = await api.login(login, password);
      return await _enterSecureSession(api, session, epoch);
    } catch (e) {
      return e is AccountFailure ? e.message : '暂时无法安全登录，请稍后重试。';
    }
  }

  Future<void> _restoreSecureAccount(PersistedSession saved) async {
    if (!saved.isOnline || _restoringSecure) return;
    _restoringSecure = true;
    final epoch = ++_connectionEpoch;
    try {
      var session = await accountVault.read();
      if (session == null ||
          session.baseUrl != saved.serverUrl ||
          session.serverId != saved.secureServerId ||
          session.userId != saved.userId) {
        throw const AccountFailure('session_expired');
      }
      final api = await secureConnector(
        session.baseUrl,
        expectedServerId: session.serverId,
      );
      if (_disposed || epoch != _connectionEpoch) return;
      if (!session.accessExpiresAt.isAfter(
        DateTime.now().toUtc().add(const Duration(seconds: 30)),
      )) {
        session = await api.refresh(session);
      }
      await _enterSecureSession(api, session, epoch);
    } catch (e) {
      if (!_disposed && epoch == _connectionEpoch) {
        _secureOffline(e is AccountFailure ? e.message : '安全连接暂不可用，请重试。');
      }
    } finally {
      _restoringSecure = false;
    }
  }

  Future<String> _enterSecureSession(
    SecureAccountApi api,
    SecureAccountSession session,
    int epoch,
  ) async {
    final user = await api.me(session);
    if (_disposed || epoch != _connectionEpoch) return '登录操作已取消';
    final nickname = user['nickname'] as String? ?? session.login;
    // Write the non-secret mode marker first. A crash cannot fall back to legacy
    // nickname credentials; mismatched vault/marker requires manual re-login.
    await storage.saveConnection(
      serverUrl: session.baseUrl,
      nickname: nickname,
      userId: session.userId,
      isOnline: true,
      secureAccount: true,
      secureServerId: session.serverId,
    );
    if (_disposed || epoch != _connectionEpoch) return '登录操作已取消';
    await accountVault.write(session);
    if (_disposed || epoch != _connectionEpoch) return '登录操作已取消';
    _secureApi = api;
    apiClient.bindAccount(
      session,
      refresh: (current) async {
        final refreshed = await api.refresh(current);
        if (_disposed || epoch != _connectionEpoch) {
          throw const AccountFailure('different_server');
        }
        await accountVault.write(refreshed);
        if (_disposed || epoch != _connectionEpoch) {
          throw const AccountFailure('different_server');
        }
        return refreshed;
      },
      onInvalid: () {
        if (!_disposed && epoch == _connectionEpoch) {
          _secureOffline('安全会话已失效，请重新登录。');
        }
      },
    );
    final self = _enterOnlineUser(user, fallbackNickname: nickname);
    state = state.copyWith(secureAccount: true);
    final synced = await syncFromServer();
    if (_disposed || epoch != _connectionEpoch) return '登录操作已取消';
    if (synced) _startRealtimeStream();
    return '已安全登录（${self.nickname} #${self.userId}）';
  }

  void _secureOffline(String notice) {
    _connectionEpoch++;
    _sseSub?.cancel();
    _sseReconnectTimer?.cancel();
    apiClient.clearAccount();
    _secureApi = null;
    final saved = storage.load();
    state = _initialDemoState().copyWith(
      serverUrl: saved.serverUrl ?? state.serverUrl,
      secureAccount: true,
      lastRealtimeNotice: notice,
      showWelcomeGuide: state.showWelcomeGuide,
    );
    // Keep account identity and pending local work. The encrypted vault is
    // retained on temporary failures; only explicit logout clears it.
  }

  Future<AccountEnrollment> changeSecurePassword(
    String oldPassword,
    String newPassword,
  ) async {
    final session = apiClient.accountSession;
    final api = _secureApi;
    if (session == null || api == null) {
      throw const AccountFailure('session_expired');
    }
    final epoch = _connectionEpoch;
    final enrollment = await api.changePassword(
      session,
      oldPassword,
      newPassword,
    );
    if (!_disposed && epoch == _connectionEpoch) {
      _clearWidgetEvidence();
      String notice = '密码已更新，请重新安全登录。';
      try {
        await accountVault.clear();
        await storage.setOfflineDemo();
      } catch (_) {
        notice = '密码已更新，但本机凭据未能完整清除。请重新登录。';
      }
      if (!_disposed && epoch == _connectionEpoch) _secureOffline(notice);
    }
    // Always show the newly generated recovery code even if local cleanup failed.
    return enrollment;
  }

  Future<String> signOutSecureAccount() async {
    final session = apiClient.accountSession;
    final api = _secureApi;
    final epoch = ++_connectionEpoch;
    _clearWidgetEvidence();
    _sseSub?.cancel();
    _sseReconnectTimer?.cancel();
    apiClient.clearAccount();
    _secureApi = null;
    bool revoked = false;
    if (session != null && api != null) {
      try {
        final valid =
            session.accessExpiresAt.isAfter(
              DateTime.now().toUtc().add(const Duration(seconds: 5)),
            )
            ? session
            : await api.refresh(session);
        await api.logout(valid);
        revoked = true;
      } catch (_) {}
    }
    if (_disposed || epoch != _connectionEpoch) return '退出操作已取消';
    try {
      await accountVault.clear();
      await storage.setOfflineDemo();
    } catch (_) {
      if (!_disposed && epoch == _connectionEpoch) {
        _secureOffline('本机登录凭据未能清除，请重试。');
      }
      return '本机登录凭据未能清除，请重试。';
    }
    if (!_disposed && epoch == _connectionEpoch) {
      _secureOffline(revoked ? '已退出账号，当前为本地演示。' : '已清除本机登录；服务端会话未确认撤销。');
    }
    return revoked ? '已退出安全账号' : '已清除本机登录，未确认服务端退出。';
  }

  Future<bool> syncFromServer() async {
    if (!state.isOnline || apiClient.currentUserId == null) return false;
    final scope = focusRunScope;
    final token = apiClient.authToken;
    final widgetGeneration = ++_widgetSyncGeneration;
    final widgetAllowed = _widgetUnbindsInFlight == 0;
    bool current() => _connectionMatches(scope, token);
    try {
      final results = await Future.wait([
        apiClient.fetchDashboard(),
        apiClient.fetchShop(),
      ]);
      if (!current()) return false;
      final dash = results[0];
      final shop = results[1];
      _applyDashboardAndShop(
        dash,
        shop,
        allowWidgetEvidence:
            widgetAllowed &&
            _widgetUnbindsInFlight == 0 &&
            widgetGeneration == _widgetSyncGeneration,
      );
      // A newly verified relationship cannot inherit an older subscription's
      // nudge authority. Reconnect to capture its own evidence.
      final reminderScope = currentReminderScope;
      if (_sseSub != null &&
          reminderScope != null &&
          reminderScope != _streamReminderScope) {
        _startRealtimeStream();
      }
      return true;
    } catch (e) {
      if (current() && widgetGeneration == _widgetSyncGeneration) {
        _clearWidgetEvidence();
      }
      if (current() && ApiClient.isNotPairedError(e)) {
        state = state.copyWith(clearActiveCouple: true);
        await _resetToUnpairedFromServer(current);
      }
      return false;
    }
  }

  Future<void> _resetToUnpairedFromServer(bool Function() current) async {
    try {
      final results = await Future.wait([
        apiClient.fetchMe(),
        apiClient.fetchShop(),
      ]);
      if (!current()) return;
      final userMap = results[0]['user'] as Map<String, dynamic>?;
      final shop = results[1];
      final itemsRaw = (shop['items'] as List?) ?? const [];
      final catalog = itemsRaw
          .whereType<Map<String, dynamic>>()
          .map(ShopItem.fromJson)
          .toList();
      final nextSelf = userMap != null
          ? PartnerSummary(
              userId: (userMap['id'] as num).toInt(),
              nickname: userMap['nickname'] as String? ?? state.self.nickname,
              coins: (userMap['coins'] as num?)?.toInt() ?? state.self.coins,
              todayFocusMinutes:
                  (userMap['daily_focus_minutes'] as num?)?.toInt() ?? 0,
              todayFeedCount:
                  (userMap['daily_feed_count'] as num?)?.toInt() ?? 0,
              isFocusingNow: false,
            )
          : state.self;
      state = state.copyWith(
        cat: emptyCat,
        self: nextSelf,
        partner: const PartnerSummary(
          userId: 0,
          nickname: '等待搭档加入',
          coins: 0,
          todayFocusMinutes: 0,
          todayFeedCount: 0,
          isFocusingNow: false,
        ),
        shopCatalog: catalog.isNotEmpty ? catalog : state.shopCatalog,
        inventory: const [],
        feedLogs: const [],
        inviteCode: '',
        isPaired: false,
        unbindCooling: false,
      );
    } catch (_) {
      if (!current()) return;
      state = state.copyWith(
        cat: emptyCat,
        inventory: const [],
        feedLogs: const [],
        inviteCode: '',
        isPaired: false,
        unbindCooling: false,
      );
    }
  }

  void _applyDashboardAndShop(
    Map<String, dynamic> dash,
    Map<String, dynamic> shop, {
    required bool allowWidgetEvidence,
  }) {
    final coupleMap = dash['couple'] as Map<String, dynamic>?;
    final catMap = dash['cat'] as Map<String, dynamic>?;
    final selfMap = dash['self'] as Map<String, dynamic>?;
    final partnerMap = dash['partner'] as Map<String, dynamic>?;
    final recentRaw = (dash['recent_feeds'] as List?) ?? const [];
    final itemsRaw = (shop['items'] as List?) ?? const [];
    final invRaw = (shop['inventory'] as List?) ?? const [];

    final catalog = itemsRaw
        .whereType<Map<String, dynamic>>()
        .map(ShopItem.fromJson)
        .toList();
    final inventory = invRaw
        .whereType<Map<String, dynamic>>()
        .map(InventoryItem.fromJson)
        .toList();
    final feedLogs = recentRaw
        .whereType<Map<String, dynamic>>()
        .map(FeedingLogEntry.fromJson)
        .toList();

    final coupleStatus = coupleMap?['status'] as String? ?? 'pending';
    // Bind the new shared goal to a verified relationship, not merely the
    // cat ID or a seeded/fallback dashboard. Old/incomplete responses cannot
    // authorize a shared goal command.
    final cid = coupleMap?['id'];
    final a = coupleMap?['user_a_id'];
    final b = coupleMap?['user_b_id'];
    final uid = selfMap?['user_id'];
    final pid = partnerMap?['user_id'];
    final catId = catMap?['id'];
    final verifiedCouple =
        coupleStatus == 'active' &&
        cid is int &&
        cid > 0 &&
        catId is int &&
        catId > 0 &&
        catMap?['couple_id'] == cid &&
        uid is int &&
        uid == state.self.userId &&
        uid == apiClient.currentUserId &&
        pid is int &&
        pid > 0 &&
        pid != uid &&
        ((a == uid && b == pid) || (b == uid && a == pid));
    final account = apiClient.accountSession;
    final widgetEvidence =
        allowWidgetEvidence &&
            verifiedCouple &&
            state.secureAccount &&
            account != null &&
            account.userId == uid &&
            account.baseUrl == state.serverUrl &&
            account.baseUrl == apiClient.baseUrl &&
            apiClient.authToken?.isNotEmpty == true &&
            catMap != null
        ? WidgetCatEvidence.fromVerifiedDashboard(
            catMap,
            DateTime.now().toUtc(),
          )
        : null;
    List<CatSurprise>? catSurprises;
    if (allowWidgetEvidence && verifiedCouple) {
      try {
        catSurprises = CatSurprise.parse(dash['cat_surprises']);
      } on FormatException {
        // An optional malformed feature must not break focus or shop sync.
      }
    }
    state = state.copyWith(
      catSurprises: catSurprises,
      clearCatSurprises: catSurprises == null,
      activeCoupleId: verifiedCouple ? cid : null,
      clearActiveCouple: !verifiedCouple,
      widgetCatEvidence: widgetEvidence,
      clearWidgetCat: widgetEvidence == null,
      cat: catMap != null ? CatState.fromJson(catMap) : state.cat,
      self: selfMap != null ? PartnerSummary.fromJson(selfMap) : state.self,
      partner: partnerMap != null
          ? PartnerSummary.fromJson(partnerMap)
          : const PartnerSummary(
              userId: 0,
              nickname: '等待搭档加入',
              coins: 0,
              todayFocusMinutes: 0,
              todayFeedCount: 0,
              isFocusingNow: false,
            ),
      shopCatalog: catalog.isNotEmpty ? catalog : state.shopCatalog,
      inventory: inventory,
      feedLogs: feedLogs,
      inviteCode: coupleMap?['invite_code'] as String? ?? state.inviteCode,
      isPaired: coupleStatus == 'active' || coupleStatus == 'cooling',
      unbindCooling: coupleStatus == 'cooling',
      daysTogether:
          (dash['days_together'] as num?)?.toInt() ?? state.daysTogether,
      totalDualSyncs:
          (dash['total_dual_syncs'] as num?)?.toInt() ?? state.totalDualSyncs,
    );
  }

  void _startRealtimeStream() {
    final generation = ++_realtimeGeneration;
    _sseSub?.cancel();
    _sseReconnectTimer?.cancel();
    if (_disposed || !state.isOnline || apiClient.currentUserId == null) return;

    final scope = focusRunScope;
    final token = apiClient.authToken;
    final reminderScope = currentReminderScope;
    _streamReminderScope = reminderScope;
    _sseSub = apiClient.connectRealtimeStream().listen(
      (event) async {
        if (generation != _realtimeGeneration ||
            !_connectionMatches(scope, token)) {
          return;
        }
        switch (event.type) {
          case 'couple_paired':
            state = state.copyWith(lastRealtimeNotice: '搭档已通过邀请码加入你们的小屋！');
            await syncFromServer();
            break;
          case 'cat_fed':
            state = state.copyWith(lastRealtimeNotice: '猫猫刚被投喂啦，快看看黑板便签');
            await syncFromServer();
            break;
          case 'room_inventory_changed':
            // Refresh the authoritative shared inventory, without interrupting
            // the partner with a banner or notification.
            await syncFromServer();
            break;
          case 'cat_nudge':
            final nudge = parseCompanionNudge(
              type: event.type,
              envelope: event.data,
              subscriptionScope: reminderScope,
              currentScope: currentReminderScope,
              now: DateTime.now(),
            );
            if (nudge != null) _companionNudges.add(nudge);
            state = state.copyWith(lastRealtimeNotice: 'TA 轻轻戳了戳你，喊你一起专注喂猫');
            break;
          case 'partner_focus_started':
            state = state.copyWith(
              lastRealtimeNotice: 'TA 正在专注中，现在一起开始可享 1.5 倍金币',
            );
            await syncFromServer();
            break;
          case 'partner_focus_aborted':
            await syncFromServer();
            break;
          case 'partner_focus_finished':
            state = state.copyWith(lastRealtimeNotice: 'TA 刚刚完成了一轮专注');
            await syncFromServer();
            break;
          case 'couple_unbind_updated':
            _clearWidgetEvidence();
            state = state.copyWith(
              clearActiveCouple: true,
              lastRealtimeNotice: '解绑冷静期状态已更新',
            );
            await syncFromServer();
            break;
          case 'couple_archived':
            _clearWidgetEvidence();
            state = state.copyWith(
              clearActiveCouple: true,
              lastRealtimeNotice: '共同领养已解除，个人数据已保留',
            );
            await syncFromServer();
            break;
        }
      },
      onError: (_) {
        if (generation == _realtimeGeneration && scope == focusRunScope) {
          _scheduleSseReconnect();
        }
      },
      onDone: () {
        if (generation == _realtimeGeneration && scope == focusRunScope) {
          _scheduleSseReconnect();
        }
      },
      cancelOnError: true,
    );
  }

  void _scheduleSseReconnect() {
    if (_disposed || !state.isOnline) return;
    _sseReconnectTimer?.cancel();
    _sseReconnectTimer = Timer(
      const Duration(seconds: 4),
      _startRealtimeStream,
    );
  }

  void disconnectToDemo() {
    if (state.secureAccount || apiClient.accountSession != null) {
      unawaited(signOutSecureAccount());
      return;
    }
    _connectionEpoch++;
    _sseSub?.cancel();
    _sseReconnectTimer?.cancel();
    apiClient.clearAccount();
    unawaited(storage.setOfflineDemo());
    final demo = _initialDemoState();
    final saved = storage.load();
    final preservedUrl = saved.serverUrl != null
        ? ApiClient.normalizeBaseUrl(saved.serverUrl!)
        : apiClient.baseUrl;
    final preservedNick =
        (saved.nickname != null && saved.nickname!.trim().isNotEmpty)
        ? saved.nickname!.trim()
        : demo.self.nickname;
    state = demo.copyWith(
      serverUrl: preservedUrl,
      self: _withNickname(demo.self, preservedNick),
      showWelcomeGuide: state.showWelcomeGuide,
    );
  }

  Future<String> petCat() async {
    if (state.isOnline) {
      if (_petInFlight) {
        return '';
      }
      _petInFlight = true;
      try {
        final res = await apiClient.petCat();
        final catMap = res['cat'] as Map<String, dynamic>?;
        final moodAdded = (res['mood_added'] as num?)?.toInt() ?? 0;
        if (catMap != null) {
          state = state.copyWith(cat: CatState.fromJson(catMap));
        }
        return moodAdded > 0 ? '摸摸头成功，心情 +$moodAdded' : '今天已经摸过3次啦，猫猫舒服得直呼噜';
      } catch (e) {
        return ApiClient.describeError(e);
      } finally {
        _petInFlight = false;
      }
    }

    if (state.petCountToday >= 3) {
      return '今天已经摸过3次啦，猫猫舒服得直呼噜';
    }
    final nextMood = (state.cat.mood + 3).clamp(0, 100);
    state = state.copyWith(
      cat: state.cat.copyWith(mood: nextMood),
      petCountToday: state.petCountToday + 1,
    );
    return '摸摸头成功，心情 +3';
  }

  String _actionJournalKey(FocusRunScope scope) => base64Url.encode(
    utf8.encode(jsonEncode([scope.serverUrl, scope.serverId, scope.userId])),
  );

  bool get hasPendingSharedAction =>
      state.isOnline &&
      storage.loadAction(_actionJournalKey(focusRunScope)) != null;

  /// One pending intention per authenticated server/account, separate from
  /// the focus journal and local demo. Never apply a retry to a different cat.
  Future<String> _performSharedAction(
    String action,
    String itemId, {
    String note = '',
    bool confirmOnly = false,
  }) async {
    if (_actionInFlight) return '上一笔操作正在确认，请稍候。';
    final scope = focusRunScope;
    final token = apiClient.authToken;
    bool current() =>
        _connectionMatches(scope, token) &&
        apiClient.currentUserId == scope.userId;
    if (!current() || token == null || (!confirmOnly && state.cat.id <= 0)) {
      return '请先恢复连接并领养猫咪。';
    }
    final journalKey = _actionJournalKey(scope);
    final desired = <String, dynamic>{
      'action': action,
      'cat_id': state.cat.id,
      'item_id': itemId,
      'note': note,
      'quantity': action == 'buy' ? 1 : 0,
    };
    _actionInFlight = true;
    try {
      final raw = storage.loadAction(journalKey);
      final pending = raw == null
          ? null
          : jsonDecode(raw) as Map<String, dynamic>;
      if (confirmOnly && pending == null) return '没有待确认的操作。';
      final body = pending == null
          ? <String, dynamic>{...desired, 'request_id': FocusRun.newKey()}
          : Map<String, dynamic>.from(pending['body'] as Map);
      final id = body['request_id'] as String;
      final same = desired.entries.every((e) => body[e.key] == e.value);
      if (pending != null && pending['legacy'] == true) {
        if (!await syncFromServer() || !current()) {
          return '旧服务的上一笔操作结果未知，暂不重复提交。';
        }
        await storage.saveAction(journalKey, null);
        return '旧服务无法确认上一笔操作是否成功；已刷新背包和金币，请核对后再点击。';
      }
      if (pending == null) {
        await storage.saveAction(
          journalKey,
          jsonEncode({'body': body, 'legacy': false}),
        );
      }
      if (!current()) return '连接已切换，上一笔操作已保留。';
      Map<String, dynamic>? receipt;
      if (pending != null) {
        try {
          receipt = await apiClient.fetchActionReceipt(id);
        } on DioException catch (e) {
          if (e.response?.statusCode != 404 ||
              e.response?.data is! Map ||
              (e.response?.data as Map)['error'] != 'not found') {
            rethrow;
          }
          if (!same && !confirmOnly) {
            return '上一笔尚未确认，请先点击「确认或重试上一笔」。';
          }
        }
      }
      if (!current()) return '连接已切换，上一笔操作已保留。';
      if (receipt == null) {
        try {
          receipt = await apiClient.applyRecoverableAction(body);
        } catch (e) {
          // Only explicit HTTP route absence on the first attempt permits one
          // legacy write. Never fall back after an uncertain modern attempt.
          if (pending != null ||
              !ApiClient.isUnsupportedFocusRecovery(e) ||
              !current()) {
            rethrow;
          }
          await storage.saveAction(
            journalKey,
            jsonEncode({'body': body, 'legacy': true}),
          );
          if (!current() || state.cat.id != body['cat_id']) {
            return '连接或猫咪已变化，未重新提交。';
          }
          final legacy = action == 'feed'
              ? await apiClient.feedCat(itemId, note)
              : await apiClient.buyShopItem(itemId);
          if (!current()) return '连接已切换，旧服务结果待核对。';
          final synced = await syncFromServer();
          if (!current()) return '连接已切换，旧服务结果待核对。';
          if (!synced) return '旧服务已响应，请联网核对背包和金币。';
          await storage.saveAction(journalKey, null);
          return action == 'feed'
              ? (legacy['message'] as String? ?? '投喂成功')
              : '购买成功';
        }
      }
      final outcome = receipt['outcome'];
      if (receipt['request_id'] != id ||
          outcome is! String ||
          !const {
            'applied',
            'cat_changed',
            'invalid_item',
            'insufficient_coins',
            'insufficient_item',
            'cat_full',
            'already_owned',
          }.contains(outcome)) {
        return '服务返回的操作结果无法确认，请稍后再试。';
      }
      if (!current()) return '连接已切换，上一笔操作已保留。';
      final synced = await syncFromServer();
      if (!current()) return '连接已切换，上一笔操作已保留。';
      final label = body['action'] == 'feed' ? '投喂' : '购买';
      final exp = receipt['actual_exp'] as int? ?? 0;
      final message = switch (outcome) {
        'applied' => exp > 0 ? '$label成功！经验 +$exp' : '$label成功',
        'cat_changed' => '原猫咪或共养关系已变化，未执行',
        'invalid_item' => '物品不存在或不可用',
        'insufficient_coins' => '金币不够，先专注赚点吧',
        'insufficient_item' => '共享背包没有这份食物',
        'cat_full' => '猫猫已经吃饱啦，食物未扣除',
        'already_owned' => '这项小屋物品已经拥有啦',
        _ => '操作结果未知',
      };
      if (!synced) return '$message；背包尚未刷新，暂不重复提交。';
      await storage.saveAction(journalKey, null);
      return pending == null ? message : '上一笔已确认：$message。本次未额外提交。';
    } catch (_) {
      return '这笔操作的结果暂未确认，联网后点击「确认或重试上一笔」；不会自动重复扣除。';
    } finally {
      _actionInFlight = false;
      if (current()) state = state.copyWith();
    }
  }

  Future<String> confirmPendingSharedAction() async {
    if (!state.isOnline) return '请先恢复连接。';
    return _performSharedAction('', '', confirmOnly: true);
  }

  Future<String> feedCat(String itemId, String note) async {
    if (state.isOnline) {
      return _performSharedAction(
        'feed',
        itemId,
        note: String.fromCharCodes(note.trim().runes.take(20)),
      );
    }
    if (storage.load().isOnline) return '连接尚未恢复，请稍后再试。';

    if (state.cat.satiety >= 100) {
      return '猫猫已经吃饱啦，食物退回共享背包';
    }
    final invIdx = state.inventory.indexWhere((e) => e.itemId == itemId);
    if (invIdx < 0 || state.inventory[invIdx].quantity <= 0) {
      return '背包里没有这份食物了，先去商店买点吧';
    }
    final shopItem = state.shopCatalog.firstWhere((e) => e.id == itemId);
    final updatedInv = [...state.inventory];
    updatedInv[invIdx] = updatedInv[invIdx].copyWith(
      quantity: updatedInv[invIdx].quantity - 1,
    );

    final expBonus = state.cat.mood >= 80
        ? (shopItem.expDelta * 12) ~/ 10
        : shopItem.expDelta;
    var level = state.cat.level;
    var exp = state.cat.exp + expBonus;
    while (exp >= level * 30) {
      exp -= level * 30;
      level++;
    }
    final stage = level >= 31
        ? 4
        : level >= 16
        ? 3
        : level >= 6
        ? 2
        : 1;
    final nextSatiety = (state.cat.satiety + shopItem.satietyDelta).clamp(
      0,
      100,
    );
    final nextMood = (state.cat.mood + shopItem.moodDelta).clamp(0, 100);
    final visualStatus = nextSatiety <= 0
        ? 'hiding_box'
        : nextSatiety <= 20
        ? 'hungry_alert'
        : nextSatiety < 60
        ? 'peckish'
        : 'energetic';

    final now = DateTime.now();
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final trimmed = note.trim().isEmpty ? '乖乖吃饭长高高' : note.trim();

    state = state.copyWith(
      cat: state.cat.copyWith(
        level: level,
        stage: stage,
        exp: exp,
        nextLevelExp: level * 30,
        satiety: nextSatiety,
        mood: nextMood,
        visualStatus: visualStatus,
      ),
      self: state.self.copyWith(todayFeedCount: state.self.todayFeedCount + 1),
      inventory: updatedInv,
      feedLogs: [
        FeedingLogEntry(
          fedByName: state.self.nickname,
          itemName: shopItem.name,
          note: trimmed,
          timeLabel: timeStr,
        ),
        ...state.feedLogs,
      ],
    );
    return '投喂${shopItem.name}成功！经验 +$expBonus';
  }

  Future<String> buyItem(String itemId) async {
    if (state.isOnline) {
      return _performSharedAction('buy', itemId);
    }
    if (storage.load().isOnline) return '连接尚未恢复，请稍后再试。';

    final item = state.shopCatalog.firstWhere((e) => e.id == itemId);
    final updatedInv = [...state.inventory];
    final idx = updatedInv.indexWhere((e) => e.itemId == itemId);
    final unique = item.category == 'decor' || item.category == 'toy';
    if (unique && idx >= 0 && updatedInv[idx].quantity > 0) {
      return '这项小屋物品已经拥有了';
    }
    if (state.self.coins < item.price) {
      return '金币不够，先专注一个番茄钟赚点吧';
    }
    if (idx >= 0) {
      updatedInv[idx] = updatedInv[idx].copyWith(
        quantity: updatedInv[idx].quantity + 1,
        isEquipped: unique ? true : null,
      );
    } else {
      updatedInv.add(
        InventoryItem(
          itemId: item.id,
          itemName: item.name,
          category: item.category,
          quantity: 1,
          isEquipped: item.category == 'decor' || item.category == 'toy',
          purchasedByName: state.self.nickname,
        ),
      );
    }
    state = state.copyWith(
      self: state.self.copyWith(coins: state.self.coins - item.price),
      inventory: updatedInv,
    );
    return '已购买 ${item.name}';
  }

  bool _decorEquipInFlight = false;

  Future<String?> toggleEquipDecor(String itemId) =>
      setDecorEquipped(itemId, !state.isDecorEquipped(itemId));

  /// Placement is an absolute, free operation, not a repeatable purchase.
  /// Never apply an old response to a changed login or shared room.
  Future<String?> setDecorEquipped(String itemId, bool equipped) async {
    if (_decorEquipInFlight) return '上一次装扮正在同步，请稍候。';
    final owned = state.inventory.any(
      (e) => e.itemId == itemId &&
          e.quantity > 0 &&
          (e.category == 'decor' || e.category == 'toy'),
    );
    if (!owned) return '小屋还没有这件装扮。';
    if (state.isOnline) {
      final scope = focusRunScope;
      final token = apiClient.authToken;
      final roomEpoch = state.householdEpoch;
      final catId = state.cat.id;
      bool current() => _connectionMatches(scope, token) &&
          state.householdEpoch == roomEpoch && state.cat.id == catId;
      _decorEquipInFlight = true;
      try {
        if (!current()) return '连接已变化，请重新打开小屋。';
        await apiClient.equipDecor(itemId, equipped);
        if (!current()) return '小屋已变化，请重新确认。';
        if (!await syncFromServer()) return '未能刷新小屋，请联网后确认。';
        if (!current()) return '小屋已变化，请重新确认。';
        if (state.isDecorEquipped(itemId) != equipped) {
          return '装扮状态已变化，请查看小屋。';
        }
        return null;
      } catch (e) {
        // The server may have changed placement before its response was lost.
        // Refresh first rather than suggesting that an opposite toggle worked.
        if (current() && await syncFromServer() && current() &&
            state.isDecorEquipped(itemId) == equipped) {
          return null;
        }
        return current()
            ? '装扮暂未确认，请联网后查看小屋。'
            : '小屋已变化，请重新确认。';
      } finally {
        _decorEquipInFlight = false;
      }
    }
    if (storage.load().isOnline) return '连接尚未恢复，请稍后再试。';

    state = state.copyWith(
      inventory: state.inventory.map(
        (e) => e.itemId == itemId
            ? e.copyWith(isEquipped: equipped)
            : e,
      ).toList(),
    );
    return null;
  }

  Future<String?> startFocusOnServer({
    required String tag,
    required int targetMinutes,
  }) async {
    if (targetMinutes < minFocusMinutes || targetMinutes > maxFocusMinutes) {
      return '专注时长须在 10 到 120 分钟之间';
    }
    if (!state.isOnline) return null;
    final scope = focusRunScope;
    try {
      final res = await apiClient.startFocus(
        tag: tag,
        mode: 'countdown',
        targetMinutes: targetMinutes,
      );
      if (_disposed || focusRunScope != scope) {
        return '连接已变更，未启动本次计时';
      }
      final sess = res['session'] as Map<String, dynamic>?;
      final sid = (sess?['id'] as num?)?.toInt();
      if (sid == null || sid <= 0) return '后端未返回有效专注记录';
      state = state.copyWith(activeFocusSessionId: sid);
      return null;
    } catch (e) {
      return ApiClient.describeError(e);
    }
  }

  Future<void> abortFocusOnServer() async {
    final sid = state.activeFocusSessionId;
    if (!state.isOnline || sid == null) return;
    final scope = focusRunScope;
    try {
      await apiClient.abortFocus(sid);
    } catch (_) {
      // Ignore abort network error on client teardown
    } finally {
      if (!_disposed &&
          focusRunScope == scope &&
          state.activeFocusSessionId == sid) {
        state = state.copyWith(clearActiveFocusSession: true);
      }
    }
  }

  /// Fresh, read-only view of the current shared household. No durable
  /// cache, partner history, state mutation, or fallback to seeded demo data.
  Future<GrowthMemories> fetchGrowthMemories() async {
    if (!state.isOnline) {
      return GrowthMemories.unavailable(
        storage.load().isOnline
            ? GrowthAvailability.disconnected
            : GrowthAvailability.demo,
      );
    }
    if (state.unbindCooling || _widgetUnbindsInFlight != 0) {
      return const GrowthMemories.unavailable(GrowthAvailability.cooling);
    }
    if (!state.isPaired || state.cat.id <= 0 || state.partner.userId <= 0) {
      return const GrowthMemories.unavailable(GrowthAvailability.unpaired);
    }
    final scope = focusRunScope;
    final token = apiClient.authToken;
    final catId = state.cat.id;
    final partnerId = state.partner.userId;
    bool current() =>
        _connectionMatches(scope, token) &&
        apiClient.currentUserId == scope.userId &&
        state.isPaired &&
        !state.unbindCooling &&
        _widgetUnbindsInFlight == 0 &&
        state.cat.id == catId &&
        state.partner.userId == partnerId;
    if (token == null || token.isEmpty || !current()) {
      return const GrowthMemories.unavailable(GrowthAvailability.disconnected);
    }
    try {
      final dashboard = await apiClient.fetchDashboard();
      if (!current()) {
        return const GrowthMemories.unavailable(GrowthAvailability.changed);
      }
      return GrowthMemories.fromDashboard(
        dashboard,
        userId: scope.userId,
        expectedPartnerId: partnerId,
        expectedCatId: catId,
      );
    } catch (e) {
      if (!current()) {
        return const GrowthMemories.unavailable(GrowthAvailability.changed);
      }
      if (ApiClient.isNotPairedError(e)) {
        return const GrowthMemories.unavailable(GrowthAvailability.unpaired);
      }
      rethrow;
    }
  }

  FocusWeek _loadLocalFocusWeek(DateTime now) {
    final raw = storage.loadLocalFocusWeek();
    if (raw == null) return FocusWeek.empty(now);
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid local focus history');
    }
    return FocusWeek.fromJson(data).rollTo(now);
  }

  Future<FocusWeek> fetchPersonalFocusWeek() async {
    if (!state.isOnline) {
      if (storage.load().isOnline) {
        throw StateError('Online connection unavailable');
      }
      return _loadLocalFocusWeek(DateTime.now());
    }
    final scope = focusRunScope;
    final account = state.self.userId;
    final token = apiClient.authToken;
    final url = apiClient.baseUrl;
    if (token == null ||
        token.isEmpty ||
        apiClient.currentUserId != account ||
        state.serverUrl != url) {
      throw StateError('Login required');
    }
    final timezone = await reportTimezone();
    if (!_connectionMatches(scope, token)) {
      throw StateError('Connection changed');
    }
    Map<String, dynamic> response;
    try {
      response = await apiClient.fetchFocusWeek(timezone: timezone);
    } on DioException catch (e) {
      // Some Android zone aliases can be absent in the server's tzdata.
      // Only a deliberate unsupported-zone reply permits a UTC reread.
      if (timezone == 'UTC' ||
          e.response?.statusCode != 400 ||
          e.response?.data is! Map ||
          (e.response?.data as Map)['error'] !=
              'invalid input: invalid report timezone' ||
          !_connectionMatches(scope, token)) {
        rethrow;
      }
      response = await apiClient.fetchFocusWeek();
    }
    // Prevent a slow response from an old server/account being shown after
    // the user switches connection or signs out while the report is loading.
    if (!_connectionMatches(scope, token)) {
      throw StateError('Connection changed');
    }
    return FocusWeek.fromJson(response, requestedTimezone: timezone);
  }

  Future<String> completeFocusSession({
    required int minutes,
    required bool dualSync,
    bool recordLocalHistory = true,
    FocusRunScope? runScope,
  }) async {
    if (_disposed || (runScope != null && runScope != focusRunScope)) {
      return '连接已变更，本次专注未结算';
    }
    if (!recordLocalHistory && state.isOnline) {
      return '快速结算仅在本地演示模式可用';
    }
    if (minutes <= 0 || minutes > maxFocusMinutes) {
      return '本次专注时长无效';
    }
    if (state.isOnline) {
      final scope = focusRunScope;
      final sid = state.activeFocusSessionId;
      // Completion must settle the original server session. Starting a new
      // one at the end of a timer would lose the actual elapsed interval.
      if (sid == null) return '未找到原专注记录，请重新同步';
      try {
        final res = await apiClient.finishFocus(sid);
        if (_disposed || focusRunScope != scope) {
          return '原连接专注已提交，请切回原账号查看';
        }
        if (state.activeFocusSessionId == sid) {
          state = state.copyWith(clearActiveFocusSession: true);
        }
        await syncFromServer();

        final sess = res['session'] as Map<String, dynamic>?;
        final earned = (sess?['coins_earned'] as num?)?.toInt() ?? minutes;
        final drain = (sess?['satiety_drain'] as num?)?.toInt() ?? 0;
        final isDual = sess?['is_dual_sync'] as bool? ?? false;
        return isDual
            ? '双人同频完成！获得 $earned 金币（1.5倍），猫咪饱腹 -$drain'
            : '专注完成！获得 $earned 金币，猫咪饱腹 -$drain';
      } catch (e) {
        // Keep the original session id available for a legitimate retry. A
        // failed finish must never fall back to creating a new session.
        return ApiClient.describeError(e);
      }
    }

    final earned = dualSync ? (minutes * 3) ~/ 2 : minutes;
    final drain = (minutes * 12) ~/ 25;
    final nextSatiety = (state.cat.satiety - drain).clamp(0, 100);
    final visualStatus = nextSatiety <= 0
        ? 'hiding_box'
        : nextSatiety <= 20
        ? 'hungry_alert'
        : nextSatiety < 60
        ? 'peckish'
        : 'energetic';
    state = state.copyWith(
      self: state.self.copyWith(
        coins: state.self.coins + earned,
        todayFocusMinutes: state.self.todayFocusMinutes + minutes,
      ),
      cat: state.cat.copyWith(satiety: nextSatiety, visualStatus: visualStatus),
      totalDualSyncs: dualSync
          ? state.totalDualSyncs + 1
          : state.totalDualSyncs,
    );
    String? historyWarning;
    if (recordLocalHistory && minutes > 0) {
      try {
        final now = DateTime.now();
        final week = _loadLocalFocusWeek(now)
            .addLocalCompletion(endedAt: now, minutes: minutes, coins: earned);
        final prior = storage.loadLocalFocusWeek();
        final marker = prior == null
            ? null
            : (jsonDecode(prior) as Map<String, dynamic>)['last_recovery_key'];
        await storage.saveLocalFocusWeek(
          jsonEncode({
            ...week.toJson(),
            if (marker != null) 'last_recovery_key': marker,
          }),
        );
      } catch (_) {
        historyWarning = '本次奖励已到账，但本机专注记录保存失败';
      }
    }
    if (historyWarning != null) return historyWarning;
    return dualSync
        ? '双人同频完成！获得 $earned 金币（1.5倍），猫咪饱腹 -$drain'
        : '专注完成！获得 $earned 金币，猫咪饱腹 -$drain';
  }

  Future<String?> toggleVacationMode() async {
    if (state.isOnline) {
      try {
        await apiClient.toggleVacation(!state.cat.vacationActive);
        await syncFromServer();
        return null;
      } catch (e) {
        return ApiClient.describeError(e);
      }
    }
    state = state.copyWith(
      cat: state.cat.copyWith(vacationActive: !state.cat.vacationActive),
    );
    return null;
  }

  Future<String> requestUnbind() async {
    if (state.isOnline) {
      _widgetUnbindsInFlight++;
      _clearWidgetEvidence();
      try {
        final scope = focusRunScope;
        final token = apiClient.authToken;
        final res = await apiClient.requestUnbind();
        if (!_connectionMatches(scope, token)) return '连接已变化，请重新确认共养状态';
        state = state.copyWith(clearActiveCouple: true);
        final cp = res['couple'] as Map<String, dynamic>?;
        final status = cp?['status'] as String? ?? 'cooling';
        await syncFromServer();
        if (status == 'archived') {
          return '已确认解除共同领养，原猫咪已封存入纪念相册';
        }
        return '已发起解绑，进入 24 小时冷静期，期间随时可撤销';
      } catch (e) {
        return ApiClient.describeError(e);
      } finally {
        _widgetUnbindsInFlight--;
      }
    }
    state = state.copyWith(unbindCooling: true);
    return '已进入 24 小时解绑冷静期（演示模式）';
  }

  Future<String> cancelUnbind() async {
    if (state.isOnline) {
      try {
        await apiClient.cancelUnbind();
        await syncFromServer();
        return '已撤销解绑，继续一起照顾猫猫啦';
      } catch (e) {
        await syncFromServer();
        return ApiClient.describeError(e);
      }
    }
    state = state.copyWith(unbindCooling: false);
    return '已撤销解绑（演示模式）';
  }

  Future<String> nudgePartner() async {
    if (!state.isOnline) {
      return '本地演示模式下暂不支持发送远程提醒';
    }
    try {
      await apiClient.nudgePartner();
      return '已轻戳提醒 TA 来陪猫猫啦';
    } catch (e) {
      return ApiClient.describeError(e);
    }
  }

  Future<String> adoptCat(String catName, String breed) async {
    if (state.isOnline) {
      try {
        final res = await apiClient.adopt(catName, breed);
        final cp = res['couple'] as Map<String, dynamic>?;
        final catMap = res['cat'] as Map<String, dynamic>?;
        final code = cp?['invite_code'] as String? ?? '';
        state = state.copyWith(
          cat: catMap != null ? CatState.fromJson(catMap) : state.cat,
          inviteCode: code,
          isPaired: false,
        );
        await syncFromServer();
        _startRealtimeStream();
        return '已发起领养，分享配对码 $code 给另一半吧';
      } catch (e) {
        return ApiClient.describeError(e);
      }
    }

    state = state.copyWith(
      cat: CatState(
        id: state.cat.id,
        name: catName,
        breed: breed,
        stage: 1,
        level: 1,
        exp: 0,
        nextLevelExp: 30,
        satiety: 80,
        mood: 80,
        visualStatus: 'energetic',
      ),
      isPaired: false,
    );
    return '已发起领养，分享配对码 ${state.inviteCode} 给另一半吧';
  }

  Future<String?> completePairing(String code) async {
    final trimmed = code.trim().toUpperCase();
    if (trimmed.isEmpty) return '请输入配对码';

    if (state.isOnline) {
      try {
        await apiClient.pair(trimmed);
        await syncFromServer();
        _startRealtimeStream();
        return null;
      } catch (e) {
        return ApiClient.describeError(e);
      }
    }

    state = state.copyWith(inviteCode: trimmed, isPaired: true);
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _sseSub?.cancel();
    unawaited(_companionNudges.close());
    _sseReconnectTimer?.cancel();
    super.dispose();
  }
}

final sessionStorageProvider = Provider<SessionStorage>(
  (ref) => InMemorySessionStorage(),
);

final accountVaultProvider = Provider<AccountVault>(
  (ref) => InMemoryAccountVault(),
);

final appControllerProvider =
    StateNotifierProvider<AppController, AppViewState>(
      (ref) => AppController(
        storage: ref.watch(sessionStorageProvider),
        accountVault: ref.watch(accountVaultProvider),
      ),
    );

const minFocusMinutes = 10;
const maxFocusMinutes = 120;

class FocusTimerState {
  const FocusTimerState({
    this.targetMinutes = 25,
    this.remainingSeconds = 25 * 60,
    this.isRunning = false,
    this.isStarting = false,
    this.isPending = false,
    this.notice,
    this.completedNotice,
    this.notificationCompletion,
    this.selectedTag = '学习',
    this.selectedNoise = '关闭',
  });
  final int targetMinutes;
  final int remainingSeconds;
  final bool isRunning;
  final bool isStarting;
  final bool isPending;
  final String? notice;
  final String? completedNotice;
  final FocusCompletionSignal? notificationCompletion;
  final String selectedTag;
  final String selectedNoise;

  FocusTimerState copyWith({
    int? targetMinutes,
    int? remainingSeconds,
    bool? isRunning,
    bool? isStarting,
    bool? isPending,
    String? notice,
    bool clearNotice = false,
    String? completedNotice,
    FocusCompletionSignal? notificationCompletion,
    bool clearCompletion = false,
    String? selectedTag,
    String? selectedNoise,
  }) {
    return FocusTimerState(
      targetMinutes: targetMinutes ?? this.targetMinutes,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      isRunning: isRunning ?? this.isRunning,
      isStarting: isStarting ?? this.isStarting,
      isPending: isPending ?? this.isPending,
      notice: clearNotice ? null : (notice ?? this.notice),
      completedNotice: clearCompletion
          ? null
          : (completedNotice ?? this.completedNotice),
      notificationCompletion: clearCompletion
          ? null
          : (notificationCompletion ?? this.notificationCompletion),
      selectedTag: selectedTag ?? this.selectedTag,
      selectedNoise: selectedNoise ?? this.selectedNoise,
    );
  }
}

class FocusTimerNotifier extends StateNotifier<FocusTimerState> {
  FocusTimerNotifier({
    SoundService? soundService,
    AppController? app,
    DateTime Function()? now,
  }) : _sound = soundService ?? AudioplayersSoundService(),
       _app = app,
       _now = now ?? DateTime.now,
       super(const FocusTimerState()) {
    final raw = app?.storage.loadFocusRun();
    if (raw != null) {
      try {
        _run = FocusRun.decode(raw);
        final run = _run!;
        state = state.copyWith(
          targetMinutes: run.minutes,
          remainingSeconds: run.remaining(_now()),
          selectedTag: run.tag,
          selectedNoise: run.noise,
          isPending: true,
          notice: '正在恢复上次专注',
        );
      } catch (_) {
        state = state.copyWith(isPending: true, notice: '专注记录损坏，请重新同步');
      }
    }
    if (app != null) unawaited(Future.microtask(() => recover()));
  }

  final SoundService _sound;
  final AppController? _app;
  final DateTime Function() _now;
  FocusRun? _run;
  bool _busy = false;
  bool _closed = false;
  bool _reconcileRequested = false;
  Timer? _timer;
  DateTime? _endsAt;
  WidgetFocusEvidence? _widgetConfirmedFocus;
  FocusRunScope? _widgetConfirmedScope;
  void Function()? _onComplete;

  WidgetFocusEvidence? get currentWidgetFocusEvidence {
    final run = _run;
    if (_closed ||
        _app == null ||
        run == null ||
        !run.online ||
        run.legacy ||
        run.sessionId == null ||
        run.phase != 'running' ||
        !state.isRunning ||
        state.isStarting ||
        state.isPending ||
        _widgetConfirmedScope != _app.focusRunScope ||
        !_app.matchesFocusRun(run) ||
        _app.currentGoalScope == null) {
      return null;
    }
    return _widgetConfirmedFocus;
  }

  void selectPreset(int minutes) {
    if (state.isRunning ||
        state.isStarting ||
        state.isPending ||
        minutes < minFocusMinutes ||
        minutes > maxFocusMinutes) {
      return;
    }
    state = state.copyWith(
      targetMinutes: minutes,
      remainingSeconds: minutes * 60,
    );
  }

  void selectTag(String tag) {
    if (!state.isRunning && !state.isStarting && !state.isPending) {
      state = state.copyWith(selectedTag: tag);
    }
  }

  void selectNoise(String noise) {
    if (state.isStarting || state.isPending) return;
    state = state.copyWith(selectedNoise: noise);
    if (state.isRunning) {
      unawaited(_sound.playWhiteNoise(noise));
    }
  }

  void setStarting(bool starting) =>
      state = state.copyWith(isStarting: starting);

  void start(void Function() onComplete) {
    _timer?.cancel();
    _onComplete = onComplete;
    _endsAt = _now().add(Duration(seconds: state.targetMinutes * 60));
    state = state.copyWith(
      isRunning: true,
      remainingSeconds: state.targetMinutes * 60,
    );
    unawaited(_sound.playWhiteNoise(state.selectedNoise));
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => syncClock());
  }

  void syncClock() {
    if (!state.isRunning || _endsAt == null) return;
    final left = (_endsAt!.difference(_now()).inMilliseconds / 1000).ceil();
    if (left <= 0) {
      if (_run != null) {
        unawaited(_finishDurable());
      } else {
        _finishLocally();
      }
    } else if (left != state.remainingSeconds) {
      state = state.copyWith(remainingSeconds: left);
    }
  }

  String? get _currentOwnerKey {
    final app = _app;
    if (app == null) return null;
    final scope = app.focusRunScope;
    if (scope.online) {
      if (app.apiClient.currentUserId != scope.userId ||
          app.apiClient.baseUrl != scope.serverUrl ||
          app.apiClient.authToken?.isNotEmpty != true ||
          (app.state.secureAccount && scope.serverId == null)) {
        return null;
      }
    } else if (app.storage.load().isOnline) {
      // Temporarily disconnected is not a confirmed switch to demo.
      return null;
    }
    return FocusRun.ownerKeyFor(
      online: scope.online,
      userId: scope.userId,
      serverUrl: scope.serverUrl,
      serverId: scope.serverId,
    );
  }

  bool get canParkPending {
    final key = _currentOwnerKey;
    return _run != null && key != null && key != _run!.ownerKey;
  }

  void _doneBusy() {
    _busy = false;
    if (_reconcileRequested && !_closed) {
      _reconcileRequested = false;
      unawaited(Future.microtask(() => recover()));
    }
  }

  Future<void> _persist(FocusRun? run) async {
    final storage = _app!.storage;
    if (run == null && _run != null) {
      // A crash between restoring the active slot and deleting its parked
      // copy can leave duplicates. Remove only the same run, never another.
      final old = _run!;
      final parked = storage.loadParkedFocusRun(old.ownerKey);
      if (parked != null) {
        bool sameParked = false;
        try {
          sameParked = FocusRun.decode(parked).key == old.key;
        } catch (_) {
          // Keep an unrelated/corrupt dormant record for explicit handling.
        }
        if (sameParked) await storage.saveParkedFocusRun(old.ownerKey, null);
      }
    }
    await storage.saveFocusRun(run?.encode());
    _run = run;
  }

  Future<void> parkPendingForCurrentAccount() async {
    if (_busy || _closed || !canParkPending) return;
    final run = _run!;
    final storage = _app!.storage;
    _busy = true;
    _pending('正在保留原账号专注');
    if (!_closed) state = state.copyWith(isStarting: true);
    var saved = false;
    try {
      final parked = storage.loadParkedFocusRun(run.ownerKey);
      if (parked != null && FocusRun.decode(parked).key != run.key) {
        _pending('原账号已有待同步记录，请先恢复');
        return;
      }
      // Write the owner-scoped copy before clearing the active pointer.
      // No server calls, settlement, cancellation or reward for old owner.
      await storage.saveParkedFocusRun(run.ownerKey, run.encode());
      await storage.saveFocusRun(null);
      _run = null;
      saved = true;
      if (!_closed) {
        state = const FocusTimerState(notice: '已保留原记录，可开始当前专注');
      }
    } catch (_) {
      _pending('无法保留原记录，请重试');
    } finally {
      _doneBusy();
    }
    if (saved && !_closed) await recover();
  }

  Future<bool> _restoreParkedForCurrentOwner() async {
    final key = _currentOwnerKey;
    if (key == null || _run != null || _busy || _closed) return false;
    final storage = _app!.storage;
    final raw = storage.loadParkedFocusRun(key);
    if (raw == null) return false;
    _busy = true;
    try {
      final run = FocusRun.decode(raw);
      if (run.ownerKey != key || !_app.matchesFocusRun(run)) return false;
      await _persist(run);
      await storage.saveParkedFocusRun(key, null);
      if (!_closed) {
        state = state.copyWith(
          targetMinutes: run.minutes,
          remainingSeconds: run.remaining(_now()),
          selectedTag: run.tag,
          selectedNoise: run.noise,
          isPending: true,
          notice: '正在恢复原账号专注',
        );
      }
      return true;
    } catch (_) {
      _pending('原账号记录恢复失败，请重试');
      return false;
    } finally {
      _doneBusy();
    }
  }

  bool _missingFocusReceipt(Object error) =>
      error is DioException &&
      error.response?.statusCode == 404 &&
      error.response?.data is Map &&
      (error.response!.data as Map)['error'] == 'not found';

  Future<void> _clearMissingRun(FocusRun run, FocusRunScope scope) async {
    if (!_same(run, scope)) {
      _pending('请切回原账号恢复');
      return;
    }
    await _clearRun('服务端没有本次专注，可重新开始', false, run, scope);
  }

  void _pending(String message) {
    _widgetConfirmedFocus = null;
    _widgetConfirmedScope = null;
    _timer?.cancel();
    _endsAt = null;
    if (_closed) return;
    state = state.copyWith(
      isRunning: false,
      isStarting: false,
      isPending: true,
      notice: message,
    );
    unawaited(_sound.stopWhiteNoise());
  }

  void _resume(FocusRun run) {
    if (_closed) return;
    _timer?.cancel();
    _endsAt = run.endsAt;
    _widgetConfirmedFocus = run.online && !run.legacy && run.sessionId != null
        ? WidgetFocusEvidence.fromConfirmedRun(
            confirmedAt: _now().toUtc(),
            deadline: run.endsAt,
            targetMinutes: run.minutes,
          )
        : null;
    _widgetConfirmedScope = _app?.focusRunScope;
    state = state.copyWith(
      targetMinutes: run.minutes,
      selectedTag: run.tag,
      selectedNoise: run.noise,
      isRunning: true,
      isStarting: false,
      isPending: false,
      remainingSeconds: run.remaining(_now()),
      clearNotice: true,
    );
    if (run.remaining(_now()) > 0) unawaited(_sound.playWhiteNoise(run.noise));
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => syncClock());
  }

  bool _same(FocusRun run, FocusRunScope scope) =>
      !_closed && _app!.matchesFocusRun(run) && _app.focusRunScope == scope;

  Map<String, dynamic> _receipt(Map<String, dynamic> response, FocusRun run) {
    final sess = response['session'];
    if (sess is! Map<String, dynamic> ||
        sess['id'] is! int ||
        (sess['id'] as int) <= 0 ||
        sess['user_id'] != run.userId ||
        sess['target_minutes'] != run.minutes ||
        (run.sessionId != null && sess['id'] != run.sessionId) ||
        !['running', 'completed', 'aborted'].contains(sess['status'])) {
      throw const FormatException('Invalid focus receipt');
    }
    return sess;
  }

  Future<void> startDurable() async {
    if (_app == null ||
        _busy ||
        _run != null ||
        state.isPending ||
        state.isRunning ||
        _closed) {
      return;
    }
    final ownerKey = _currentOwnerKey;
    if (ownerKey != null && _app.storage.loadParkedFocusRun(ownerKey) != null) {
      await recover(userRetry: true);
      return;
    }
    final scope = _app.focusRunScope;
    var run = FocusRun(
      key: FocusRun.newKey(),
      online: scope.online,
      userId: scope.userId,
      serverUrl: scope.serverUrl,
      serverId: scope.serverId,
      minutes: state.targetMinutes,
      tag: state.selectedTag,
      noise: state.selectedNoise,
      dualSync: _app.state.partner.isFocusingNow,
      phase: scope.online ? 'starting' : 'running',
      endsAt: _now().toUtc().add(Duration(minutes: state.targetMinutes)),
    );
    if (!_same(run, scope)) {
      state = state.copyWith(notice: '请先连接原账号或切换本机演示');
      return;
    }
    _busy = true;
    state = state.copyWith(
      isStarting: true,
      clearNotice: true,
      clearCompletion: true,
    );
    try {
      await _persist(run);
      if (!_same(run, scope)) {
        _pending('原账号连接已改变');
        return;
      }
      if (!run.online) {
        _resume(run);
        return;
      }
      Map<String, dynamic> response;
      try {
        response = await _app.apiClient.startRecoverableFocus(
          requestId: run.key,
          tag: run.tag,
          targetMinutes: run.minutes,
        );
      } catch (e) {
        if (!ApiClient.isUnsupportedFocusRecovery(e)) rethrow;
        // Older servers support ordinary timers but cannot replay an uncertain
        // start. Persist the downgrade before sending one legacy request.
        if (!_same(run, scope)) {
          _pending('原账号连接已改变');
          return;
        }
        run = run.copyWith(legacy: true);
        await _persist(run);
        if (!_same(run, scope)) {
          _pending('原账号连接已改变');
          return;
        }
        response = await _app.apiClient.startFocus(
          tag: run.tag,
          mode: 'countdown',
          targetMinutes: run.minutes,
        );
      }
      if (!_same(run, scope)) {
        _pending('请切回原账号恢复');
        return;
      }
      await _acceptStart(run, response, scope);
    } catch (e) {
      if (_closed) return;
      final code = e is DioException ? e.response?.statusCode : null;
      if (_run == null) {
        state = state.copyWith(isStarting: false, notice: '无法保存本次专注');
      } else if (code == 400 || code == 401 || code == 403 || code == 409) {
        try {
          await _persist(null);
        } catch (_) {
          _pending('专注保存异常，请重试');
          return;
        }
        if (!_closed) {
          state = state.copyWith(
            isStarting: false,
            isPending: false,
            notice: code == 409 ? '已有其他专注，请先结束' : '无法开始专注',
          );
        }
      } else {
        _pending('启动结果待确认，请重试同步');
      }
    } finally {
      _doneBusy();
    }
  }

  Future<void> _acceptStart(
    FocusRun run,
    Map<String, dynamic> response,
    FocusRunScope scope,
  ) async {
    final sess = _receipt(response, run);
    if (sess['status'] != 'running') {
      await _clearReceipt(sess, run, scope);
      return;
    }
    final start = DateTime.tryParse(sess['started_at'] as String? ?? '');
    if (start == null) throw const FormatException('Missing start time');
    final updated = run.copyWith(
      phase: 'running',
      sessionId: sess['id'] as int,
      endsAt: start.toUtc().add(Duration(minutes: run.minutes)),
    );
    await _persist(updated);
    if (_same(updated, scope)) {
      _resume(updated);
    } else {
      _pending('请切回原账号恢复');
    }
  }

  // Called at app startup and resume, including when the focus tab is absent.
  Future<void> recover({bool userRetry = false}) async {
    if (_app == null || _busy || _closed) return;
    if (_run == null) {
      if (state.isPending && _app.storage.loadFocusRun() != null) {
        if (!userRetry) return;
        try {
          await _persist(null);
          state = const FocusTimerState();
        } catch (_) {
          _pending('本机专注记录无法清除，请重试');
          return;
        }
      }
      await _restoreParkedForCurrentOwner();
    }
    final run = _run;
    if (run == null || _closed || _busy) return;
    final scope = _app.focusRunScope;
    if (!_same(run, scope)) {
      _pending('原账号记录待恢复');
      // The previous test/demo or a different logged-in account must not
      // keep the newly authenticated account's focus UI locked.
      if (scope.online && canParkPending) {
        await parkPendingForCurrentAccount();
      }
      return;
    }
    if (state.isRunning) {
      syncClock();
      return;
    }
    _busy = true;
    state = state.copyWith(isStarting: true);
    bool missingStartIntent = false;
    try {
      if (run.phase == 'starting') {
        if (run.legacy) {
          if (!userRetry) {
            _pending('旧后端启动结果未知');
            return;
          }
          await _persist(null);
          if (!_closed) {
            state = state.copyWith(
              isStarting: false,
              isPending: false,
              notice: '旧后端无法确认启动，请重新开始',
            );
          }
          return;
        }
        Map<String, dynamic> response;
        try {
          response = await _app.apiClient.fetchFocusRequest(run.key);
        } catch (e) {
          if (!_missingFocusReceipt(e)) rethrow;
          missingStartIntent = true;
          if (run.remaining(_now()) == 0) {
            await _clearMissingRun(run, scope);
            return;
          }
          if (!userRetry) {
            _pending('启动尚未确认，请重试同步');
            return;
          }
          if (!_same(run, scope)) {
            _pending('请切回原账号恢复');
            return;
          }
          response = await _app.apiClient.startRecoverableFocus(
            requestId: run.key,
            tag: run.tag,
            targetMinutes: run.minutes,
          );
        }
        if (_same(run, scope)) {
          await _acceptStart(run, response, scope);
        } else {
          _pending('请切回原账号恢复');
        }
        return;
      }
      if (run.phase == 'running') {
        if (run.online && !run.legacy) {
          Map<String, dynamic> sess;
          try {
            sess = _receipt(
              await _app.apiClient.fetchFocusSession(run.sessionId!),
              run,
            );
          } catch (e) {
            if (!_missingFocusReceipt(e)) rethrow;
            await _clearMissingRun(run, scope);
            return;
          }
          if (!_same(run, scope)) {
            _pending('请切回原账号恢复');
            return;
          }
          if (sess['status'] != 'running') {
            await _clearReceipt(sess, run, scope);
            return;
          }
        }
        if (run.remaining(_now()) > 0) {
          _resume(run);
          return;
        }
        final finishing = run.copyWith(phase: 'finish');
        await _persist(finishing);
        await _settle(finishing, scope);
      } else {
        await _settle(run, scope);
      }
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      if (_missingFocusReceipt(e)) {
        try {
          await _clearMissingRun(run, scope);
        } catch (_) {
          _pending('本机记录保存异常，请重试');
        }
      } else if (code == 401 || code == 403) {
        _pending('账号验证失败，请重新登录');
      } else if (code == 409 && run.phase == 'starting' && missingStartIntent) {
        // The original idempotent start was confirmed absent before retry;
        // the server refused the new start. Never keep the phantom timer.
        try {
          await _clearRun('服务端已有专注，请先结束', false, run, scope);
        } catch (_) {
          _pending('本机记录保存异常，请重试');
        }
      } else {
        _pending('专注结果未确认，请重试或取消');
      }
    } finally {
      _doneBusy();
      if (!_closed && state.isStarting) {
        state = state.copyWith(isStarting: false);
      }
    }
  }

  void onConnectionChanged() {
    if (_closed || _app == null) return;
    if (_busy) {
      _reconcileRequested = true;
      return;
    }
    final run = _run;
    if (run != null && !_app.matchesFocusRun(run)) {
      _pending('原账号记录待恢复');
    }
    if (run == null || state.isPending) unawaited(recover());
  }

  // Explicit cancellation of a pending intention. Never start or settle a
  // session for a different account; first read the exact receipt, and clear
  // a known missing receipt or abort only a confirmed owned running session.
  Future<void> cancelPending() async {
    if (_app == null || _busy || _closed || !state.isPending) return;
    if (canParkPending) {
      await parkPendingForCurrentAccount();
      return;
    }
    final run = _run;
    if (run == null) {
      try {
        final owner = _currentOwnerKey;
        final storage = _app.storage;
        final parked = owner == null ? null : storage.loadParkedFocusRun(owner);
        if (owner != null && parked != null) {
          // A valid dormant journal can still have a live server receipt.
          // Never remove it solely because restoring the active slot failed.
          bool corrupt = false;
          try {
            final valid = FocusRun.decode(parked);
            corrupt = valid.ownerKey != owner;
          } catch (_) {
            corrupt = true;
          }
          if (!corrupt) {
            _pending('原记录仍保留，请重试恢复');
            return;
          }
          await storage.saveParkedFocusRun(owner, null);
        }
        await _persist(null);
        if (!_closed) state = const FocusTimerState(notice: '已清除损坏的本机记录');
      } catch (_) {
        _pending('本机记录保存异常，请重试');
      }
      return;
    }
    final scope = _app.focusRunScope;
    if (!_same(run, scope)) {
      _pending('请切回原账号或恢复连接');
      return;
    }
    _busy = true;
    state = state.copyWith(isStarting: true);
    try {
      if (!run.online) {
        await _clearRun('本次本机专注已取消', false, run, scope);
        return;
      }
      if (run.legacy && run.sessionId == null) {
        _pending('旧版后端无法确认，请在原连接恢复');
        return;
      }
      Map<String, dynamic> receipt;
      try {
        final response = run.sessionId == null
            ? await _app.apiClient.fetchFocusRequest(run.key)
            : await _app.apiClient.fetchFocusSession(run.sessionId!);
        receipt = _receipt(response, run);
      } catch (e) {
        if (!_missingFocusReceipt(e)) rethrow;
        await _clearMissingRun(run, scope);
        return;
      }
      if (!_same(run, scope)) {
        _pending('原账号连接已改变');
        return;
      }
      if (receipt['status'] != 'running') {
        await _clearReceipt(receipt, run, scope);
        return;
      }
      final aborting = run.copyWith(
        phase: 'abort',
        sessionId: receipt['id'] as int,
      );
      await _persist(aborting);
      await _settle(aborting, scope);
    } catch (_) {
      _pending('取消结果未确认，请重试');
    } finally {
      _doneBusy();
      if (!_closed && state.isStarting) {
        state = state.copyWith(isStarting: false);
      }
    }
  }

  Future<void> _finishDurable() async {
    if (_busy || _closed || _run == null) return;
    final run = _run!;
    final scope = _app!.focusRunScope;
    // Only a previously acknowledged live timer may mint a completion
    // reminder. Startup/manual reconciliation and cancel never mint one.
    final notificationScope = currentWidgetFocusEvidence != null
        ? _app.currentReminderScope
        : null;
    _busy = true;
    _pending('正在保存专注结果');
    try {
      final finishing = run.copyWith(phase: 'finish');
      await _persist(finishing);
      await _settle(finishing, scope, notificationScope: notificationScope);
    } catch (_) {
      _pending('专注结算待同步，请重试');
    } finally {
      _doneBusy();
    }
  }

  Future<void> abortDurable() async {
    if (_busy || _closed || _run == null) return;
    final run = _run!;
    final scope = _app!.focusRunScope;
    _busy = true;
    _pending('正在确认取消');
    try {
      final canceling = run.copyWith(phase: 'abort');
      _run = canceling; // Retain cancellation intent even if storage is temporarily unavailable.
      await _persist(canceling);
      await _settle(canceling, scope);
    } catch (_) {
      _pending('取消待同步，请重试');
    } finally {
      _doneBusy();
    }
  }

  Future<void> _settle(
    FocusRun run,
    FocusRunScope scope, {
    SharedGoalScope? notificationScope,
  }) async {
    if (!_same(run, scope)) {
      _pending('请切回原账号恢复');
      return;
    }
    await _persist(run);
    if (!_same(run, scope)) {
      _pending('请切回原账号恢复');
      return;
    }
    if (!run.online) {
      final msg = run.phase == 'abort'
          ? '已结束本次专注'
          : await _app!.settleLocalRecoveredRun(run);
      if (!_same(run, scope)) {
        _pending('请切回原账号恢复');
        return;
      }
      await _clearRun(msg, run.phase != 'abort', run, scope);
      return;
    }
    Map<String, dynamic> sess;
    try {
      final result = run.phase == 'abort'
          ? await _app!.apiClient.abortFocus(run.sessionId!)
          : await _app!.apiClient.finishFocus(run.sessionId!);
      sess = _receipt(result, run);
    } catch (_) {
      if (!_same(run, scope)) {
        _pending('请切回原账号恢复');
        return;
      }
      sess = _receipt(
        await _app!.apiClient.fetchFocusSession(run.sessionId!),
        run,
      );
    }
    if (!_same(run, scope)) {
      _pending('请切回原账号恢复');
      return;
    }
    if (sess['status'] == 'running') {
      _pending('专注结果待同步，请重试');
      return;
    }
    await _clearReceipt(sess, run, scope, notificationScope: notificationScope);
  }

  Future<void> _clearReceipt(
    Map<String, dynamic> sess,
    FocusRun run,
    FocusRunScope scope, {
    SharedGoalScope? notificationScope,
  }) async {
    if (!_same(run, scope)) {
      _pending('请切回原账号恢复');
      return;
    }
    final completed = sess['status'] == 'completed';
    final message = completed
        ? '专注完成！获得 ${sess['coins_earned']} 金币'
        : '本次专注已取消';
    await _clearRun(
      message,
      completed,
      run,
      scope,
      notificationScope: notificationScope,
    );
    if (_same(run, scope)) await _app!.syncFromServer();
  }

  Future<void> _clearRun(
    String message,
    bool completed,
    FocusRun run,
    FocusRunScope scope, {
    SharedGoalScope? notificationScope,
  }) async {
    await _persist(null);
    _timer?.cancel();
    _endsAt = null;
    if (_closed) return;
    if (!_same(run, scope)) {
      state = state.copyWith(
        isPending: false,
        isRunning: false,
        isStarting: false,
        remainingSeconds: state.targetMinutes * 60,
        clearNotice: true,
        clearCompletion: true,
      );
      return;
    }
    final signal =
        completed &&
            run.phase == 'finish' &&
            run.online &&
            !run.legacy &&
            notificationScope != null &&
            _app?.currentReminderScope == notificationScope
        ? FocusCompletionSignal(
            scope: notificationScope,
            deadline: run.endsAt,
            confirmedAt: _now().toUtc(),
          )
        : null;
    state = state.copyWith(
      isPending: false,
      isRunning: false,
      isStarting: false,
      remainingSeconds: state.targetMinutes * 60,
      notice: message,
      completedNotice: completed ? message : null,
      notificationCompletion: signal,
      clearCompletion: !completed,
    );
    unawaited(_sound.stopWhiteNoise());
    if (completed) unawaited(_sound.playCompletionChime());
  }

  void _finishLocally() {
    _timer?.cancel();
    _endsAt = null;
    final cb = _onComplete;
    _onComplete = null;
    state = state.copyWith(
      isRunning: false,
      remainingSeconds: state.targetMinutes * 60,
    );
    unawaited(_sound.stopWhiteNoise());
    unawaited(_sound.playCompletionChime());
    cb?.call();
  }

  void abort() {
    _timer?.cancel();
    _endsAt = null;
    _onComplete = null;
    state = state.copyWith(
      isRunning: false,
      remainingSeconds: state.targetMinutes * 60,
    );
    unawaited(_sound.stopWhiteNoise());
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _sound.dispose();
    super.dispose();
  }
}

final soundServiceProvider = Provider<SoundService>((ref) {
  final svc = AudioplayersSoundService();
  ref.onDispose(svc.dispose);
  return svc;
});

final focusTimerProvider =
    StateNotifierProvider<FocusTimerNotifier, FocusTimerState>((ref) {
      final timer = FocusTimerNotifier(
        soundService: ref.watch(soundServiceProvider),
        app: ref.read(appControllerProvider.notifier),
      );
      ref.listen(appControllerProvider, (previous, next) {
        if (previous?.isOnline != next.isOnline ||
            previous?.self.userId != next.self.userId ||
            previous?.serverUrl != next.serverUrl ||
            previous?.secureAccount != next.secureAccount) {
          timer.onConnectionChanged();
        }
      });
      return timer;
    });
