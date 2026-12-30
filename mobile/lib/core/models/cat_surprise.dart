/// Only one shared collectible identity per virtual keepsake. No author, date,
/// focus duration, or reward is exposed. Unknown future kinds are ignored.
enum CatSurprise {
  leaf('leaf', '窗边的小叶子', '猫咪把一片叶子藏进小屋。'),
  feather('feather', '轻飘飘的羽毛', '猫咪叼回来一根柔软羽毛。'),
  pebble('pebble', '圆圆的小石头', '猫咪把小石头推到桌脚。'),
  blossom('blossom', '小花瓣', '猫咪在花瓣旁轻轻打盹。'),
  together('together', '双人同频纪念', '猫咪留下一对紧挨着的爪印。');

  const CatSurprise(this.id, this.title, this.story);
  final String id;
  final String title;
  final String story;

  /// Null represents an older server which does not have this feature.
  static List<CatSurprise>? parse(Object? raw) {
    if (raw == null) return null;
    if (raw is! List || raw.any((item) => item is! String)) {
      throw const FormatException('Invalid cat surprises');
    }
    final known = {for (final value in values) value.id: value};
    final unique = <CatSurprise>{};
    for (final item in raw) {
      final surprise = known[item];
      if (surprise != null) unique.add(surprise);
    }
    return List.unmodifiable(unique);
  }
}
