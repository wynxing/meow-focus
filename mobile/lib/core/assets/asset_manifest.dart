// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

enum CatActionState {
  idleNap,
  walk,
  eat,
  happyPet,
  hungryBox,
  studyCompanion,
}

enum RoomLightingMode { day, night }

class VisualSlotSpec {
  const VisualSlotSpec({
    required this.key,
    required this.label,
    this.imageAsset,
    this.riveAsset,
  });

  final String key;
  final String label;
  final String? imageAsset;
  final String? riveAsset;

  bool get hasExternalAsset => imageAsset != null || riveAsset != null;
}

class AssetManifest {
  static const Map<CatActionState, VisualSlotSpec> catSlots = {
    CatActionState.idleNap: VisualSlotSpec(key: 'cat_idle_nap', label: '打盹待机'),
    CatActionState.walk: VisualSlotSpec(key: 'cat_walk', label: '迈步走动'),
    CatActionState.eat: VisualSlotSpec(key: 'cat_eat', label: '低头干饭'),
    CatActionState.happyPet: VisualSlotSpec(key: 'cat_happy_pet', label: '蹭手撒娇'),
    CatActionState.hungryBox: VisualSlotSpec(key: 'cat_hungry_box', label: '饿肚肚钻纸箱'),
    CatActionState.studyCompanion: VisualSlotSpec(key: 'cat_study', label: '趴桌陪学'),
  };

  static const Map<String, VisualSlotSpec> decorSlots = {
    'decor_sunflower_bed': VisualSlotSpec(
      key: 'decor_sunflower_bed',
      label: '太阳花猫窝',
      imageAsset: 'assets/images/room/decor_sunflower_bed.png',
    ),
    'decor_window': VisualSlotSpec(key: 'decor_window', label: '晴天落地窗'),
    'decor_starry_wall': VisualSlotSpec(
      key: 'decor_starry_wall',
      label: '星空壁纸',
      imageAsset: 'assets/images/room/decor_starry_wall.png',
    ),
    'toy_feather': VisualSlotSpec(
      key: 'toy_feather',
      label: '羽毛逗猫棒',
      imageAsset: 'assets/images/room/toy_feather.png',
    ),
  };

  static String roomBackgroundAsset(RoomLightingMode mode) {
    return mode == RoomLightingMode.night
        ? 'assets/images/room/room_bg_night.png'
        : 'assets/images/room/room_bg_day.png';
  }

  static String? catSpriteAsset(String breed, CatActionState action) {
    if (breed != 'orange' && breed != 'calico' && breed != 'ragdoll') {
      return null;
    }
    final suffix = switch (action) {
      CatActionState.idleNap => 'idle_nap',
      CatActionState.eat => 'eat',
      CatActionState.happyPet => 'happy_pet',
      CatActionState.hungryBox => 'hungry_box',
      CatActionState.studyCompanion || CatActionState.walk => 'study',
    };
    return 'assets/images/room/cat_${breed}_$suffix.png';
  }

  static String? itemIconAsset(String itemId) {
    switch (itemId) {
      case 'staple_basic':
        return 'assets/images/room/food_kibble.png';
      case 'staple_can':
        return 'assets/images/room/food_salmon_can.png';
      case 'snack_fish':
        return 'assets/images/room/food_freeze_dried.png';
      case 'toy_feather':
        return 'assets/images/room/toy_feather.png';
      case 'decor_sunflower_bed':
        return 'assets/images/room/decor_sunflower_bed.png';
      case 'decor_starry_wall':
        return 'assets/images/room/decor_starry_wall.png';
      default:
        return null;
    }
  }

  static const String v2HomeBackground = 'assets/images/v2/home_bg_day.jpg';
  static const String v2StudyBackground = 'assets/images/v2/study_bg_night.jpg';
  static const String v2GrainTile = 'assets/images/v2/grain_tile.png';
  static const String v2SunflowerBedBack = 'assets/images/v2/decor_sunflower_bed_back.png';
  static const String v2SunflowerBedFront = 'assets/images/v2/decor_sunflower_bed_front.png';
  static const String v2OrangeRigDir = 'assets/images/v2/cats/orange_rig/';

  /// 改版后的猫咪透明母版：home = 窝里趴（捏脸摸头），study = 桌上趴（摸身体）。
  static String v2CatAsset(String breed, {required bool study}) {
    const breeds = {'orange', 'ragdoll', 'calico', 'siamese', 'british_shorthair'};
    final key = breeds.contains(breed) ? breed : 'orange';
    return 'assets/images/v2/cats/cat_${key}_${study ? 'study' : 'home'}.png';
  }

  /// 改版后的 8 个商店图标，文件名与道具 id 一一对应。
  static const Map<String, String> v2ItemIcons = {
    'staple_basic': 'assets/images/v2/icons/staple_basic.png',
    'staple_can': 'assets/images/v2/icons/staple_can.png',
    'snack_fish': 'assets/images/v2/icons/snack_fish.png',
    'snack_strip': 'assets/images/v2/icons/snack_strip.png',
    'toy_feather': 'assets/images/v2/icons/toy_feather.png',
    'decor_sunflower_bed': 'assets/images/v2/icons/decor_sunflower_bed.png',
    'decor_window': 'assets/images/v2/icons/decor_window.png',
    'decor_starry_wall': 'assets/images/v2/icons/decor_starry_wall.png',
  };

  static String? v2ItemIconAsset(String itemId) => v2ItemIcons[itemId];

  static Color breedCoatColor(String breed) {
    switch (breed) {
      case 'calico':
        return const Color(0xFFF3ECE1);
      case 'ragdoll':
        return const Color(0xFFF7F2EA);
      case 'british_shorthair':
        return const Color(0xFFB7BEC7);
      case 'siamese':
        return const Color(0xFFE7D8C3);
      case 'orange':
      default:
        return const Color(0xFFE9A970);
    }
  }

  static String breedDisplayName(String breed) {
    switch (breed) {
      case 'calico':
        return '三花猫';
      case 'ragdoll':
        return '布偶猫';
      case 'british_shorthair':
        return '英国短毛猫';
      case 'siamese':
        return '暹罗猫';
      case 'orange':
      default:
        return '中华田园橘猫';
    }
  }
}
