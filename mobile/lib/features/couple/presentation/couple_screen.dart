// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';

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
      builder: (ctx) => AlertDialog(
        title: const Text('确认发起解绑？'),
        content: const Text(
          '发起后将进入 24 小时冷静期，期间双方随时可以撤销；冷静期结束后猫咪将封存入纪念相册，个人专注记录与金币保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('先不解绑'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('发起解绑'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<bool> _confirmVacation(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开启假期小窝？'),
        content: const Text('48 小时内猫猫不会掉饱腹度，可以安心出差或闭关。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('开启'),
          ),
        ],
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          '我们的小屋记录',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: state.isOnline
                              ? AppTheme.sageGreen.withValues(alpha: 0.28)
                              : AppTheme.linenWall,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          state.isOnline ? '在线同步' : '本地演示',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    if (state.isOnline)
                      IconButton(
                        tooltip: '刷新最新数据',
                        onPressed: _actionBusy
                            ? null
                            : () async {
                                final ok = await controller.syncFromServer();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(ok ? '已从后端同步最新状态' : '当前未配对或网络异常')),
                                );
                              },
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    TextButton(onPressed: () => context.go('/pairing'), child: const Text('配对设置')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _metric('共养天数', '${state.daysTogether}天'),
                    _metric('双人同频', '${state.totalDualSyncs}次'),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: state.inviteCode.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(ClipboardData(text: state.inviteCode));
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('已复制配对码：${state.inviteCode}')),
                              );
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: _metric(
                          state.inviteCode.isEmpty ? '配对码' : '配对码(点击复制)',
                          state.inviteCode.isEmpty ? '未领养' : state.inviteCode,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _partnerCard(name: '${state.self.nickname}（我）', focusMin: state.self.todayFocusMinutes, feedCount: state.self.todayFeedCount)),
                const SizedBox(width: 10),
                Expanded(child: _partnerCard(name: state.partner.nickname, focusMin: state.partner.todayFocusMinutes, feedCount: state.partner.todayFeedCount)),
              ],
            ),
            const SizedBox(height: 14),
            if (!hasCoupleOrCat)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.pets_rounded, color: AppTheme.dustyPeach),
                  title: const Text('当前还没有共养猫咪'),
                  subtitle: const Text('领养一只小猫，或输入对方的配对码'),
                  trailing: FilledButton(
                    onPressed: () => context.go('/pairing'),
                    child: const Text('去配对'),
                  ),
                ),
              )
            else
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('轻轻戳一戳 TA'),
                      trailing: FilledButton.tonal(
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
                        child: const Text('戳一戳'),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('假期小窝'),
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
                    const Divider(height: 1),
                    ListTile(
                      title: Text(
                        state.unbindCooling ? '解绑冷静期中' : '解除共同领养',
                        style: const TextStyle(color: AppTheme.cocoaText),
                      ),
                      subtitle: state.unbindCooling ? const Text('24 小时后生效') : null,
                      trailing: TextButton(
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
                        child: Text(state.unbindCooling ? '撤销解绑' : '发起解绑'),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            const Text('最近投喂与黑板留言', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 8),
            ...state.feedLogs.map(
              (log) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const CircleAvatar(backgroundColor: AppTheme.linenWall, child: Text('🐾')),
                  title: Text('${log.fedByName} 喂了 ${log.itemName}'),
                  subtitle: Text(log.note),
                  trailing: Text(log.timeLabel, style: const TextStyle(fontSize: 12, color: AppTheme.warmPencilLine)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value) => Column(
        children: [
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.cocoaText)),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.warmPencilLine)),
        ],
      );

  Widget _partnerCard({required String name, required int focusMin, required int feedCount}) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('今日专注：$focusMin 分钟', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 4),
              Text('今日喂食：$feedCount 次', style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
      );
}
