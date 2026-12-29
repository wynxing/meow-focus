import 'dart:async';
import 'dart:math' as math;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/models/app_models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cat_orange_alive_rig.dart';
import '../../../core/widgets/cat_soft_mesh.dart';
import '../../../core/widgets/paper_ui.dart';

class FocusScreen extends ConsumerStatefulWidget {
  const FocusScreen({
    super.key,
    this.aliveSeed,
    this.debugShowTouchIndicator = false,
  });

  final int? aliveSeed;
  final bool debugShowTouchIndicator;

  @override
  ConsumerState<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends ConsumerState<FocusScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(focusTimerProvider.notifier).syncClock();
      final appState = ref.read(appControllerProvider);
      if (appState.isOnline) {
        unawaited(ref.read(appControllerProvider.notifier).syncFromServer());
      }
    }
  }

  Future<void> _showCompletionDialog(String rewardMessage) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: SingleChildScrollView(
          child: InkPanel(
            radius: 22,
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const RisoGlyph(RisoGlyphKind.paw, size: 34),
                const SizedBox(height: 10),
                const Text(
                  '番茄钟完成啦 🐾',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontFamily: 'MeowSans', fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                ),
                const SizedBox(height: 10),
                Text(
                  rewardMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, height: 1.4, color: AppTheme.risoInk),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: PaperButton(label: '太棒了', expand: true, onPressed: () => Navigator.of(ctx).pop()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showRulesDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: SingleChildScrollView(
          child: InkPanel(
            radius: 22,
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    RisoGlyph(RisoGlyphKind.info, size: 20),
                    SizedBox(width: 8),
                    Text('专注规则', style: TextStyle(fontFamily: 'MeowSans', fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.risoInk)),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('完成专注按分钟数获得金币', style: TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, color: AppTheme.risoInk)),
                const SizedBox(height: 8),
                const Text('双人同时专注，金币 1.5 倍', style: TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, color: AppTheme.risoInk)),
                const SizedBox(height: 8),
                const Text('每 25 分钟消耗猫猫 12 饱腹度', style: TextStyle(fontFamily: 'MeowSans', fontSize: 13.5, color: AppTheme.risoInk)),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: PaperButton(label: '知道了', expand: true, onPressed: () => Navigator.of(ctx).pop()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _handlePendingRecord() async {
    final controller = ref.read(focusTimerProvider.notifier);
    final park = controller.canParkPending;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(park ? '保留原账号记录？' : '取消待同步专注？'),
        content: Text(park
            ? '只保留原账号的本机记录，不会修改对方的专注或金币。切回原账号可继续恢复。'
            : '先核对服务端结果。已完成的记录会保留；尚在运行的本次专注将取消，不计金币。无法确认时会保留记录。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('返回')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(park ? '保留并切换' : '确认取消')),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await ref.read(focusTimerProvider.notifier).cancelPending();
    }
  }

  Future<void> _showSettingsSheet(BuildContext context) {
    final outerContext = context;
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(left: 12, right: 12, bottom: 12),
          child: Consumer(
            builder: (ctx, sheetRef, _) {
              final timerState = sheetRef.watch(focusTimerProvider);
              final timerCtrl = sheetRef.read(focusTimerProvider.notifier);
              final appState = sheetRef.watch(appControllerProvider);
              final locked = timerState.isRunning || timerState.isStarting || timerState.isPending;
              return InkPanel(
                radius: 24,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('专注设置', style: TextStyle(fontFamily: 'MeowSans', fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.risoInk)),
                        const Spacer(),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => Navigator.of(ctx).pop(),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: Text('完成', style: TextStyle(fontFamily: 'MeowSans', fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.risoTerracottaDeep)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [15, 25, 45, 60]
                          .map(
                            (m) => _PickChip(
                              label: '${m}m',
                              selected: timerState.targetMinutes == m,
                              onTap: locked ? null : () => timerCtrl.selectPreset(m),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('自定义时长',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.risoInk)),
                        ),
                        Text('${timerState.targetMinutes} 分钟',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.risoInk)),
                      ],
                    ),
                    Row(
                      children: [
                        PaperIconButton(
                          tooltip: '减少一分钟',
                          size: 34,
                          onPressed: locked || timerState.targetMinutes <= minFocusMinutes
                              ? null
                              : () => timerCtrl.selectPreset(timerState.targetMinutes - 1),
                          child: const Icon(Icons.remove, size: 17, color: AppTheme.risoInk),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(ctx).copyWith(
                              tickMarkShape: SliderTickMarkShape.noTickMark,
                            ),
                            child: Slider(
                              key: const ValueKey('focus-duration-slider'),
                              value: timerState.targetMinutes.toDouble(),
                              min: minFocusMinutes.toDouble(),
                              max: maxFocusMinutes.toDouble(),
                              divisions: maxFocusMinutes - minFocusMinutes,
                              label: '${timerState.targetMinutes} 分钟',
                              semanticFormatterCallback: (value) => '${value.round()} 分钟',
                              activeColor: AppTheme.risoTerracottaDeep,
                              onChanged: locked ? null : (value) => timerCtrl.selectPreset(value.round()),
                            ),
                          ),
                        ),
                        PaperIconButton(
                          tooltip: '增加一分钟',
                          size: 34,
                          onPressed: locked || timerState.targetMinutes >= maxFocusMinutes
                              ? null
                              : () => timerCtrl.selectPreset(timerState.targetMinutes + 1),
                          child: const Icon(Icons.add, size: 17, color: AppTheme.risoInk),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ['关闭', '雨声', '壁炉', '猫呼噜']
                          .map(
                            (noise) => _PickChip(
                              label: noise,
                              selected: timerState.selectedNoise == noise,
                              icon: noise == '关闭' ? null : RisoGlyphKind.sound,
                              onTap: () => timerCtrl.selectNoise(noise),
                            ),
                          )
                          .toList(),
                    ),
                    if (!locked && !appState.isOnline)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: PaperButton(
                          expand: true,
                          primary: false,
                          height: 44,
                          label: '快速结算演示',
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            final appCtrl = ref.read(appControllerProvider.notifier);
                            final msg = await appCtrl.completeFocusSession(
                              minutes: timerState.targetMinutes,
                              dualSync: appState.partner.isFocusingNow,
                              recordLocalHistory: false,
                            );
                            if (!outerContext.mounted) return;
                            ScaffoldMessenger.of(outerContext).showSnackBar(
                              SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    final timerState = ref.watch(focusTimerProvider);
    final timerCtrl = ref.read(focusTimerProvider.notifier);
    ref.listen(focusTimerProvider, (previous, next) {
      if (appRouter.routeInformationProvider.value.uri.path != '/focus' || !mounted) return;
      if (next.completedNotice != null && next.completedNotice != previous?.completedNotice) {
        unawaited(_showCompletionDialog(next.completedNotice!));
      } else if (next.notice != null && next.notice != previous?.notice && next.completedNotice == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(next.notice!), behavior: SnackBarBehavior.floating));
      }
    });
    final mins = (timerState.remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (timerState.remainingSeconds % 60).toString().padLeft(2, '0');
    final isRunning = timerState.isRunning;

    return Scaffold(
      backgroundColor: AppTheme.risoPaper,
      body: Stack(
        children: [
          Positioned.fill(
            child: _StudyScene(
              cat: appState.cat,
              isRunning: isRunning,
              aliveSeed: widget.aliveSeed,
              debugShowTouchIndicator: widget.debugShowTouchIndicator,
            ),
          ),
          SafeArea(
            minimum: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final dialSize = math.min(190.0, math.max(128.0, constraints.maxHeight * 0.235));
                // Keep the middle desk area free of a full-screen Scrollable so
                // petting touches reach the study cat directly.
                return Column(
                  children: [
                          Row(
                            children: [
                              Tooltip(
                                message: '专注设置',
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _showSettingsSheet(context),
                                  child: InkTag(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const RisoGlyph(RisoGlyphKind.hourglass, size: 16),
                                        const SizedBox(width: 6),
                                        Text(
                                          isRunning ? '陪学中' : timerState.selectedTag,
                                          style: const TextStyle(fontFamily: 'MeowSans', fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: appState.partner.isFocusingNow
                                      ? InkTag(
                                          color: AppTheme.risoPowderBlue,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                          child: Text(
                                            '${appState.partner.nickname} 正在专注 · 1.5 倍金币',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontFamily: 'MeowSans', fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              PaperIconButton(
                                tooltip: '专注规则',
                                size: 40,
                                onPressed: () => _showRulesDialog(context),
                                child: const RisoGlyph(RisoGlyphKind.info, size: 20),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Center(
                            child: _FocusDial(
                              size: dialSize,
                              mins: mins,
                              secs: secs,
                              progress: timerState.targetMinutes <= 0
                                  ? 0
                                  : (timerState.remainingSeconds / (timerState.targetMinutes * 60)).clamp(0.0, 1.0),
                              label: timerState.isPending ? '待同步' : (isRunning ? '陪学中' : timerState.selectedTag),
                              rewardText: timerState.isPending ? '结果待确认' : '预计可得 ${timerState.targetMinutes} 金币',
                            ),
                          ),
                          const Spacer(),
                          if (timerState.isPending)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkPanel(
                                radius: 14,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                child: Row(
                                  children: [
                                    const Icon(Icons.sync_problem, size: 18, color: AppTheme.risoTerracottaDeep),
                                    const SizedBox(width: 6),
                                    Expanded(child: Text(
                                      timerState.notice ?? '专注结果待确认',
                                      style: const TextStyle(fontSize: 12, color: AppTheme.risoInk),
                                    )),
                                    TextButton(
                                      onPressed: timerState.isStarting ? null : _handlePendingRecord,
                                      child: Text(timerCtrl.canParkPending ? '保留并切换' : '取消待同步'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          Row(
                            children: [
                              _MiniSettingChip(label: '${timerState.targetMinutes}m', onTap: () => _showSettingsSheet(context)),
                              const SizedBox(width: 8),
                              _MiniSettingChip(
                                label: timerState.selectedNoise,
                                icon: RisoGlyphKind.sound,
                                onTap: () => _showSettingsSheet(context),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: PaperButton(
                                  expand: true,
                                  label: timerState.isStarting
                                      ? '同步中...'
                                      : timerState.isPending ? '重试同步' : (isRunning ? '放弃本次专注' : '开始番茄钟'),
                                  onPressed: timerState.isStarting ? null : timerState.isPending
                                      ? () => timerCtrl.recover(userRetry: true)
                                      : isRunning ? timerCtrl.abortDurable : timerCtrl.startDurable,
                                  icon: RisoGlyph(
                                    isRunning ? RisoGlyphKind.stop : RisoGlyphKind.play,
                                    size: 20,
                                    color: AppTheme.risoPaper,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniSettingChip extends StatelessWidget {
  const _MiniSettingChip({required this.label, required this.onTap, this.icon});
  final String label;
  final VoidCallback onTap;
  final RisoGlyphKind? icon;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: AppTheme.risoPaper,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.risoInk, width: 1.6),
          boxShadow: const [BoxShadow(color: AppTheme.risoInk, offset: Offset(2.5, 3.5), blurRadius: 0)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[RisoGlyph(icon!, size: 16), const SizedBox(width: 5)],
            Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontFamily: 'MeowSans', fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
            ),
          ],
        ),
      ),
    );
  }
}

class _FocusDial extends StatelessWidget {
  const _FocusDial({
    required this.size,
    required this.mins,
    required this.secs,
    required this.progress,
    required this.label,
    required this.rewardText,
  });

  final double size;
  final String mins;
  final String secs;
  final double progress;
  final String label;
  final String rewardText;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _DialRingPainter(progress)),
          Center(
            child: Container(
              width: size * 0.78,
              height: size * 0.78,
              decoration: BoxDecoration(
                color: AppTheme.risoPaper,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.risoInk, width: 1.8),
                boxShadow: const [BoxShadow(color: AppTheme.risoInk, offset: Offset(2, 3), blurRadius: 0)],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: const TextStyle(fontFamily: 'MeowSans', fontSize: 12, color: AppTheme.risoInk)),
                    Text(
                      '$mins:$secs',
                      style: const TextStyle(
                        fontFamily: 'MeowSans',
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.risoInk,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(rewardText, style: const TextStyle(fontFamily: 'MeowSans', fontSize: 10.5, color: AppTheme.risoInk)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialRingPainter extends CustomPainter {
  _DialRingPainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - 6);
    final strokeWidth = size.width * 0.055;
    final track = Paint()
      ..color = AppTheme.risoPowderBlue.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final arc = Paint()
      ..color = AppTheme.risoTerracotta
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(rect.center, rect.width / 2, track);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress.clamp(0.0, 1.0), false, arc);
    final ink = Paint()
      ..color = AppTheme.risoInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawCircle(rect.center, rect.width / 2 + strokeWidth / 2, ink);
    canvas.drawCircle(rect.center, rect.width / 2 - strokeWidth / 2, ink);
  }

  @override
  bool shouldRepaint(covariant _DialRingPainter oldDelegate) => oldDelegate.progress != progress;
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final RisoGlyphKind? icon;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppTheme.risoPaper : AppTheme.risoInk;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? AppTheme.risoTerracotta : AppTheme.risoPaper,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.risoInk, width: 1.5),
            boxShadow: const [BoxShadow(color: AppTheme.risoInk, offset: Offset(1.5, 2), blurRadius: 0)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[RisoGlyph(icon!, size: 13, color: fg), const SizedBox(width: 4)],
              Text(
                label,
                style: TextStyle(fontFamily: 'MeowSans', fontSize: 12, fontWeight: FontWeight.w700, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 学习桌夜景：学习桌板 + 桌上趴猫（透明母版）+ 代码绘制的两枚木质头像框。
///
/// 背景板按 BoxFit.cover 铺满屏幕后，两侧原相框残留会贴边露出来；
/// 头像框按背景同一映射（scale / dx / dy）换算到屏幕坐标，放大覆盖残留，
/// 同时承担「你 / TA」双人位的占位，不会被屏幕边缘裁掉内容。
class _StudyScene extends StatefulWidget {
  const _StudyScene({
    required this.cat,
    required this.isRunning,
    this.aliveSeed,
    this.debugShowTouchIndicator = false,
  });

  /// Slightly gentler deformation amplitude during deep focus sessions.
  static const double studyAmplitudeScale = 0.72;

  final CatState cat;
  final bool isRunning;
  final int? aliveSeed;
  final bool debugShowTouchIndicator;

  @override
  State<_StudyScene> createState() => _StudySceneState();
}

class _StudySceneState extends State<_StudyScene> with SingleTickerProviderStateMixin {
  late final AnimationController _breathCtrl;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 3800))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catAsset = AssetManifest.v2CatAsset(widget.cat.breed, study: true);
    final profile = CatPoseProfile.forCat(widget.cat.breed, pose: CatMeshPose.study);
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        const rawW = 1152.0;
        const rawH = 2048.0;
        final scale = math.max(w / rawW, h / rawH);
        final dx = (w - rawW * scale) / 2;
        final dy = (h - rawH * scale) / 2;
        Rect toScreen(double x, double y, double rw, double rh) =>
            Rect.fromLTWH(dx + x * scale, dy + y * scale, rw * scale, rh * scale);

        // 桌上趴猫：站在桌面上，居中不压底部操作条
        final catRect = toScreen(300, 1350, 560, 560);

        // 头像框：覆盖背景板两侧残留旧相框（原始 [0,1295]-[145,1570] 与 [1004,1295]-[1152,1570]）
        final frameW = math.max(60.0, 145 * scale + 16);
        final frameH = math.max(116.0, 275 * scale + 18);
        final frameTop = dy + 1432.5 * scale - frameH / 2;
        final leftFrameRect = Rect.fromLTWH(0, frameTop, frameW, frameH);
        final rightFrameRect = Rect.fromLTWH(w - frameW, frameTop, frameW, frameH);

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: Image.asset(
                AssetManifest.v2StudyBackground,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => const ColoredBox(color: AppTheme.risoNightTint),
              ),
            ),
            // 桌上趴猫：共用全身柔性网格（专注页幅度稍弱、无奖励、按轮廓校准触区）
            Positioned.fromRect(
              key: const ValueKey('study-cat-layer'),
              rect: catRect,
              child: InteractiveCatMesh(
                assetPath: catAsset,
                profile: profile,
                hitZoneKey: const ValueKey('study-cat-pet-zone'),
                amplitudeScale: _StudyScene.studyAmplitudeScale,
                breathController: _breathCtrl,
                breathScale: 0.008,
                breathAlignment: Alignment.center,
                isotropicBreath: true,
                aliveRigSpec: CatOrangeRigSpec.forCat(widget.cat.breed, pose: CatMeshPose.study),
                aliveSeed: widget.aliveSeed,
                debugShowTouchIndicator: widget.debugShowTouchIndicator,
                isOccluded: (localPos, _) {
                  final screenPt = catRect.topLeft + localPos;
                  return leftFrameRect.contains(screenPt) || rightFrameRect.contains(screenPt);
                },
                onPetGestureComplete: null,
                marksBuilder: (context, snapshot, holding, markProgress) {
                  if (!holding && snapshot.isAtRest) return null;
                  final origin = Offset(
                    snapshot.touchUv.dx * catRect.width,
                    snapshot.touchUv.dy * catRect.height,
                  );
                  final opacity = holding ? 0.78 : (1 - markProgress).clamp(0.0, 1.0);
                  return _BodyPetMarks(opacity, origin);
                },
              ),
            ),
            Positioned.fromRect(
              key: const ValueKey('study-avatar-frame-left'),
              rect: leftFrameRect,
              child: const _AvatarFrame(label: '我', tint: AppTheme.risoPowderBlue),
            ),
            Positioned.fromRect(
              key: const ValueKey('study-avatar-frame-right'),
              rect: rightFrameRect,
              child: const _AvatarFrame(label: 'TA', tint: AppTheme.risoTerracotta),
            ),
            const Positioned.fill(child: PaperGrain(opacity: 0.42)),
          ],
        );
      },
    );
  }
}

/// 代码绘制的木质头像框（覆盖学习桌板两侧被裁到的旧相框残留）。
class _AvatarFrame extends StatelessWidget {
  const _AvatarFrame({required this.label, required this.tint});
  final String label;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFB08155),
        border: Border.all(color: AppTheme.risoInk, width: 2.4),
        borderRadius: BorderRadius.circular(3),
        boxShadow: const [BoxShadow(color: AppTheme.risoInk, offset: Offset(3, 4), blurRadius: 0)],
      ),
      padding: const EdgeInsets.all(8),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.risoPaper,
          border: Border.all(color: AppTheme.risoInk, width: 1.6),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _BustPainter(tint)),
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppTheme.risoPaper,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppTheme.risoInk, width: 1.2),
                ),
                child: Text(
                  label,
                  style: const TextStyle(fontFamily: 'MeowSans', fontSize: 10.5, height: 1.2, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BustPainter extends CustomPainter {
  _BustPainter(this.tint);
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = tint.withValues(alpha: 0.72);
    final line = Paint()
      ..color = AppTheme.risoInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final cx = size.width / 2;
    final head = Rect.fromCircle(center: Offset(cx, size.height * 0.36), radius: size.width * 0.22);
    canvas.drawCircle(head.center, head.width / 2, fill);
    canvas.drawCircle(head.center, head.width / 2, line);
    final shoulders = Path()
      ..moveTo(size.width * 0.14, size.height * 0.88)
      ..quadraticBezierTo(size.width * 0.18, size.height * 0.62, cx, size.height * 0.62)
      ..quadraticBezierTo(size.width * 0.82, size.height * 0.62, size.width * 0.86, size.height * 0.88)
      ..close();
    canvas.drawPath(shoulders, fill);
    canvas.drawPath(shoulders, line);
  }

  @override
  bool shouldRepaint(covariant _BustPainter oldDelegate) => oldDelegate.tint != tint;
}

class _BodyPetMarks extends CustomPainter {
  _BodyPetMarks(this.opacity, this.origin);
  final double opacity;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final o = opacity.clamp(0.0, 1.0);
    if (o <= 0.02) return;
    final paint = Paint()
      ..color = AppTheme.risoPaper.withValues(alpha: o * 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final center = Offset(origin.dx.clamp(24, size.width - 24), origin.dy.clamp(24, size.height - 24));
    for (var i = 0; i < 2; i++) {
      final r = size.width * 0.18 + size.width * 0.22 * (1 - o) + i * size.width * 0.09;
      final rect = Rect.fromCircle(center: center, radius: r);
      canvas.drawArc(rect, -math.pi * 0.75, 0.9, false, paint);
      canvas.drawArc(rect, math.pi * 0.15, 0.9, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BodyPetMarks oldDelegate) => oldDelegate.opacity != opacity || oldDelegate.origin != origin;
}
