import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assets/asset_manifest.dart';
import '../models/app_models.dart';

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
      if (entry.itemId == itemId && entry.isEquipped) return true;
    }
    return false;
  }

  AppViewState copyWith({
    CatState? cat,
    PartnerSummary? self,
    PartnerSummary? partner,
    List<InventoryItem>? inventory,
    List<FeedingLogEntry>? feedLogs,
    String? inviteCode,
    bool? isPaired,
    RoomLightingMode? lightingMode,
    int? totalDualSyncs,
    int? petCountToday,
    bool? unbindCooling,
  }) {
    return AppViewState(
      cat: cat ?? this.cat,
      self: self ?? this.self,
      partner: partner ?? this.partner,
      shopCatalog: shopCatalog,
      inventory: inventory ?? this.inventory,
      feedLogs: feedLogs ?? this.feedLogs,
      inviteCode: inviteCode ?? this.inviteCode,
      isPaired: isPaired ?? this.isPaired,
      lightingMode: lightingMode ?? this.lightingMode,
      daysTogether: daysTogether,
      totalDualSyncs: totalDualSyncs ?? this.totalDualSyncs,
      petCountToday: petCountToday ?? this.petCountToday,
      unbindCooling: unbindCooling ?? this.unbindCooling,
    );
  }
}

class AppController extends StateNotifier<AppViewState> {
  AppController() : super(_initialDemoState());

  static AppViewState _initialDemoState() {
    const catalog = [
      ShopItem(id: 'staple_basic', category: 'staple', name: '营养猫粮', description: '1个番茄钟即可买1份，日常兜底刚需', price: 20, satietyDelta: 35, expDelta: 10, moodDelta: 0),
      ShopItem(id: 'staple_can', category: 'staple', name: '鲜肉主食罐头', description: '大口吃肉，迅速补饱腹感', price: 45, satietyDelta: 60, expDelta: 25, moodDelta: 5),
      ShopItem(id: 'snack_fish', category: 'snack', name: '冻干小鱼干', description: '香脆加餐，经验心情双丰收', price: 50, satietyDelta: 20, expDelta: 35, moodDelta: 15),
      ShopItem(id: 'snack_strip', category: 'snack', name: '诱猫条', description: '触发开心撒娇动画与高额经验', price: 80, satietyDelta: 15, expDelta: 50, moodDelta: 25),
      ShopItem(id: 'toy_feather', category: 'toy', name: '羽毛逗猫棒', description: '摆在小屋里陪猫玩耍解闷', price: 120, satietyDelta: 0, expDelta: 0, moodDelta: 10),
      ShopItem(id: 'decor_sunflower_bed', category: 'decor', name: '太阳花猫窝', description: '软乎乎的暖桃色花瓣猫窝', price: 200, satietyDelta: 0, expDelta: 0, moodDelta: 0),
      ShopItem(id: 'decor_window', category: 'decor', name: '晴天落地窗', description: '让小屋清晨充满斜阳窗光', price: 500, satietyDelta: 0, expDelta: 0, moodDelta: 0),
      ShopItem(id: 'decor_starry_wall', category: 'decor', name: '星空壁纸', description: '夜晚陪读时亮起温柔星点', price: 900, satietyDelta: 0, expDelta: 0, moodDelta: 0),
    ];

    return AppViewState(
      cat: const CatState(id: 1, name: '团子', breed: 'orange', stage: 1, level: 3, exp: 42, nextLevelExp: 90, satiety: 72, mood: 84, visualStatus: 'energetic'),
      self: const PartnerSummary(userId: 1, nickname: '小橘同学', coins: 125, todayFocusMinutes: 25, todayFeedCount: 1, isFocusingNow: false),
      partner: const PartnerSummary(userId: 2, nickname: '阿丸', coins: 95, todayFocusMinutes: 50, todayFeedCount: 2, isFocusingNow: true),
      shopCatalog: catalog,
      inventory: const [
        InventoryItem(itemId: 'staple_basic', itemName: '营养猫粮', category: 'staple', quantity: 3, isEquipped: false),
        InventoryItem(itemId: 'snack_fish', itemName: '冻干小鱼干', category: 'snack', quantity: 1, isEquipped: false),
        InventoryItem(itemId: 'decor_sunflower_bed', itemName: '太阳花猫窝', category: 'decor', quantity: 1, isEquipped: true, purchasedByName: '阿丸'),
      ],
      feedLogs: const [
        FeedingLogEntry(fedByName: '阿丸', itemName: '营养猫粮', note: '刚留了一碗小鱼干，加油！', timeLabel: '14:20'),
      ],
      inviteCode: 'MEOW01',
      isPaired: true,
      lightingMode: DateTime.now().hour >= 19 || DateTime.now().hour < 6 ? RoomLightingMode.night : RoomLightingMode.day,
      daysTogether: 12,
      totalDualSyncs: 7,
    );
  }

  void toggleLighting() {
    state = state.copyWith(lightingMode: state.lightingMode == RoomLightingMode.day ? RoomLightingMode.night : RoomLightingMode.day);
  }

  String petCat() {
    if (state.petCountToday >= 3) {
      return '今天已经摸过3次啦，猫猫舒服得直呼噜';
    }
    final nextMood = (state.cat.mood + 3).clamp(0, 100);
    state = state.copyWith(cat: state.cat.copyWith(mood: nextMood), petCountToday: state.petCountToday + 1);
    return '摸摸头成功，心情 +3';
  }

  String feedCat(String itemId, String note) {
    if (state.cat.satiety >= 100) {
      return '猫猫已经吃饱啦，食物退回共享背包';
    }
    final invIdx = state.inventory.indexWhere((e) => e.itemId == itemId);
    if (invIdx < 0 || state.inventory[invIdx].quantity <= 0) {
      return '背包里没有这份食物了，先去商店买点吧';
    }
    final shopItem = state.shopCatalog.firstWhere((e) => e.id == itemId);
    final updatedInv = [...state.inventory];
    updatedInv[invIdx] = updatedInv[invIdx].copyWith(quantity: updatedInv[invIdx].quantity - 1);

    final expBonus = state.cat.mood >= 80 ? (shopItem.expDelta * 12) ~/ 10 : shopItem.expDelta;
    var level = state.cat.level;
    var exp = state.cat.exp + expBonus;
    while (exp >= level * 30) {
      exp -= level * 30;
      level++;
    }
    final stage = level >= 31 ? 4 : level >= 16 ? 3 : level >= 6 ? 2 : 1;
    final nextSatiety = (state.cat.satiety + shopItem.satietyDelta).clamp(0, 100);
    final nextMood = (state.cat.mood + shopItem.moodDelta).clamp(0, 100);
    final visualStatus = nextSatiety <= 0 ? 'hiding_box' : nextSatiety <= 20 ? 'hungry_alert' : nextSatiety < 60 ? 'peckish' : 'energetic';

    final now = DateTime.now();
    final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final trimmed = note.trim().isEmpty ? '乖乖吃饭长高高' : note.trim();

    state = state.copyWith(
      cat: state.cat.copyWith(level: level, stage: stage, exp: exp, nextLevelExp: level * 30, satiety: nextSatiety, mood: nextMood, visualStatus: visualStatus),
      self: state.self.copyWith(todayFeedCount: state.self.todayFeedCount + 1),
      inventory: updatedInv,
      feedLogs: [FeedingLogEntry(fedByName: state.self.nickname, itemName: shopItem.name, note: trimmed, timeLabel: timeStr), ...state.feedLogs],
    );
    return '投喂${shopItem.name}成功！经验 +$expBonus';
  }

  String buyItem(String itemId) {
    final item = state.shopCatalog.firstWhere((e) => e.id == itemId);
    if (state.self.coins < item.price) {
      return '金币不够，先专注一个番茄钟赚点吧';
    }
    final updatedInv = [...state.inventory];
    final idx = updatedInv.indexWhere((e) => e.itemId == itemId);
    if (idx >= 0) {
      if (item.category == 'decor') return '这项小屋装扮已经拥有了';
      updatedInv[idx] = updatedInv[idx].copyWith(quantity: updatedInv[idx].quantity + 1);
    } else {
      updatedInv.add(InventoryItem(itemId: item.id, itemName: item.name, category: item.category, quantity: 1, isEquipped: item.category == 'decor', purchasedByName: state.self.nickname));
    }
    state = state.copyWith(self: state.self.copyWith(coins: state.self.coins - item.price), inventory: updatedInv);
    return '已购买 ${item.name}';
  }

  void toggleEquipDecor(String itemId) {
    final updatedInv = state.inventory.map((e) => (e.itemId == itemId && e.category == 'decor') ? e.copyWith(isEquipped: !e.isEquipped) : e).toList();
    state = state.copyWith(inventory: updatedInv);
  }

  String completeFocusSession({required int minutes, required bool dualSync}) {
    final earned = dualSync ? (minutes * 3) ~/ 2 : minutes;
    final drain = (minutes * 12) ~/ 25;
    final nextSatiety = (state.cat.satiety - drain).clamp(0, 100);
    final visualStatus = nextSatiety <= 0 ? 'hiding_box' : nextSatiety <= 20 ? 'hungry_alert' : nextSatiety < 60 ? 'peckish' : 'energetic';
    state = state.copyWith(
      self: state.self.copyWith(coins: state.self.coins + earned, todayFocusMinutes: state.self.todayFocusMinutes + minutes),
      cat: state.cat.copyWith(satiety: nextSatiety, visualStatus: visualStatus),
      totalDualSyncs: dualSync ? state.totalDualSyncs + 1 : state.totalDualSyncs,
    );
    return dualSync ? '双人同频完成！获得 $earned 金币（1.5倍），猫咪饱腹 -$drain' : '专注完成！获得 $earned 金币，猫咪饱腹 -$drain';
  }

  void toggleVacationMode() => state = state.copyWith(cat: state.cat.copyWith(vacationActive: !state.cat.vacationActive));
  void requestUnbind() => state = state.copyWith(unbindCooling: !state.unbindCooling);
  void adoptCat(String catName, String breed) => state = state.copyWith(cat: CatState(id: state.cat.id, name: catName, breed: breed, stage: 1, level: 1, exp: 0, nextLevelExp: 30, satiety: 80, mood: 80, visualStatus: 'energetic'), isPaired: false);
  void completePairing(String code) {
    if (code.trim().isEmpty) return;
    state = state.copyWith(inviteCode: code.trim().toUpperCase(), isPaired: true);
  }
}

final appControllerProvider = StateNotifierProvider<AppController, AppViewState>((ref) => AppController());

class FocusTimerState {
  const FocusTimerState({this.targetMinutes = 25, this.remainingSeconds = 25 * 60, this.isRunning = false, this.selectedTag = '学习', this.selectedNoise = '关闭'});
  final int targetMinutes;
  final int remainingSeconds;
  final bool isRunning;
  final String selectedTag;
  final String selectedNoise;

  FocusTimerState copyWith({int? targetMinutes, int? remainingSeconds, bool? isRunning, String? selectedTag, String? selectedNoise}) {
    return FocusTimerState(targetMinutes: targetMinutes ?? this.targetMinutes, remainingSeconds: remainingSeconds ?? this.remainingSeconds, isRunning: isRunning ?? this.isRunning, selectedTag: selectedTag ?? this.selectedTag, selectedNoise: selectedNoise ?? this.selectedNoise);
  }
}

class FocusTimerNotifier extends StateNotifier<FocusTimerState> {
  FocusTimerNotifier() : super(const FocusTimerState());
  Timer? _timer;

  void selectPreset(int minutes) {
    if (state.isRunning) return;
    state = state.copyWith(targetMinutes: minutes, remainingSeconds: minutes * 60);
  }

  void selectTag(String tag) => state = state.copyWith(selectedTag: tag);
  void selectNoise(String noise) => state = state.copyWith(selectedNoise: noise);

  void start(void Function() onComplete) {
    _timer?.cancel();
    state = state.copyWith(isRunning: true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.remainingSeconds <= 1) {
        _timer?.cancel();
        state = state.copyWith(isRunning: false, remainingSeconds: state.targetMinutes * 60);
        onComplete();
      } else {
        state = state.copyWith(remainingSeconds: state.remainingSeconds - 1);
      }
    });
  }

  void abort() {
    _timer?.cancel();
    state = state.copyWith(isRunning: false, remainingSeconds: state.targetMinutes * 60);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final focusTimerProvider = StateNotifierProvider<FocusTimerNotifier, FocusTimerState>((ref) => FocusTimerNotifier());
