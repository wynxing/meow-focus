import 'dart:async';

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/device_timezone.dart';
import '../../../core/models/shared_goal.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/providers/shared_goal_controller.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';

final _goalProvider = FutureProvider.autoDispose<SharedGoalSnapshot>((ref) {
  ref.watch(appControllerProvider);
  return ref.read(sharedGoalControllerProvider).fetch();
});

Future<void> showSharedGoalSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SharedGoalSheet(),
    );

class SharedGoalSheet extends ConsumerStatefulWidget {
  const SharedGoalSheet({super.key});
  @override
  ConsumerState<SharedGoalSheet> createState() => _SharedGoalSheetState();
}

class _SharedGoalSheetState extends ConsumerState<SharedGoalSheet>
    with WidgetsBindingObserver {
  Timer? _refresh;
  bool _foreground = true, _busy = false;
  int _visibilityEpoch = 0;
  String? _notice;
  SharedGoalScope? _noticeScope;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _startRefresh();
  }

  void _startRefresh() {
    _refresh?.cancel();
    if (!_foreground) return;
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _foreground && !_busy) {
        ref.invalidate(_goalProvider);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground || !mounted) return;
    setState(() {
      _foreground = foreground;
      _visibilityEpoch++;
      _notice = null;
      _noticeScope = null;
    });
    ref.invalidate(_goalProvider);
    _startRefresh();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy || !_foreground) return;
    final scope = ref.read(appControllerProvider.notifier).currentGoalScope;
    setState(() {
      _busy = true;
      _notice = null;
    });
    String result;
    try {
      result = await action();
    } catch (_) {
      result = '暂时无法确认目标操作，请检查连接。';
    }
    if (!mounted) return;
    ref.invalidate(_goalProvider);
    setState(() {
      _busy = false;
      final current = ref.read(appControllerProvider.notifier).currentGoalScope;
      _noticeScope = current;
      _notice = current == scope && _foreground ? result : null;
    });
  }

  Future<bool> _confirm(String title, String body, String label) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(body)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('先不操作'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(label),
            ),
          ],
        ),
      ).then((yes) => yes == true);

  Future<void> _propose(SharedGoalSnapshot snapshot) async {
    if (_busy || !_foreground) return;
    final epoch = _visibilityEpoch;
    final controller = ref.read(sharedGoalControllerProvider);
    final device = await readDeviceReportTimezone();
    if (!mounted ||
        !_foreground ||
        epoch != _visibilityEpoch ||
        !controller.isCurrent(snapshot)) {
      return;
    }
    final view = snapshot.view!;
    final zones = <String>{
      if (validGoalTimezone(device)) device,
      if (view.timezone != null) view.timezone!,
      'Asia/Shanghai',
      'UTC',
    }.toList();
    var zone = view.timezone ?? zones.first;
    var minutes = view.targetMinutes ?? 30;
    final result = await showDialog<({int minutes, String zone})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('提议一起专注'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '每天共同专注 $minutes 分钟',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Slider(
                  value: minutes.toDouble(),
                  min: 10,
                  max: 180,
                  divisions: 17,
                  label: '$minutes 分钟',
                  onChanged: (v) => update(() => minutes = v.round()),
                ),
                const SizedBox(height: 10),
                const Text('共同日期使用的时区'),
                DropdownButton<String>(
                  isExpanded: true,
                  value: zone,
                  items: zones
                      .map(
                        (z) => DropdownMenuItem(
                          value: z,
                          child: Text(
                            z,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (z) {
                    if (z != null) update(() => zone = z);
                  },
                ),
                Text(
                  '双方将以 $zone 的日历日计数。',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                const Text('只有搭档同意才开始记录共享进度。只统计同意后当前小屋真实完成的专注，每日不达标没有惩罚。'),
                if (view.state == SharedGoalState.active)
                  const Text('新提议会先暂停旧目标，等待重新同意。'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(ctx).pop((minutes: minutes, zone: zone)),
              child: const Text('提出目标'),
            ),
          ],
        ),
      ),
    );
    if (result == null ||
        !mounted ||
        !_foreground ||
        epoch != _visibilityEpoch ||
        !controller.isCurrent(snapshot)) {
      return;
    }
    await _run(
      () => controller.submit(
        snapshot,
        SharedGoalAction.propose,
        targetMinutes: result.minutes,
        timezone: result.zone,
      ),
    );
  }

  Future<void> _consent(SharedGoalSnapshot snapshot) async {
    if (_busy || !_foreground) return;
    final controller = ref.read(sharedGoalControllerProvider);
    final epoch = _visibilityEpoch;
    final view = snapshot.view!;
    final ok = await _confirm(
      '同意共同目标？',
      '每天两人合计专注 ${view.targetMinutes} 分钟，按 ${view.timezone} 日期统计。\n\n同意后只分享当前目标窗口内的总分钟数和各自贡献，不分享个人专注历史。可以随时暂停，没达成没有惩罚。',
      '同意并开始',
    );
    if (!ok ||
        !mounted ||
        !_foreground ||
        epoch != _visibilityEpoch ||
        !controller.isCurrent(snapshot)) {
      return;
    }
    await _run(() => controller.submit(snapshot, SharedGoalAction.confirm));
  }

  Future<void> _pause(SharedGoalSnapshot snapshot) async {
    if (_busy || !_foreground) return;
    final controller = ref.read(sharedGoalControllerProvider);
    final epoch = _visibilityEpoch;
    final ok = await _confirm(
      '暂停共同目标？',
      '暂停后不再展示共享进度，不影响专注或金币。重新启用需要双方再次同意；断网时以收到服务端回执为准。',
      '暂停目标',
    );
    if (!ok ||
        !mounted ||
        !_foreground ||
        epoch != _visibilityEpoch ||
        !controller.isCurrent(snapshot)) {
      return;
    }
    await _run(() => controller.submit(snapshot, SharedGoalAction.pause));
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(sharedGoalControllerProvider);
    final report = _foreground ? ref.watch(_goalProvider) : null;
    final pending = controller.hasPending;
    final notice =
        _noticeScope ==
            ref.read(appControllerProvider.notifier).currentGoalScope
        ? _notice
        : null;
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .9,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: InkPanel(
            radius: 24,
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    PaperIconButton(
                      tooltip: '关闭共同目标',
                      size: 34,
                      onPressed: () => Navigator.of(context).pop(),
                      child: const RisoGlyph(RisoGlyphKind.back, size: 17),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        '一起的小目标',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.risoInk,
                        ),
                      ),
                    ),
                    PaperIconButton(
                      tooltip: '刷新共同目标',
                      size: 34,
                      onPressed: report == null || report.isLoading || _busy
                          ? null
                          : () => ref.invalidate(_goalProvider),
                      child: const RisoGlyph(RisoGlyphKind.refresh, size: 17),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (notice != null && _foreground && !_busy) ...[
                  Text(
                    notice,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.risoInk,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Expanded(
                  child: !_foreground
                      ? const Center(child: Text('回到应用后重新确认小屋'))
                      : _busy
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 14),
                              Text('正在确认目标操作…'),
                            ],
                          ),
                        )
                      : report!.when(
                          skipLoadingOnRefresh: false,
                          skipLoadingOnReload: false,
                          skipError: false,
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (_, __) => _unavailable(
                            '暂时无法确认目标，请联网后重试。',
                            pending: pending,
                          ),
                          data: (value) {
                            if (pending) {
                              return _unavailable(
                                '有一笔待确认的共同目标操作。暂不展示进度；断网时无法确认远端已暂停。',
                                pending: true,
                              );
                            }
                            if (value.availability !=
                                SharedGoalAvailability.ready) {
                              return _unavailable(switch (value.availability) {
                                SharedGoalAvailability.demo =>
                                  '本地演示没有真实共同目标。连接安全账号并配对后可以开启。',
                                SharedGoalAvailability.disconnected =>
                                  '线上连接尚未恢复，联网后再查看共同目标。',
                                SharedGoalAvailability.secureRequired =>
                                  '共同目标需要安全账号 HTTPS 登录，旧昵称连接不共享新增专注贡献。',
                                SharedGoalAvailability.unpaired =>
                                  '等待搭档加入后，再一起决定目标。',
                                SharedGoalAvailability.cooling =>
                                  '解绑冷静期内不展示共同目标，恢复需再次同意。',
                                SharedGoalAvailability.unsupported =>
                                  '当前服务端尚不支持安全共同目标，不会提交任何旧接口操作。',
                                SharedGoalAvailability.pending =>
                                  '请先确认上一笔目标操作，暂不读取共享进度。',
                                SharedGoalAvailability.changed =>
                                  '小屋或账号已变化，请先刷新当前小屋。',
                                SharedGoalAvailability.ready => '',
                              }, pending: false);
                            }
                            if (!controller.isCurrent(value)) {
                              return _unavailable(
                                '连接正在变化，请重新读取。',
                                pending: false,
                              );
                            }
                            return _GoalContent(
                              view: value.view!,
                              propose: () => _propose(value),
                              consent: () => _consent(value),
                              pause: () => _pause(value),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _unavailable(String message, {required bool pending}) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const RisoGlyph(RisoGlyphKind.heart, size: 36),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          if (pending)
            PaperButton(
              label: '确认或重试上一笔',
              onPressed: () =>
                  _run(ref.read(sharedGoalControllerProvider).reconcile),
            )
          else
            PaperButton(
              label: '重新读取',
              primary: false,
              onPressed: () => ref.invalidate(_goalProvider),
            ),
        ],
      ),
    ),
  );
}

class _GoalContent extends StatelessWidget {
  const _GoalContent({
    required this.view,
    required this.propose,
    required this.consent,
    required this.pause,
  });
  final SharedGoalView view;
  final VoidCallback propose, consent, pause;
  @override
  Widget build(BuildContext context) {
    final progress = view.progress;
    return ListView(
      padding: const EdgeInsets.only(bottom: 10),
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: InkTag(child: Text('双人自愿 · 不打卡')),
        ),
        const SizedBox(height: 12),
        InkPanel(
          radius: 16,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const RisoGlyph(RisoGlyphKind.heart, size: 30),
              const SizedBox(height: 10),
              Text(
                switch (view.state) {
                  SharedGoalState.none => '今天一起慢慢来',
                  SharedGoalState.proposed =>
                    view.proposedBySelf == true ? '等待搭档同意' : '搭档提出了小目标',
                  SharedGoalState.active => '今天一起专注',
                  SharedGoalState.paused => '共同目标已暂停',
                },
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.risoInk,
                ),
              ),
              if (view.targetMinutes != null) ...[
                const SizedBox(height: 7),
                Text(
                  '共同目标 · ${view.targetMinutes} 分钟',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '共同日期时区：${view.timezone}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              const SizedBox(height: 8),
              Text(switch (view.state) {
                SharedGoalState.none => '双方都同意才开始，专注是陪伴小猫，不是互相监督。',
                SharedGoalState.proposed => '只有对方确认当前方案才会启用，不展示任何共享贡献。',
                SharedGoalState.active => '只计算本轮同意后在当前小屋真实完成的计时。',
                SharedGoalState.paused => '旧进度不再展示。重新启用需要双方同意。',
              }, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
        if (progress != null) ...[
          const SizedBox(height: 12),
          InkPanel(
            radius: 16,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(progress.date, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                Text(
                  '${progress.totalMinutes} / ${view.targetMinutes} 分钟',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: (progress.totalMinutes / view.targetMinutes!)
                      .clamp(0.0, 1.0)
                      .toDouble(),
                  minHeight: 9,
                  backgroundColor: AppTheme.risoWarmGrey,
                  color: AppTheme.risoTerracottaDeep,
                ),
                const SizedBox(height: 9),
                Text('我的贡献：${progress.selfMinutes} 分钟'),
                const SizedBox(height: 7),
                Text(
                  progress.reached
                      ? '今天的共同目标完成啦，按自己的节奏休息吧。'
                      : '一起慢慢积累，今天没完成也完全没关系。',
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (view.state == SharedGoalState.proposed &&
            view.proposedBySelf == false) ...[
          PaperButton(expand: true, label: '同意共同目标', onPressed: consent),
          const SizedBox(height: 8),
        ],
        if (view.state == SharedGoalState.active ||
            view.state == SharedGoalState.proposed) ...[
          PaperButton(
            expand: true,
            primary: false,
            label: view.state == SharedGoalState.active ? '暂停目标' : '暂不参与',
            onPressed: pause,
          ),
          const SizedBox(height: 8),
        ],
        PaperButton(
          expand: true,
          primary:
              view.state == SharedGoalState.none ||
              view.state == SharedGoalState.paused,
          label: switch (view.state) {
            SharedGoalState.none => '提出共同目标',
            SharedGoalState.proposed => '提出新方案',
            SharedGoalState.active => '更改目标',
            SharedGoalState.paused => '重新提议',
          },
          onPressed: propose,
        ),
        const SizedBox(height: 12),
        const Text(
          '不增加金币，不减少猫咪状态，没有排行榜或连续打卡要求。',
          style: TextStyle(fontSize: 11, color: AppTheme.risoInk),
        ),
      ],
    );
  }
}
