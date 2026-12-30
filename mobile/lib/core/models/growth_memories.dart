import 'cat_surprise.dart';

/// A read-only projection of an authenticated current-household dashboard.
/// This deliberately contains no personal focus details, invite codes or coins.
enum GrowthAvailability {
  ready,
  demo,
  disconnected,
  unpaired,
  cooling,
  changed,
}

class GrowthMilestone {
  const GrowthMilestone(this.level, this.title);
  final int level;
  final String title;
}

const growthMilestones = [
  GrowthMilestone(1, '奶团期'),
  GrowthMilestone(6, '顽皮期'),
  GrowthMilestone(16, '贴心期'),
  GrowthMilestone(31, '成年期'),
];

class FeedingMemory {
  const FeedingMemory({
    required this.id,
    required this.actor,
    required this.item,
    required this.note,
    required this.createdAt,
  });
  final int id;
  final String actor;
  final String item;
  final String note;
  final DateTime createdAt;
}

class GrowthMemories {
  const GrowthMemories.unavailable(this.availability)
    : catId = null,
      catName = '',
      level = 0,
      completedDualRecords = 0,
      achieved = const [],
      recentFeeds = const [],
      catSurprises = null;

  GrowthMemories._({
    required this.catId,
    required this.catName,
    required this.level,
    required this.completedDualRecords,
    required List<GrowthMilestone> achieved,
    required List<FeedingMemory> recentFeeds,
    required this.catSurprises,
  }) : availability = GrowthAvailability.ready,
       achieved = List.unmodifiable(achieved),
       recentFeeds = List.unmodifiable(recentFeeds);

  final GrowthAvailability availability;
  final int? catId;
  final String catName;
  final int level;

  /// Count of settled focus *records* flagged as same-frequency; two people
  /// may each have one record for the same overlap. Never call this pair events.
  final int completedDualRecords;
  final List<GrowthMilestone> achieved;
  final List<FeedingMemory> recentFeeds;
  final List<CatSurprise>? catSurprises;

  GrowthMilestone? get nextMilestone {
    for (final m in growthMilestones) {
      if (m.level > level) return m;
    }
    return null;
  }

  factory GrowthMemories.fromDashboard(
    Map<String, dynamic> json, {
    required int userId,
    required int expectedPartnerId,
    required int expectedCatId,
  }) {
    final couple = json['couple'];
    final cat = json['cat'];
    final self = json['self'];
    final partner = json['partner'];
    if (couple is! Map || cat is! Map || self is! Map) {
      throw const FormatException('Invalid household dashboard');
    }
    if (couple['status'] == 'cooling') {
      return const GrowthMemories.unavailable(GrowthAvailability.cooling);
    }
    if (couple['status'] != 'active') {
      return const GrowthMemories.unavailable(GrowthAvailability.unpaired);
    }
    final coupleId = couple['id'];
    final a = couple['user_a_id'];
    final b = couple['user_b_id'];
    final catId = cat['id'];
    if (coupleId is! int ||
        coupleId <= 0 ||
        a is! int ||
        b is! int ||
        a == b ||
        catId != expectedCatId ||
        cat['couple_id'] != coupleId ||
        self['user_id'] != userId ||
        partner is! Map ||
        partner['user_id'] != expectedPartnerId ||
        !((a == userId && b == expectedPartnerId) ||
            (b == userId && a == expectedPartnerId))) {
      return const GrowthMemories.unavailable(GrowthAvailability.changed);
    }
    final name = cat['name'];
    final level = cat['level'];
    final stage = cat['stage'];
    final count = json['total_dual_syncs'];
    if (name is! String ||
        name.trim().isEmpty ||
        level is! int ||
        level < 1 ||
        count is! int ||
        count < 0) {
      throw const FormatException('Missing growth facts');
    }
    final achieved = growthMilestones.where((m) => m.level <= level).toList();
    if (stage != achieved.length) {
      throw const FormatException('Inconsistent growth stage');
    }
    final rawFeeds = json['recent_feeds'];
    // The existing dashboard may encode a nil slice as null on old servers.
    if (rawFeeds != null && rawFeeds is! List) {
      throw const FormatException('Invalid recent feeds');
    }
    final seen = <int>{};
    final feeds = <FeedingMemory>[];
    for (final raw in (rawFeeds is List ? rawFeeds : const [])) {
      if (raw is! Map ||
          raw['couple_id'] != coupleId ||
          raw['cat_id'] != catId ||
          (raw['fed_by_user_id'] != a && raw['fed_by_user_id'] != b)) {
        // Do not render any mixed-household response.
        return const GrowthMemories.unavailable(GrowthAvailability.changed);
      }
      final id = raw['id'];
      final actor = raw['fed_by_name'];
      final item = raw['item_name'];
      final note = raw['note'];
      final timestamp = raw['created_at'];
      final created = timestamp is String ? DateTime.tryParse(timestamp) : null;
      if (id is! int ||
          id <= 0 ||
          actor is! String ||
          item is! String ||
          note is! String ||
          created == null ||
          !created.isUtc) {
        throw const FormatException('Invalid feeding memory');
      }
      if (!seen.add(id)) continue;
      feeds.add(
        FeedingMemory(
          id: id,
          actor: actor,
          item: item,
          note: note,
          createdAt: created,
        ),
      );
    }
    feeds.sort((x, y) {
      final time = y.createdAt.compareTo(x.createdAt);
      return time != 0 ? time : y.id.compareTo(x.id);
    });
    return GrowthMemories._(
      catId: expectedCatId,
      catName: name,
      level: level,
      completedDualRecords: count,
      achieved: achieved,
      recentFeeds: feeds.take(5).toList(),
      catSurprises: CatSurprise.parse(json['cat_surprises']),
    );
  }
}
