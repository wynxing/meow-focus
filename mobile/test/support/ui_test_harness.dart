// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/core/audio/sound_service.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/models/cat_surprise.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/router/app_router.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/main.dart';

/// Viewport sizes exercised by the golden + layout guard suites.
class ViewportSize {
  const ViewportSize(this.label, this.value);

  final String label;
  final Size value;
}

const smallViewport = ViewportSize('small', Size(360, 640));
const standardViewport = ViewportSize('standard', Size(390, 844));
const tinyViewport = ViewportSize('tiny', Size(320, 568));

const tinyPhone = Size(320, 568);

/// Every room asset the golden scenarios can render; preloaded so Image.asset
/// resolves synchronously from the image cache before the frame is captured.
const goldenRoomAssets = <String>[
  'assets/images/room/cat_calico_eat.png',
  'assets/images/room/cat_calico_happy_pet.png',
  'assets/images/room/cat_calico_hungry_box.png',
  'assets/images/room/cat_calico_idle_nap.png',
  'assets/images/room/cat_calico_study.png',
  'assets/images/room/cat_orange_eat.png',
  'assets/images/room/cat_orange_happy_pet.png',
  'assets/images/room/cat_orange_hungry_box.png',
  'assets/images/room/cat_orange_idle_nap.png',
  'assets/images/room/cat_orange_study.png',
  'assets/images/room/cat_ragdoll_eat.png',
  'assets/images/room/cat_ragdoll_happy_pet.png',
  'assets/images/room/cat_ragdoll_hungry_box.png',
  'assets/images/room/cat_ragdoll_idle_nap.png',
  'assets/images/room/cat_ragdoll_study.png',
  'assets/images/room/decor_starry_wall.png',
  'assets/images/room/decor_sunflower_bed.png',
  'assets/images/room/food_freeze_dried.png',
  'assets/images/room/food_kibble.png',
  'assets/images/room/food_salmon_can.png',
  'assets/images/room/room_bg_day.png',
  'assets/images/room/room_bg_night.png',
  'assets/images/room/toy_feather.png',
  // 改版 v2：满屏场景板、透明猫咪母版、商店图标、纸纹颗粒
  'assets/images/v2/grain_tile.png',
  'assets/images/v2/decor_sunflower_bed_back.png',
  'assets/images/v2/decor_sunflower_bed_front.png',
  'assets/images/v2/home_bg_day.jpg',
  'assets/images/v2/study_bg_night.jpg',
  'assets/images/v2/cats/cat_orange_home.png',
  'assets/images/v2/cats/cat_orange_study.png',
  'assets/images/v2/cats/cat_ragdoll_home.png',
  'assets/images/v2/cats/cat_ragdoll_study.png',
  'assets/images/v2/cats/cat_calico_home.png',
  'assets/images/v2/cats/cat_calico_study.png',
  'assets/images/v2/cats/cat_siamese_home.png',
  'assets/images/v2/cats/cat_siamese_study.png',
  'assets/images/v2/cats/cat_british_shorthair_home.png',
  'assets/images/v2/cats/cat_british_shorthair_study.png',
  'assets/images/v2/icons/staple_basic.png',
  'assets/images/v2/icons/staple_can.png',
  'assets/images/v2/icons/snack_fish.png',
  'assets/images/v2/icons/snack_strip.png',
  'assets/images/v2/icons/toy_feather.png',
  'assets/images/v2/icons/decor_sunflower_bed.png',
  'assets/images/v2/icons/decor_window.png',
  'assets/images/v2/icons/decor_starry_wall.png',
];

Future<void> precacheGoldenImages(WidgetTester tester) async {
  final context = tester.element(find.byType(MeowFocusApp));
  await tester.runAsync(() async {
    for (final asset in goldenRoomAssets) {
      await precacheImage(AssetImage(asset), context, onError: (_, __) {});
    }
  });
  await tester.pump();
}

class NoopSoundService implements SoundService {
  @override
  Future<void> playWhiteNoise(String label) async {}

  @override
  Future<void> stopWhiteNoise() async {}

  @override
  Future<void> playCompletionChime() async {}

  @override
  void dispose() {}
}

/// [AppController] whose state is pinned to a fixture so renders stay
/// deterministic (no clock-based lighting, no network restore).
class SeededAppController extends AppController {
  SeededAppController(AppViewState seeded)
      : super(storage: InMemorySessionStorage()) {
    state = seeded;
  }
}

/// Loads the bundled CJK font under the family name declared in [AppTheme].
Future<void> loadMeowFonts() async {
  final loader = FontLoader('MeowSans')
    ..addFont(rootBundle.load('assets/fonts/MeowSans-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/MeowSans-Bold.ttf'));
  await loader.load();
}

/// Baseline fixture built from the shipped demo state, with the clock
/// dependent lighting pinned to day and the onboarding banner dismissed.
AppViewState demoBaseline() {
  final probe = AppController(storage: InMemorySessionStorage());
  final state = probe.state.copyWith(
    showWelcomeGuide: false,
    lightingMode: RoomLightingMode.day,
  );
  probe.dispose();
  return state;
}

const _starryWall = InventoryItem(
  itemId: 'decor_starry_wall',
  itemName: '星空壁纸',
  category: 'decor',
  quantity: 1,
  isEquipped: true,
  purchasedByName: '阿丸',
);

const _featherToy = InventoryItem(
  itemId: 'toy_feather',
  itemName: '羽毛逗猫棒',
  category: 'toy',
  quantity: 1,
  isEquipped: true,
  purchasedByName: '小橘同学',
);

/// 小屋 · 已配对 · 白天 · 心情愉悦（会摆出开心动作）。
AppViewState roomPairedDay() {
  final base = demoBaseline();
  return base.copyWith(
    cat: base.cat.copyWith(mood: 92, satiety: 72, visualStatus: 'energetic'),
  );
}

/// 小屋 · 夜晚 · 低饱腹提醒条 · 星空壁纸与逗猫棒已摆放。
AppViewState roomNightHungry() {
  final base = demoBaseline();
  return base.copyWith(
    lightingMode: RoomLightingMode.night,
    cat: base.cat.copyWith(satiety: 18, mood: 46, visualStatus: 'energetic'),
    inventory: [...base.inventory, _starryWall, _featherToy],
  );
}

/// Shared, verified keepsake and all starter decor set on a normal day.
AppViewState roomLivingWithKeepsake() {
  final base = roomPairedDay();
  return base.copyWith(
    isOnline: true,
    isPaired: true,
    activeCoupleId: 7,
    catSurprises: const [CatSurprise.leaf],
    inventory: [
      ...base.inventory,
      _starryWall,
      _featherToy,
      const InventoryItem(
        itemId: 'decor_window',
        itemName: '晴天落地窗',
        category: 'decor',
        quantity: 1,
        isEquipped: true,
        purchasedByName: '小橘同学',
      ),
    ],
  );
}

/// 小屋 · 在线但尚未领养/配对（空态引导 + 单人过渡提示条）。
AppViewState roomOnlineNoCat() {
  final base = demoBaseline();
  return base.copyWith(
    isOnline: true,
    isPaired: false,
    inviteCode: '',
    cat: AppController.emptyCat,
    inventory: const [],
    feedLogs: const [],
    self: const PartnerSummary(
      userId: 1,
      nickname: '小橘',
      coins: 40,
      todayFocusMinutes: 0,
      todayFeedCount: 0,
      isFocusingNow: false,
    ),
    partner: const PartnerSummary(
      userId: 0,
      nickname: '等待搭档',
      coins: 0,
      todayFocusMinutes: 0,
      todayFeedCount: 0,
      isFocusingNow: false,
    ),
    daysTogether: 0,
    totalDualSyncs: 0,
    serverUrl: 'http://example.com:8080/api/v1',
  );
}

/// 我们 · 在线且处于解绑冷静期（右侧按钮为撤销解绑）。
AppViewState coupleCooling() {
  final base = demoBaseline();
  return base.copyWith(
    isOnline: true,
    unbindCooling: true,
    serverUrl: 'http://example.com:8080/api/v1',
  );
}

/// 配对设置页 · 本地演示初始态。
AppViewState pairingOffline() => demoBaseline();

Widget buildMeowApp(AppViewState seeded, {FocusTimerNotifier? focusTimer}) {
  return ProviderScope(
    overrides: [
      soundServiceProvider.overrideWithValue(NoopSoundService()),
      appControllerProvider.overrideWith((ref) => SeededAppController(seeded)),
      if (focusTimer != null)
        focusTimerProvider.overrideWith((ref) => focusTimer),
    ],
    child: const MeowFocusApp(),
  );
}

/// Pumps the real app shell at a fixed viewport, navigates to [path], lets the
/// page transition finish, preloads every asset image, then stops on a fixed
/// animation frame so goldens stay reproducible.
///
/// The room stage plays a looping breathing animation, so `pumpAndSettle`
/// would never return; every wait here is an explicit duration instead.
Future<void> pumpMeowRoute(
  WidgetTester tester, {
  required AppViewState seeded,
  required String path,
  Size size = const Size(390, 844),
  double textScale = 1.0,
  FocusTimerNotifier? focusTimer,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (textScale != 1.0) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  await tester.pumpWidget(buildMeowApp(seeded, focusTimer: focusTimer));
  appRouter.go(path);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await precacheGoldenImages(tester);
  await tester.pump(const Duration(milliseconds: 60));
}
