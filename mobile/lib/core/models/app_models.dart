class CatState {
  const CatState({
    required this.id,
    required this.name,
    required this.breed,
    required this.stage,
    required this.level,
    required this.exp,
    required this.nextLevelExp,
    required this.satiety,
    required this.mood,
    required this.visualStatus,
    this.vacationActive = false,
  });

  final int id;
  final String name;
  final String breed;
  final int stage;
  final int level;
  final int exp;
  final int nextLevelExp;
  final int satiety;
  final int mood;
  final String visualStatus;
  final bool vacationActive;

  String get stageLabel {
    switch (stage) {
      case 4:
        return '成年期';
      case 3:
        return '贴心期';
      case 2:
        return '顽皮期';
      default:
        return '奶团期';
    }
  }

  CatState copyWith({
    int? stage,
    int? level,
    int? exp,
    int? nextLevelExp,
    int? satiety,
    int? mood,
    String? visualStatus,
    bool? vacationActive,
  }) {
    return CatState(
      id: id,
      name: name,
      breed: breed,
      stage: stage ?? this.stage,
      level: level ?? this.level,
      exp: exp ?? this.exp,
      nextLevelExp: nextLevelExp ?? this.nextLevelExp,
      satiety: satiety ?? this.satiety,
      mood: mood ?? this.mood,
      visualStatus: visualStatus ?? this.visualStatus,
      vacationActive: vacationActive ?? this.vacationActive,
    );
  }

  factory CatState.fromJson(Map<String, dynamic> json) {
    return CatState(
      id: (json['id'] as num?)?.toInt() ?? 1,
      name: json['name'] as String? ?? '小橘',
      breed: json['breed'] as String? ?? 'orange',
      stage: (json['stage'] as num?)?.toInt() ?? 1,
      level: (json['level'] as num?)?.toInt() ?? 1,
      exp: (json['exp'] as num?)?.toInt() ?? 0,
      nextLevelExp: (json['next_level_exp'] as num?)?.toInt() ?? 30,
      satiety: (json['satiety'] as num?)?.toInt() ?? 80,
      mood: (json['mood'] as num?)?.toInt() ?? 80,
      visualStatus: json['visual_status'] as String? ?? 'energetic',
      vacationActive: _isFutureTimestamp(json['vacation_mode_until']),
    );
  }

  static bool _isFutureTimestamp(Object? raw) {
    if (raw is! String || raw.isEmpty) return false;
    final dt = DateTime.tryParse(raw);
    return dt != null && dt.toUtc().isAfter(DateTime.now().toUtc());
  }
}

class PartnerSummary {
  const PartnerSummary({
    required this.userId,
    required this.nickname,
    required this.coins,
    required this.todayFocusMinutes,
    required this.todayFeedCount,
    required this.isFocusingNow,
  });

  final int userId;
  final String nickname;
  final int coins;
  final int todayFocusMinutes;
  final int todayFeedCount;
  final bool isFocusingNow;

  PartnerSummary copyWith({
    int? coins,
    int? todayFocusMinutes,
    int? todayFeedCount,
    bool? isFocusingNow,
  }) {
    return PartnerSummary(
      userId: userId,
      nickname: nickname,
      coins: coins ?? this.coins,
      todayFocusMinutes: todayFocusMinutes ?? this.todayFocusMinutes,
      todayFeedCount: todayFeedCount ?? this.todayFeedCount,
      isFocusingNow: isFocusingNow ?? this.isFocusingNow,
    );
  }

  factory PartnerSummary.fromJson(Map<String, dynamic> json) {
    return PartnerSummary(
      userId: (json['user_id'] as num?)?.toInt() ?? 0,
      nickname: json['nickname'] as String? ?? '搭档',
      coins: (json['coins'] as num?)?.toInt() ?? 0,
      todayFocusMinutes: (json['today_focus_minutes'] as num?)?.toInt() ?? 0,
      todayFeedCount: (json['today_feed_count'] as num?)?.toInt() ?? 0,
      isFocusingNow: json['is_focusing_now'] as bool? ?? false,
    );
  }
}

class ShopItem {
  const ShopItem({
    required this.id,
    required this.category,
    required this.name,
    required this.description,
    required this.price,
    required this.satietyDelta,
    required this.expDelta,
    required this.moodDelta,
  });

  final String id;
  final String category;
  final String name;
  final String description;
  final int price;
  final int satietyDelta;
  final int expDelta;
  final int moodDelta;

  factory ShopItem.fromJson(Map<String, dynamic> json) {
    return ShopItem(
      id: json['id'] as String,
      category: json['category'] as String,
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      price: (json['price'] as num).toInt(),
      satietyDelta: (json['satiety_delta'] as num?)?.toInt() ?? 0,
      expDelta: (json['exp_delta'] as num?)?.toInt() ?? 0,
      moodDelta: (json['mood_delta'] as num?)?.toInt() ?? 0,
    );
  }
}

class InventoryItem {
  const InventoryItem({
    required this.itemId,
    required this.itemName,
    required this.category,
    required this.quantity,
    required this.isEquipped,
    this.purchasedByName,
  });

  final String itemId;
  final String itemName;
  final String category;
  final int quantity;
  final bool isEquipped;
  final String? purchasedByName;

  InventoryItem copyWith({int? quantity, bool? isEquipped}) {
    return InventoryItem(
      itemId: itemId,
      itemName: itemName,
      category: category,
      quantity: quantity ?? this.quantity,
      isEquipped: isEquipped ?? this.isEquipped,
      purchasedByName: purchasedByName,
    );
  }

  factory InventoryItem.fromJson(Map<String, dynamic> json) {
    return InventoryItem(
      itemId: json['item_id'] as String? ?? '',
      itemName: json['item_name'] as String? ?? '',
      category: json['category'] as String? ?? 'staple',
      quantity: (json['quantity'] as num?)?.toInt() ?? 0,
      isEquipped: json['is_equipped'] as bool? ?? false,
    );
  }
}

class FeedingLogEntry {
  const FeedingLogEntry({
    required this.fedByName,
    required this.itemName,
    required this.note,
    required this.timeLabel,
  });

  final String fedByName;
  final String itemName;
  final String note;
  final String timeLabel;

  factory FeedingLogEntry.fromJson(Map<String, dynamic> json) {
    var timeStr = '';
    final rawCreated = json['created_at'] as String?;
    if (rawCreated != null && rawCreated.isNotEmpty) {
      final parsed = DateTime.tryParse(rawCreated)?.toLocal();
      if (parsed != null) {
        timeStr =
            '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
      }
    }
    return FeedingLogEntry(
      fedByName: json['fed_by_name'] as String? ?? '搭档',
      itemName: json['item_name'] as String? ?? '猫粮',
      note: json['note'] as String? ?? '',
      timeLabel: timeStr.isEmpty ? '刚刚' : timeStr,
    );
  }
}
