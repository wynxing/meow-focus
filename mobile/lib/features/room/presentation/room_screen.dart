// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';
import '../../couple/presentation/growth_memories_sheet.dart';
import 'widgets/cat_room_stage.dart';
import 'widgets/room_wardrobe_sheet.dart';

class RoomScreen extends ConsumerWidget {
  const RoomScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final compactHeader = MediaQuery.sizeOf(context).width < 375 ||
        MediaQuery.textScalerOf(context).scale(12.5) > 15;

    return Scaffold(
      backgroundColor: AppTheme.risoPaper,
      body: Stack(
        children: [
          Positioned.fill(
            child: state.hasAdoptedCat
                ? CatRoomStage(
                    cat: state.cat,
                    actionState: state.currentCatAction,
                    lightingMode: state.lightingMode,
                    latestNote: state.latestNote,
                    showStarryWall: state.isDecorEquipped('decor_starry_wall'),
                    showSunflowerBed: state.isDecorEquipped('decor_sunflower_bed'),
                    showFeatherToy: state.isDecorEquipped('toy_feather'),
                    showSunnyWindow: state.isDecorEquipped('decor_window'),
                    onTapCat: () async {
                      final msg = await controller.petCat();
                      if (!context.mounted || msg.isEmpty) return;
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
                    },
                    onTapBowl: () => _openFeedSheet(context, ref),
                  )
                : _EmptyRoomBackdrop(lightingMode: state.lightingMode),
          ),
          SafeArea(
            minimum: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: InkTag(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const RisoGlyph(RisoGlyphKind.paw, size: 16),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  state.hasAdoptedCat
                                      ? (compactHeader
                                          ? '${state.cat.name} Lv.${state.cat.level}'
                                          : '${state.cat.name} · ${state.cat.stageLabel} Lv.${state.cat.level}')
                                      : '还没有领养猫咪',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'MeowSans', fontWeight: FontWeight.w700, fontSize: 12.5, color: AppTheme.risoInk),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (state.hasAdoptedCat) ...[
                      const SizedBox(width: 8),
                      PaperButton(
                        key: const ValueKey('room-wardrobe-open'),
                        height: 36,
                        fontSize: 12,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        primary: false,
                        label: '装扮',
                        onPressed: () => showRoomWardrobe(context),
                      ),
                    ],
                    const SizedBox(width: 8),
                    PaperIconButton(
                      tooltip: '切换昼夜氛围',
                      size: 40,
                      onPressed: controller.toggleLighting,
                      child: RisoGlyph(
                        state.lightingMode == RoomLightingMode.night ? RisoGlyphKind.moon : RisoGlyphKind.sun,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkTag(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const RisoGlyph(RisoGlyphKind.coin, size: 20),
                          const SizedBox(width: 5),
                          Text('${state.self.coins}', style: const TextStyle(fontFamily: 'MeowSans', fontWeight: FontWeight.w700, fontSize: 13, color: AppTheme.risoInk)),
                        ],
                      ),
                    ),
                  ],
                ),
                if (state.hasAdoptedCat &&
                    (state.partner.isFocusingNow || state.catSurprises != null))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        if (state.partner.isFocusingNow)
                          Expanded(
                            flex: 4,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: InkTag(
                                color: AppTheme.risoPowderBlue.withValues(alpha: 0.9),
                                child: Text(
                                  'TA 今日专注 ${state.partner.todayFocusMinutes}m',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                                ),
                              ),
                            ),
                          ),
                        if (state.catSurprises != null) ...[
                          if (state.partner.isFocusingNow) const SizedBox(width: 8),
                          // Keep the latest verified discovery in the HUD, not
                          // over the tappable cat, bed or floor toy.
                          Expanded(
                            flex: 5,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: PaperButton(
                                key: const ValueKey('room-surprises-open'),
                                height: 26,
                                fontSize: 11,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                primary: false,
                                label: state.latestCatSurprise == null
                                    ? '猫咪小礼物'
                                    : '小礼物 · ${state.latestCatSurprise!.title}',
                                icon: const RisoGlyph(RisoGlyphKind.heart, size: 16),
                                onPressed: () => showGrowthMemoriesSheet(context),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (state.hasAdoptedCat)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(child: _StatTag(kind: RisoGlyphKind.fish, label: '饱腹度', value: state.cat.satiety, fillColor: AppTheme.risoTerracotta)),
                        const SizedBox(width: 8),
                        Expanded(child: _StatTag(kind: RisoGlyphKind.paw, label: '心情', value: state.cat.mood, fillColor: AppTheme.risoPowderBlue)),
                      ],
                    ),
                  ),
                if (state.isOnline && !state.isPaired && state.inviteCode.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _RoomBanner(
                      text: state.inviteCode.isEmpty ? '还没领养猫咪' : '邀请码 ${state.inviteCode}',
                      actionLabel: '去配对',
                      onAction: () => context.push('/pairing'),
                      tint: AppTheme.risoPaper,
                    ),
                  ),
                if (state.hasAdoptedCat && state.cat.satiety <= 20)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _RoomBanner(
                      text: state.cat.satiety <= 0 ? '${state.cat.name} 饿得躲进纸箱了' : '${state.cat.name} 肚子咕噜叫了',
                      actionLabel: '去喂食',
                      onAction: () => _openFeedSheet(context, ref),
                      tint: const Color(0xFFF2D2C2),
                    ),
                  ),
                if (state.showWelcomeGuide)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _RoomBanner(
                      text: '小提示：专注赚金币买粮，摸摸猫加心情，点食碗投喂',
                      actionLabel: '知道了',
                      onAction: controller.dismissWelcomeGuide,
                      tint: AppTheme.risoPaper,
                    ),
                  ),
                if (state.lastRealtimeNotice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _RoomBanner(
                      text: state.lastRealtimeNotice!,
                      actionLabel: '好',
                      onAction: controller.clearRealtimeNotice,
                      tint: AppTheme.risoPowderBlue.withValues(alpha: 0.75),
                    ),
                  ),
                const Spacer(),
                if (!state.hasAdoptedCat)
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: InkPanel(
                          padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const RisoGlyph(RisoGlyphKind.paw, size: 40),
                              const SizedBox(height: 12),
                              const Text(
                                '小屋正在等第一位毛茸茸住客',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontFamily: 'MeowSans', fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                '先挑一只小猫，或者开始专注攒金币',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontFamily: 'MeowSans', fontSize: 12, color: AppTheme.risoInk),
                              ),
                              const SizedBox(height: 16),
                              PaperButton(
                                label: '去领养或配对',
                                primary: true,
                                onPressed: () => context.push('/pairing'),
                                icon: const RisoGlyph(RisoGlyphKind.paw, size: 18, color: AppTheme.risoPaper),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (state.hasAdoptedCat) const Spacer(),
                if (state.hasAdoptedCat)
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: PaperButton(
                          expand: true,
                          label: '开始专注',
                          onPressed: () => context.go('/focus'),
                          icon: const RisoGlyph(RisoGlyphKind.hourglass, size: 20, color: AppTheme.risoPaper),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: PaperButton(
                          expand: true,
                          primary: false,
                          label: '喂食',
                          onPressed: () => _openFeedSheet(context, ref),
                          icon: const RisoGlyph(RisoGlyphKind.bowl, size: 20),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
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
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 12, right: 12, bottom: MediaQuery.of(ctx).viewInsets.bottom + 12),
          child: InkPanel(
            radius: 24,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: SizedBox(
                    width: 46,
                    height: 5,
                    child: DecoratedBox(decoration: BoxDecoration(color: AppTheme.risoWarmGrey, borderRadius: BorderRadius.all(Radius.circular(4)))),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('喂食', style: TextStyle(fontFamily: 'MeowSans', fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.risoInk)),
                if (ref.read(appControllerProvider.notifier).hasPendingSharedAction)
                  TextButton(
                    onPressed: isFeeding ? null : () async {
                      setSheetState(() => isFeeding = true);
                      final msg = await ref.read(appControllerProvider.notifier).confirmPendingSharedAction();
                      if (!ctx.mounted) return;
                      setSheetState(() => isFeeding = false);
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(msg)));
                    },
                    child: const Text('确认或重试上一笔'),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLength: 20,
                  style: const TextStyle(fontFamily: 'MeowSans', fontSize: 14, color: AppTheme.risoInk),
                  decoration: InputDecoration(
                    hintText: '给 TA 留句话（选填）',
                    counterText: '',
                    filled: true,
                    fillColor: const Color(0xFFFBF8EF),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppTheme.risoInk, width: 1.4),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppTheme.risoTerracottaDeep, width: 1.8),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (foodItems.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Text('背包空了，去商店买点口粮', style: TextStyle(fontFamily: 'MeowSans', color: AppTheme.risoInk)))
                else
                  ...foodItems.map((item) {
                    final iconAsset = AssetManifest.v2ItemIconAsset(item.itemId) ?? AssetManifest.itemIconAsset(item.itemId);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFBF8EF),
                              shape: BoxShape.circle,
                              border: Border.all(color: AppTheme.risoInk, width: 1.3),
                            ),
                            child: iconAsset != null
                                ? Image.asset(iconAsset, width: 30, height: 30, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const RisoGlyph(RisoGlyphKind.fish, size: 24))
                                : const RisoGlyph(RisoGlyphKind.fish, size: 24),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${item.itemName} ×${item.quantity}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                            ),
                          ),
                          const SizedBox(width: 8),
                          PaperButton(
                            label: isFeeding ? '投喂中' : '投喂',
                            height: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            onPressed: isFeeding
                                ? null
                                : () async {
                                    setSheetState(() => isFeeding = true);
                                    final msg = await ref.read(appControllerProvider.notifier).feedCat(item.itemId, noteCtrl.text);
                                    if (!ctx.mounted || !context.mounted) return;
                                    Navigator.pop(ctx);
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
                                  },
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(noteCtrl.dispose);
  }
}

/// 还没有猫时也用满屏场景板托底，避免页面露出一块空白。
class _EmptyRoomBackdrop extends StatelessWidget {
  const _EmptyRoomBackdrop({required this.lightingMode});
  final RoomLightingMode lightingMode;

  @override
  Widget build(BuildContext context) {
    final scene = SizedBox(
      width: 1152,
      height: 2048,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(AssetManifest.v2HomeBackground, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: AppTheme.risoPaper)),
          const PaperGrain(opacity: 0.42),
        ],
      ),
    );
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        alignment: Alignment.center,
        child: lightingMode == RoomLightingMode.night
            ? ColorFiltered(
                colorFilter: const ColorFilter.matrix([
                  0.66, 0, 0, 0, 14,
                  0, 0.62, 0, 0, 16,
                  0, 0, 0.72, 0, 36,
                  0, 0, 0, 1, 0,
                ]),
                child: scene,
              )
            : scene,
      ),
    );
  }
}

class _StatTag extends StatelessWidget {
  const _StatTag({required this.kind, required this.label, required this.value, required this.fillColor});
  final RisoGlyphKind kind;
  final String label;
  final int value;
  final Color fillColor;

  @override
  Widget build(BuildContext context) {
    final ratio = (value.clamp(0, 100)) / 100.0;
    return InkTag(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          RisoGlyph(kind, size: 16),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk)),
          const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 6,
                child: Stack(
                  children: [
                    const Positioned.fill(child: ColoredBox(color: AppTheme.risoWarmGrey)),
                    FractionallySizedBox(
                      widthFactor: ratio,
                      alignment: Alignment.centerLeft,
                      child: ColoredBox(color: fillColor),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text('$value', style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.risoInk)),
        ],
      ),
    );
  }
}

class _RoomBanner extends StatelessWidget {
  const _RoomBanner({required this.text, required this.actionLabel, required this.onAction, required this.tint});
  final String text;
  final String actionLabel;
  final VoidCallback onAction;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return InkPanel(
      color: tint,
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shadowOffset: const Offset(2, 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onAction,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.risoPaper,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.risoInk, width: 1.2),
              ),
              child: Text(
                actionLabel,
                style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
