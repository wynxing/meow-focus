// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../core/models/cat_surprise.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';

/// The shared collection is read-only, so retrying or tapping cannot grant
/// another item. No countdown, daily task, or "missing item" pressure.
class CatSurpriseAlbum extends StatelessWidget {
  const CatSurpriseAlbum({super.key, required this.surprises});

  final List<CatSurprise> surprises;

  @override
  Widget build(BuildContext context) {
    return InkPanel(
      radius: 16,
      padding: const EdgeInsets.all(12),
      color: Color.lerp(AppTheme.risoPaper, AppTheme.risoPowderBlue, .18)!,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              RisoGlyph(RisoGlyphKind.paw, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '猫咪的小礼物',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.risoInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text('专注后的偶遇，两个人一起收藏。'),
          const SizedBox(height: 10),
          if (surprises.isEmpty)
            const Text('还没捡到小礼物。慢慢来就好。')
          else
            for (final surprise in surprises)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _KeepsakeStamp(surprise: surprise),
              ),
        ],
      ),
    );
  }
}

class _KeepsakeStamp extends StatelessWidget {
  const _KeepsakeStamp({required this.surprise});
  final CatSurprise surprise;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (surprise) {
      CatSurprise.leaf => (Icons.eco_outlined, AppTheme.risoPowderBlue),
      CatSurprise.feather => (Icons.air, AppTheme.risoPowderBlue),
      CatSurprise.pebble => (Icons.circle_outlined, AppTheme.risoWarmGrey),
      CatSurprise.blossom => (
        Icons.local_florist_outlined,
        AppTheme.risoTerracotta,
      ),
      CatSurprise.together => (Icons.pets, AppTheme.risoTerracotta),
    };
    return InkPanel(
      radius: 12,
      padding: const EdgeInsets.all(9),
      shadowOffset: const Offset(1, 2),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .45),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.risoInk),
            ),
            child: Icon(icon, color: AppTheme.risoInk, size: 24),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  surprise.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(surprise.story, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
