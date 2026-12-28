// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';
import '../../focus/presentation/focus_week_sheet.dart';
import 'growth_memories_sheet.dart';
import 'shared_goal_sheet.dart';
import 'quiet_note_sheet.dart';

class CoupleScreen extends ConsumerStatefulWidget {
  const CoupleScreen({super.key});

  @override
  ConsumerState<CoupleScreen> createState() => _CoupleScreenState();
}

class _CoupleScreenState extends ConsumerState<CoupleScreen> {
  bool _actionBusy = false;

  Future<bool> _confirmUnbind(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 26),
        child: SingleChildScrollView(
          child: InkPanel(
            radius: 22,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '确认发起解绑？',
                  style: TextStyle(fontFamily: 'MeowSans', fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                ),
                const SizedBox(height: 10),
                const Text(
                  '发起后将进入 24 小时冷静期，期间双方随时可以撤销；冷静期结束后猫咪将封存入纪念相册，个人专注记录与金币保留。',
                  style: TextStyle(fontFamily: 'MeowSans', fontSize: 13, height: 1.45, color: AppTheme.risoInk),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: PaperButton(
                        primary: false,
                        expand: true,
                        height: 44,
                        fontSize: 13.5,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        label: '先不解绑',
                        onPressed: () => Navigator.of(ctx).pop(false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PaperButton(
                        expand: true,
                        height: 44,
                        fontSize: 13.5,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        label: '发起解绑',
                        onPressed: () => Navigator.of(ctx).pop(true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return confirmed ?? false;
  }

  Future<bool> _confirmVacation(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 26),
        child: SingleChildScrollView(
          child: InkPanel(
            radius: 22,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '开启假期小窝？',
                  style: TextStyle(fontFamily: 'MeowSans', fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                ),
                const SizedBox(height: 10),
                const Text(
                  '48 小时内猫猫不会掉饱腹度，可以安心出差或闭关。',
                  style: TextStyle(fontFamily: 'MeowSans', fontSize: 13, height: 1.45, color: AppTheme.risoInk),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: PaperButton(
                        primary: false,
                        expand: true,
                        height: 44,
                        fontSize: 13.5,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        label: '取消',
                        onPressed: () => Navigator.of(ctx).pop(false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PaperButton(
                        expand: true,
                        height: 44,
                        fontSize: 13.5,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        label: '开启',
                        onPressed: () => Navigator.of(ctx).pop(true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final hasCoupleOrCat = !state.isOnline || state.isPaired || state.inviteCode.isNotEmpty;

    return Scaffold(
      backgroundColor: AppTheme.risoPaper,
      body: Stack(
        children: [
          const Positioned.fill(child: PaperGrain(opacity: 0.35)),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '我们的小屋记录',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontFamily: 'MeowSans', fontSize: 19, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                          ),
                          const SizedBox(height: 6),
                          InkTag(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            color: state.isOnline
                                ? AppTheme.risoPowderBlue.withValues(alpha: 0.85)
                                : AppTheme.risoPaper,
                            child: Text(
                              state.isOnline ? '在线同步' : '本地演示',
                              style: const TextStyle(fontFamily: 'MeowSans', fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (state.isOnline) ...[
                      PaperIconButton(
                        tooltip: '刷新最新数据',
                        size: 34,
                        onPressed: _actionBusy
                            ? null
                            : () async {
                                final ok = await controller.syncFromServer();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(ok ? '已从后端同步最新状态' : '当前未配对或网络异常')),
                                );
                              },
                        child: const RisoGlyph(RisoGlyphKind.refresh, size: 18),
                      ),
                      const SizedBox(width: 8),
                    ],
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => context.push('/pairing'),
                      child: InkTag(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: const Text(
                          '配对设置',
                          style: TextStyle(fontFamily: 'MeowSans', fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                InkPanel(
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(child: _metric('共养天数', '${state.daysTogether}天')),
                      Expanded(child: _metric('双人同频', '${state.totalDualSyncs}次')),
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: state.inviteCode.isEmpty
                              ? null
                              : () async {
                                  await Clipboard.setData(ClipboardData(text: state.inviteCode));
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('已复制配对码：${state.inviteCode}')),
                                  );
                                },
                          child: _metric(
                            state.inviteCode.isEmpty ? '配对码' : '配对码(点击复制)',
                            state.inviteCode.isEmpty ? '未领养' : state.inviteCode,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _partnerCard(
                        name: '${state.self.nickname}（我）',
                        focusMin: state.self.todayFocusMinutes,
                        feedCount: state.self.todayFeedCount,
                        tint: AppTheme.risoPowderBlue,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _partnerCard(
                        name: state.partner.nickname,
                        focusMin: state.partner.todayFocusMinutes,
                        feedCount: state.partner.todayFeedCount,
                        tint: AppTheme.risoTerracotta,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PaperButton(
                  expand: true,
                  primary: false,
                  height: 38,
                  label: '我的七日专注',
                  icon: const RisoGlyph(RisoGlyphKind.timer, size: 17),
                  onPressed: () => showFocusWeekSheet(context),
                ),
                if (!state.unbindCooling) ...[
                  const SizedBox(height: 8),
                  PaperButton(
                    expand: true,
                    primary: false,
                    height: 38,
                    label: '小屋成长回忆',
                    icon: const RisoGlyph(RisoGlyphKind.paw, size: 17),
                    onPressed: () => showGrowthMemoriesSheet(context),
                  ),
                  const SizedBox(height: 8),
                  PaperButton(
                    expand: true,
                    primary: false,
                    height: 38,
                    label: '一起的小目标',
                    icon: const RisoGlyph(RisoGlyphKind.heart, size: 17),
                    onPressed: () => showSharedGoalSheet(context),
                  ),
                  const SizedBox(height: 8),
                  PaperButton(
                    expand: true,
                    primary: false,
                    height: 38,
                    label: '小屋便签',
                    icon: const RisoGlyph(RisoGlyphKind.heart, size: 17),
                    onPressed: () => showQuietNoteSheet(context),
                  ),
                ],
                const SizedBox(height: 14),
                if (!hasCoupleOrCat)
                  InkPanel(
                    radius: 16,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            RisoGlyph(RisoGlyphKind.paw, size: 18),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '当前还没有共养猫咪',
                                style: TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          '领养一只小猫，或输入对方的配对码',
                          style: TextStyle(fontFamily: 'MeowSans', fontSize: 11.5, color: AppTheme.risoInk),
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: PaperButton(
                            height: 38,
                            fontSize: 12.5,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            label: '去配对',
                            onPressed: () => context.push('/pairing'),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  InkPanel(
                    radius: 16,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '轻轻戳一戳 TA',
                                  style: TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                                ),
                              ),
                              PaperButton(
                                height: 34,
                                fontSize: 12,
                                primary: false,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                label: '戳一戳',
                                onPressed: _actionBusy
                                    ? null
                                    : () async {
                                        final messenger = ScaffoldMessenger.of(context);
                                        setState(() => _actionBusy = true);
                                        final msg = await controller.nudgePartner();
                                        if (!mounted) return;
                                        setState(() => _actionBusy = false);
                                        messenger.showSnackBar(SnackBar(content: Text(msg)));
                                      },
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, thickness: 1, color: Color(0x3327242A)),
                        SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                          dense: true,
                          activeThumbColor: AppTheme.risoTerracottaDeep,
                          activeTrackColor: AppTheme.risoPowderBlue.withValues(alpha: 0.6),
                          inactiveThumbColor: AppTheme.risoPaper,
                          inactiveTrackColor: AppTheme.risoWarmGrey.withValues(alpha: 0.6),
                          title: const Text(
                            '假期小窝',
                            style: TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                          ),
                          value: state.cat.vacationActive,
                          onChanged: _actionBusy
                              ? null
                              : (_) async {
                                  final messenger = ScaffoldMessenger.of(context);
                                  if (!state.cat.vacationActive) {
                                    final ok = await _confirmVacation(context);
                                    if (!ok || !mounted) return;
                                  }
                                  setState(() => _actionBusy = true);
                                  final err = await controller.toggleVacationMode();
                                  if (!mounted) return;
                                  setState(() => _actionBusy = false);
                                  if (err != null) {
                                    messenger.showSnackBar(SnackBar(content: Text(err)));
                                  }
                                },
                        ),
                        const Divider(height: 1, thickness: 1, color: Color(0x3327242A)),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      state.unbindCooling ? '解绑冷静期中' : '解除共同领养',
                                      style: const TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                                    ),
                                    if (state.unbindCooling) ...[
                                      const SizedBox(height: 2),
                                      const Text(
                                        '24 小时后生效',
                                        style: TextStyle(fontFamily: 'MeowSans', fontSize: 11, color: AppTheme.risoInk),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              PaperButton(
                                height: 34,
                                fontSize: 12,
                                primary: false,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                label: state.unbindCooling ? '撤销解绑' : '发起解绑',
                                onPressed: _actionBusy
                                    ? null
                                    : () async {
                                        final messenger = ScaffoldMessenger.of(context);
                                        if (state.unbindCooling) {
                                          setState(() => _actionBusy = true);
                                          final msg = await controller.cancelUnbind();
                                          if (!mounted) return;
                                          setState(() => _actionBusy = false);
                                          messenger.showSnackBar(SnackBar(content: Text(msg)));
                                        } else {
                                          final ok = await _confirmUnbind(context);
                                          if (!ok || !mounted) return;
                                          setState(() => _actionBusy = true);
                                          final msg = await controller.requestUnbind();
                                          if (!mounted) return;
                                          setState(() => _actionBusy = false);
                                          messenger.showSnackBar(SnackBar(content: Text(msg)));
                                        }
                                      },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                const Text(
                  '最近投喂与黑板留言',
                  style: TextStyle(fontFamily: 'MeowSans', fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                ),
                const SizedBox(height: 8),
                ...state.feedLogs.map(
                  (log) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkPanel(
                      radius: 14,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                      shadowOffset: const Offset(2, 3),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppTheme.risoPowderBlue.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                              border: Border.all(color: AppTheme.risoInk, width: 1.3),
                            ),
                            child: const RisoGlyph(RisoGlyphKind.paw, size: 16),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${log.fedByName} 喂了 ${log.itemName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'MeowSans', fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                                ),
                                if (log.note.trim().isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    log.note,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11, color: AppTheme.risoInk),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            log.timeLabel,
                            style: const TextStyle(fontFamily: 'MeowSans', fontSize: 10.5, color: AppTheme.risoInk),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) => Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(fontFamily: 'MeowSans', fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontFamily: 'MeowSans', fontSize: 10.5, color: AppTheme.risoInk),
            ),
          ),
        ],
      );

  Widget _partnerCard({
    required String name,
    required int focusMin,
    required int feedCount,
    required Color tint,
  }) =>
      InkPanel(
        radius: 16,
        padding: const EdgeInsets.all(12),
        shadowOffset: const Offset(2, 3),
        color: Color.lerp(AppTheme.risoPaper, tint, 0.22)!,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                name,
                maxLines: 1,
                style: const TextStyle(fontFamily: 'MeowSans', fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
              ),
            ),
            const SizedBox(height: 7),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('今日专注：$focusMin 分钟', maxLines: 1, style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11.5, color: AppTheme.risoInk)),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('今日喂食：$feedCount 次', maxLines: 1, style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11.5, color: AppTheme.risoInk)),
            ),
          ],
        ),
      );
}
