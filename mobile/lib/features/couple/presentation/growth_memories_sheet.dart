import 'dart:async';

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/growth_memories.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';
import 'cat_surprise_album.dart';

final _memoriesProvider = FutureProvider.autoDispose<GrowthMemories>((ref) {
  // Any household/account/realtime state change invalidates the snapshot.
  // The read below never mutates AppViewState, avoiding a feedback loop.
  ref.watch(appControllerProvider);
  return ref.read(appControllerProvider.notifier).fetchGrowthMemories();
});

Future<void> showGrowthMemoriesSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const GrowthMemoriesSheet(),
    );

class GrowthMemoriesSheet extends ConsumerStatefulWidget {
  const GrowthMemoriesSheet({super.key});
  @override
  ConsumerState<GrowthMemoriesSheet> createState() =>
      _GrowthMemoriesSheetState();
}

class _GrowthMemoriesSheetState extends ConsumerState<GrowthMemoriesSheet>
    with WidgetsBindingObserver {
  Timer? _refresh;
  bool _foreground = true;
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
    // Recheck membership while visible even if a realtime event was missed.
    // No background polling; cached private contents are hidden on refresh.
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _foreground) {
        ref.invalidate(_memoriesProvider);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground || !mounted) return;
    setState(() => _foreground = foreground);
    ref.invalidate(_memoriesProvider);
    _startRefresh();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = _foreground ? ref.watch(_memoriesProvider) : null;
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
                      tooltip: '关闭成长回忆',
                      size: 34,
                      onPressed: () => Navigator.of(context).pop(),
                      child: const RisoGlyph(RisoGlyphKind.back, size: 17),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        '小屋成长回忆',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.risoInk,
                        ),
                      ),
                    ),
                    PaperIconButton(
                      tooltip: '刷新成长回忆',
                      size: 34,
                      onPressed: report == null || report.isLoading
                          ? null
                          : () => ref.invalidate(_memoriesProvider),
                      child: const RisoGlyph(RisoGlyphKind.refresh, size: 17),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: report == null
                      ? const Center(child: Text('回到应用后重新确认小屋'))
                      : report.when(
                          skipLoadingOnRefresh: false,
                          skipLoadingOnReload: false,
                          skipError: false,
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (_, __) =>
                              _unavailable('暂时无法确认当前小屋，请联网后重试。', retry: true),
                          data: (value) =>
                              value.availability == GrowthAvailability.ready
                              ? _GrowthReport(memories: value)
                              : _unavailable(
                                  switch (value.availability) {
                                    GrowthAvailability.demo =>
                                      '当前为本地演示，连接真实共养小屋后才能记录成长回忆。',
                                    GrowthAvailability.disconnected =>
                                      '尚未连接线上小屋，请恢复连接后再查看。',
                                    GrowthAvailability.unpaired =>
                                      '等待搭档加入，或重新确认共养关系。',
                                    GrowthAvailability.cooling =>
                                      '解绑冷静期内暂不展示共享回忆。',
                                    GrowthAvailability.changed =>
                                      '小屋或账号已变化，请刷新当前小屋后再查看。',
                                    GrowthAvailability.ready => '',
                                  },
                                  retry:
                                      value.availability !=
                                      GrowthAvailability.demo,
                                ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _unavailable(String text, {required bool retry}) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const RisoGlyph(RisoGlyphKind.paw, size: 36),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (retry) ...[
            const SizedBox(height: 12),
            PaperButton(
              label: '重新读取',
              primary: false,
              onPressed: () => ref.invalidate(_memoriesProvider),
            ),
          ],
        ],
      ),
    ),
  );
}

class _GrowthReport extends StatelessWidget {
  const _GrowthReport({required this.memories});
  final GrowthMemories memories;

  String _date(DateTime value) {
    final t = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final next = memories.nextMilestone;
    final stage = memories.achieved.last;
    return ListView(
      padding: const EdgeInsets.only(bottom: 10),
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: InkTag(child: Text('当前共养 · 真实记录')),
        ),
        const SizedBox(height: 12),
        InkPanel(
          radius: 16,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const RisoGlyph(RisoGlyphKind.paw, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          memories.catName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.risoInk,
                          ),
                        ),
                        Text(
                          '等级 ${memories.level} · ${stage.title}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.risoInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                next == null
                    ? '已经长到成年期啦'
                    : '下一成长阶段 · ${next.title}（等级 ${next.level}）',
                style: const TextStyle(fontSize: 12, color: AppTheme.risoInk),
              ),
            ],
          ),
        ),
        if (memories.catSurprises case final surprises?) ...[
          const SizedBox(height: 12),
          CatSurpriseAlbum(surprises: surprises),
        ],
        const SizedBox(height: 16),
        const Text(
          '已经走过的成长阶段',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: AppTheme.risoInk,
          ),
        ),
        const SizedBox(height: 8),
        // Wrap instead of forcing a 4-column row for small screens / large type.
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final m in memories.achieved)
              InkTag(
                color: AppTheme.risoPowderBlue.withValues(alpha: .7),
                child: Text(
                  '${m.title} · Lv.${m.level}',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        InkPanel(
          radius: 14,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '同频专注记录',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.risoInk,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                memories.completedDualRecords == 0
                    ? '还没有同频记录，按自己的节奏来。'
                    : '${memories.completedDualRecords} 条已完成的同频专注记录',
              ),
              const SizedBox(height: 4),
              const Text(
                '每个人的已完成记录单独计数，不是配对次数。',
                style: TextStyle(fontSize: 11, color: AppTheme.risoInk),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          '最近的小屋投喂',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: AppTheme.risoInk,
          ),
        ),
        const SizedBox(height: 7),
        if (memories.recentFeeds.isEmpty) const Text('暂无可展示的近期投喂记录。一起慢慢留下回忆吧。'),
        for (final feed in memories.recentFeeds)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkPanel(
              radius: 14,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${feed.actor} · ${feed.item}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (feed.note.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(feed.note),
                  ],
                  const SizedBox(height: 5),
                  Text(
                    _date(feed.createdAt),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.risoInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          '仅展示当前小屋已知的成长阶段和最近投喂，不补造过去的日期，也不会重复发放奖励。',
          style: TextStyle(fontSize: 11, color: AppTheme.risoInk),
        ),
      ],
    );
  }
}
