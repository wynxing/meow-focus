// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';

import '../../../core/models/focus_week.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';

final _focusWeekProvider = FutureProvider.autoDispose<FocusWeek>((ref) {
  // Re-fetch after completed sessions and when the active account changes.
  // Do not hold past account data outside this sheet.
  ref.watch(
    appControllerProvider.select(
      (state) => (
        state.isOnline,
        state.self.userId,
        state.serverUrl,
        state.self.todayFocusMinutes,
      ),
    ),
  );
  return ref.read(appControllerProvider.notifier).fetchPersonalFocusWeek();
});

Future<void> showFocusWeekSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const FocusWeekSheet(),
    );

class FocusWeekSheet extends ConsumerWidget {
  const FocusWeekSheet({super.key});

  String _failureMessage(Object error, bool online) {
    if (!online) return '本机记录读取失败，原有记录未被清除。';
    if (error is DioException && error.response?.statusCode == 404) {
      return '当前后端暂不支持七日记录，请更新服务端。';
    }
    if (error is DioException && error.response?.statusCode == 401) {
      return '登录已失效，请重新连接后再查看。';
    }
    if (error is FormatException) return '记录格式异常，请重试。';
    return '暂时无法读取记录，请检查连接后重试。';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(
      appControllerProvider.select((state) => state.isOnline),
    );
    final waitingForOnline =
        !online &&
        ref.read(appControllerProvider.notifier).storage.load().isOnline;
    final report = ref.watch(_focusWeekProvider);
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
                      tooltip: '关闭记录',
                      size: 34,
                      onPressed: () => Navigator.of(context).pop(),
                      child: const RisoGlyph(RisoGlyphKind.back, size: 17),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        '我的七日专注',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.risoInk,
                        ),
                      ),
                    ),
                    PaperIconButton(
                      tooltip: '刷新专注记录',
                      size: 34,
                      onPressed: report.isLoading
                          ? null
                          : () => ref.invalidate(_focusWeekProvider),
                      child: const RisoGlyph(RisoGlyphKind.refresh, size: 17),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: InkTag(
                    color: AppTheme.risoPowderBlue.withValues(alpha: .65),
                    child: Text(
                      online
                          ? '仅本人 · 在线记录'
                          : waitingForOnline
                          ? '线上记录 · 等待连接'
                          : '本机 · 演示模式',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: report.when(
                    skipLoadingOnRefresh: false,
                    skipLoadingOnReload: false,
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) => Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _failureMessage(
                                error,
                                online || waitingForOnline,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            PaperButton(
                              label: '重新读取',
                              primary: false,
                              onPressed: () =>
                                  ref.invalidate(_focusWeekProvider),
                            ),
                          ],
                        ),
                      ),
                    ),
                    data: (week) => _WeekReport(week: week, online: online),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekReport extends StatelessWidget {
  const _WeekReport({required this.week, required this.online});
  final FocusWeek week;
  final bool online;

  String _shortDate(String date) =>
      '${int.parse(date.substring(5, 7))}/'
      '${int.parse(date.substring(8, 10))}';

  @override
  Widget build(BuildContext context) {
    final maxMinutes = week.days.fold<int>(
      0,
      (max, day) => day.minutes > max ? day.minutes : max,
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 10),
      children: [
        Text(
          '${_shortDate(week.days.first.date)} – ${_shortDate(week.days.last.date)} · ${week.timezone == 'UTC' ? 'UTC 日期' : '设备日期'}',
          style: const TextStyle(fontSize: 12, color: AppTheme.risoInk),
        ),
        if (week.usedUtcFallback) ...[
          const SizedBox(height: 5),
          const Text(
            '当前服务未返回设备时区统计，仍按 UTC 日期显示。',
            style: TextStyle(fontSize: 11, color: AppTheme.risoInk),
          ),
        ] else if (week.timezone != 'UTC') ...[
          const SizedBox(height: 5),
          Text(
            week.timezone,
            style: const TextStyle(fontSize: 11, color: AppTheme.risoInk),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _metric('${week.totalMinutes}', '专注分钟')),
            const SizedBox(width: 6),
            Expanded(child: _metric('${week.totalSessions}', '完成次数')),
            const SizedBox(width: 6),
            Expanded(
              child: _metric('${week.totalCoins}', online ? '获得金币' : '演示金币'),
            ),
          ],
        ),
        if (online) ...[
          const SizedBox(height: 9),
          Text(
            '双人同频 ${week.totalDualSyncs} 次',
            style: const TextStyle(fontSize: 12, color: AppTheme.risoInk),
          ),
        ],
        const SizedBox(height: 18),
        const Text(
          '每天的专注时间',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppTheme.risoInk,
          ),
        ),
        const SizedBox(height: 8),
        for (final day in week.days)
          _dayBar(day, maxMinutes, day == week.days.last),
        if (week.totalSessions == 0) ...[
          const SizedBox(height: 10),
          const Text(
            '还没有完成记录，和猫咪一起开始吧。',
            style: TextStyle(fontSize: 12, color: AppTheme.risoInk),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          online
              ? '按完成日期统计，只展示你的记录；每日奖励规则不变。'
              : '本机旧记录按 UTC 日期统计，不重标日期；快速结算演示不计入。',
          style: const TextStyle(fontSize: 11, color: AppTheme.risoInk),
        ),
      ],
    );
  }

  Widget _metric(String value, String label) => InkPanel(
    radius: 12,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
    shadowOffset: const Offset(2, 2),
    child: Column(
      children: [
        SizedBox(
          height: 28,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: AppTheme.risoTerracottaDeep,
              ),
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, color: AppTheme.risoInk),
          ),
        ),
      ],
    ),
  );

  Widget _dayBar(FocusDay day, int max, bool latest) => Semantics(
    label: '${day.date}，${day.minutes}分钟，${day.sessions}次',
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 49,
            child: Text(
              _shortDate(day.date),
              style: const TextStyle(fontSize: 12, color: AppTheme.risoInk),
            ),
          ),
          Expanded(
            child: Container(
              height: 10,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                color: AppTheme.risoWarmGrey.withValues(alpha: .25),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: max == 0 ? 0 : day.minutes / max,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: latest
                          ? AppTheme.risoTerracottaDeep
                          : AppTheme.risoPowderBlue,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 58,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '${day.minutes}m',
                style: const TextStyle(fontSize: 12, color: AppTheme.risoInk),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
