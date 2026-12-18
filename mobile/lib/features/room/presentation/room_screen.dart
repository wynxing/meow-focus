// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import 'widgets/cat_room_stage.dart';

class RoomScreen extends ConsumerWidget {
  const RoomScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [BoxShadow(color: AppTheme.lavenderShadow.withValues(alpha: 0.45), blurRadius: 12, offset: const Offset(0, 4))],
                ),
                child: Row(
                  children: [
                    CircleAvatar(radius: 17, backgroundColor: AppTheme.dustyPeach.withValues(alpha: 0.25), child: const Text('🐱')),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.favorite_rounded, color: AppTheme.dustyPeach, size: 16)),
                    CircleAvatar(radius: 17, backgroundColor: AppTheme.sageGreen.withValues(alpha: 0.3), child: const Text('🐾')),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            state.hasAdoptedCat
                                ? '${state.cat.name} · ${state.cat.stageLabel} Lv.${state.cat.level}'
                                : '尚未领养猫咪 · 先去挑一只吧',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppTheme.cocoaText),
                          ),
                          Row(
                            children: [
                              if (state.partner.isFocusingNow)
                                Container(width: 7, height: 7, margin: const EdgeInsets.only(right: 5), decoration: const BoxDecoration(color: AppTheme.sageGreen, shape: BoxShape.circle)),
                              Flexible(
                                child: Text(
                                  state.hasAdoptedCat
                                      ? 'TA 今日专注 ${state.partner.todayFocusMinutes}m'
                                      : '个人专注金币会一直保留哦',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, color: AppTheme.warmPencilLine),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: controller.toggleLighting,
                      tooltip: '切换昼夜氛围',
                      icon: Icon(state.lightingMode == RoomLightingMode.night ? Icons.nights_stay_rounded : Icons.wb_sunny_rounded, size: 20, color: AppTheme.cocoaText),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: AppTheme.honeyGold.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [const Text('🪙', style: TextStyle(fontSize: 13)), const SizedBox(width: 4), Text('${state.self.coins}', style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.cocoaText))]),
                    ),
                  ],
                ),
              ),
              if (state.isOnline && !state.isPaired)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Material(
                    color: AppTheme.honeyGold.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(14),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.link_rounded, size: 18, color: AppTheme.cocoaText),
                      title: Text(
                        state.inviteCode.isEmpty
                            ? '尚未领养猫咪，先去挑选品种生成邀请码'
                            : '单人过渡中 · 邀请码：${state.inviteCode}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      trailing: TextButton(
                        onPressed: () => context.go('/pairing'),
                        child: const Text('去配对'),
                      ),
                    ),
                  ),
                ),
              if (state.hasAdoptedCat && state.cat.satiety <= 20)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Material(
                    color: AppTheme.dustyPeach.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(14),
                    child: ListTile(
                      dense: true,
                      leading: const Text('🐟', style: TextStyle(fontSize: 18)),
                      title: Text(
                        state.cat.satiety <= 0
                            ? '${state.cat.name} 饿到躲进纸箱啦，喂一口小鱼干哄好它'
                            : '${state.cat.name} 肚子咕噜叫了（饱腹 ${state.cat.satiety}%）',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      trailing: TextButton(
                        onPressed: () => _openFeedSheet(context, ref),
                        child: const Text('去喂食'),
                      ),
                    ),
                  ),
                ),
              if (state.showWelcomeGuide)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Material(
                    color: AppTheme.creamPaper,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: AppTheme.warmPencilLine.withValues(alpha: 0.25)),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.tips_and_updates_rounded, size: 18, color: AppTheme.honeyGold),
                      title: const Text(
                        '小提示：专注赚金币买粮，点小猫摸头加心情，点右下角便签可投喂留言',
                        style: TextStyle(fontSize: 11, color: AppTheme.cocoaText),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: controller.dismissWelcomeGuide,
                      ),
                    ),
                  ),
                ),
              if (state.lastRealtimeNotice != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Material(
                    color: AppTheme.sageGreen.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(14),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.notifications_active_rounded, size: 18, color: AppTheme.cocoaText),
                      title: Text(state.lastRealtimeNotice!, style: const TextStyle(fontSize: 12)),
                      trailing: IconButton(
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: controller.clearRealtimeNotice,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              if (state.hasAdoptedCat) ...[
                Row(
                  children: [
                    Expanded(child: _StatPill(icon: Icons.set_meal_rounded, label: '饱腹度', value: state.cat.satiety, barColor: AppTheme.dustyPeach)),
                    const SizedBox(width: 12),
                    Expanded(child: _StatPill(icon: Icons.favorite_rounded, label: '心情', value: state.cat.mood, barColor: AppTheme.honeyGold)),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: CatRoomStage(
                      cat: state.cat,
                      actionState: state.currentCatAction,
                      lightingMode: state.lightingMode,
                      latestNote: state.latestNote,
                      showStarryWall: state.isDecorEquipped('decor_starry_wall'),
                      showSunflowerBed: state.isDecorEquipped('decor_sunflower_bed'),
                      showFeatherToy: state.isDecorEquipped('toy_feather'),
                      onTapCat: () async {
                        final msg = await controller.petCat();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                      },
                      onTapBowl: () => _openFeedSheet(context, ref),
                    ),
                  ),
                ),
              ] else
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('🏡', style: TextStyle(fontSize: 44)),
                            const SizedBox(height: 12),
                            const Text(
                              '小屋正在等第一位毛茸茸住客',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.cocoaText),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '你可以先点下方开始专注攒金币，也可以马上去挑一只猫咪品种并生成配对码邀请另一半。',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: AppTheme.warmPencilLine),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => context.go('/pairing'),
                              icon: const Icon(Icons.pets_rounded),
                              label: const Text('去领养或配对'),
                            ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      onPressed: () => context.go('/focus'),
                      style: FilledButton.styleFrom(backgroundColor: AppTheme.dustyPeach, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
                      icon: const Icon(Icons.hourglass_bottom_rounded),
                      label: const Text('开始专注', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      onPressed: state.hasAdoptedCat
                          ? () => _openFeedSheet(context, ref)
                          : () => context.go('/pairing'),
                      style: OutlinedButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.9), foregroundColor: AppTheme.cocoaText, side: BorderSide(color: AppTheme.toastedOak.withValues(alpha: 0.5)), padding: const EdgeInsets.symmetric(vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
                      icon: Icon(state.hasAdoptedCat ? Icons.rice_bowl_rounded : Icons.link_rounded, size: 20),
                      label: Text(state.hasAdoptedCat ? '喂食' : '去领养', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }

  void _openFeedSheet(BuildContext context, WidgetRef ref) {
    final state = ref.read(appControllerProvider);
    final foodItems = state.inventory.where((e) => (e.category == 'staple' || e.category == 'snack') && e.quantity > 0).toList();
    final noteCtrl = TextEditingController();
    var isFeeding = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.creamPaper,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('选择共享背包食物投喂', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.cocoaText)),
              const SizedBox(height: 12),
              TextField(controller: noteCtrl, maxLength: 20, decoration: InputDecoration(hintText: '顺手给 TA 留句小黑板便签（选填）', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
              const SizedBox(height: 8),
              if (foodItems.isEmpty)
                const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('共享背包空了，先去商店买点口粮吧'))
              else
                ...foodItems.map((item) {
                      final iconAsset = AssetManifest.itemIconAsset(item.itemId);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: AppTheme.linenWall,
                          child: iconAsset != null
                              ? Image.asset(
                                  iconAsset,
                                  width: 28,
                                  height: 28,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Text('🐟'),
                                )
                              : const Text('🐟'),
                        ),
                        title: Text('${item.itemName} (库存 ${item.quantity})'),
                        trailing: FilledButton(
                          onPressed: isFeeding
                              ? null
                              : () async {
                                  setSheetState(() => isFeeding = true);
                                  final msg = await ref.read(appControllerProvider.notifier).feedCat(item.itemId, noteCtrl.text);
                                  if (!ctx.mounted || !context.mounted) return;
                                  Navigator.pop(ctx);
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                                },
                          child: Text(isFeeding ? '投喂中' : '投喂'),
                        ),
                      );
                    }),
            ],
          ),
        ),
      ),
    ).whenComplete(noteCtrl.dispose);
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.icon, required this.label, required this.value, required this.barColor});
  final IconData icon;
  final String label;
  final int value;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: AppTheme.lavenderShadow.withValues(alpha: 0.35), blurRadius: 8, offset: const Offset(0, 3))]),
      child: Row(
        children: [
          Icon(icon, size: 18, color: barColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)), Text('$value%', style: const TextStyle(fontSize: 11, color: AppTheme.warmPencilLine))]),
                const SizedBox(height: 5),
                ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: value / 100, minHeight: 7, backgroundColor: AppTheme.linenWall, valueColor: AlwaysStoppedAnimation(barColor))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
