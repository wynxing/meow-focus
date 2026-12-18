import 'dart:async';
import 'dart:math' as math;
// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';

class FocusScreen extends ConsumerStatefulWidget {
  const FocusScreen({super.key});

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
      builder: (ctx) => AlertDialog(
        title: const Text('番茄钟完成啦 🐾'),
        content: Text(rewardMessage),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('太棒了'),
          ),
        ],
      ),
    );
  }

  Future<void> _showRulesDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('专注规则'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('完成专注按分钟数获得金币'),
            SizedBox(height: 6),
            Text('双人同时专注，金币 1.5 倍'),
            SizedBox(height: 6),
            Text('每 25 分钟消耗猫猫 12 饱腹度'),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider);
    final timerState = ref.watch(focusTimerProvider);
    final timerCtrl = ref.read(focusTimerProvider.notifier);
    final appCtrl = ref.read(appControllerProvider.notifier);
    final mins = (timerState.remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (timerState.remainingSeconds % 60).toString().padLeft(2, '0');

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Dial shrinks on short screens; the column can scroll when the
            // system font size is enlarged (otherwise it overflows).
            final dialSize = math.min(240.0, math.max(160.0, constraints.maxHeight * 0.40));
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0.0, constraints.maxHeight - 40),
                ),
                child: IntrinsicHeight(
                  child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: appState.partner.isFocusingNow
                      ? AppTheme.sageGreen.withValues(alpha: 0.24)
                      : Colors.white.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Icon(
                      appState.partner.isFocusingNow
                          ? Icons.people_alt_rounded
                          : Icons.hourglass_empty_rounded,
                      color: AppTheme.cocoaText,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        appState.partner.isFocusingNow
                            ? '${appState.partner.nickname} 正在专注 · 一起学 1.5 倍金币'
                            : '猫猫在等你开始专注',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    IconButton(
                      tooltip: '专注规则',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showRulesDialog(context),
                      icon: const Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: AppTheme.warmPencilLine,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                width: dialSize,
                height: dialSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.92),
                  border: Border.all(
                    color: AppTheme.dustyPeach.withValues(alpha: 0.6),
                    width: 6,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.lavenderShadow.withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      timerState.isRunning ? '🐾 陪学中' : timerState.selectedTag,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppTheme.warmPencilLine,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$mins:$secs',
                      style: const TextStyle(
                        fontSize: 46,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.cocoaText,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '预计可得 ${timerState.targetMinutes} 金币',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.warmPencilLine,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Wrap(
                spacing: 10,
                children: [15, 25, 45, 60]
                    .map(
                      (m) => ChoiceChip(
                        label: Text('${m}m'),
                        selected: timerState.targetMinutes == m,
                        onSelected: (timerState.isRunning || timerState.isStarting)
                            ? null
                            : (_) => timerCtrl.selectPreset(m),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: ['关闭', '雨声', '壁炉', '猫呼噜']
                    .map(
                      (noise) => FilterChip(
                        label: Text('白噪音:$noise', style: const TextStyle(fontSize: 12)),
                        selected: timerState.selectedNoise == noise,
                        onSelected: (_) => timerCtrl.selectNoise(noise),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: timerState.isStarting
                          ? null
                          : timerState.isRunning
                              ? () async {
                                  timerCtrl.abort();
                                  await appCtrl.abortFocusOnServer();
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('已提前结束专注，本次不扣猫咪额外饱腹度'),
                                    ),
                                  );
                                }
                              : () async {
                                  timerCtrl.setStarting(true);
                                  final startErr = await appCtrl.startFocusOnServer(
                                    tag: timerState.selectedTag,
                                    targetMinutes: timerState.targetMinutes,
                                  );
                                  timerCtrl.setStarting(false);
                                  if (startErr != null) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('无法开始专注：$startErr')),
                                      );
                                    }
                                    return;
                                  }
                                  if (!context.mounted) return;
                                  timerCtrl.start(() async {
                                    final msg = await appCtrl.completeFocusSession(
                                      minutes: timerState.targetMinutes,
                                      dualSync: appState.partner.isFocusingNow,
                                    );
                                    await _showCompletionDialog(msg);
                                  });
                                },
                      style: FilledButton.styleFrom(
                        backgroundColor: timerState.isRunning
                            ? AppTheme.warmPencilLine
                            : AppTheme.dustyPeach,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      icon: Icon(timerState.isRunning
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded),
                      label: Text(
                        timerState.isStarting
                            ? '启动中...'
                            : (timerState.isRunning ? '放弃本次专注' : '开始番茄钟'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (!timerState.isRunning && !appState.isOnline) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () async {
                        final msg = await appCtrl.completeFocusSession(
                          minutes: timerState.targetMinutes,
                          dualSync: appState.partner.isFocusingNow,
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(msg)));
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 15,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      child: const Text('快速结算演示'),
                    ),
                  ],
                ],
              ),
            ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
