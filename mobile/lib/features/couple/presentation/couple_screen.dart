// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';

class CoupleScreen extends ConsumerWidget {
  const CoupleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('我们的小屋记录', style: Theme.of(context).textTheme.headlineSmall),
                TextButton(onPressed: () => context.go('/pairing'), child: const Text('配对设置')),
              ],
            ),
            const SizedBox(height: 8),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [_metric('共养天数', '${state.daysTogether}天'), _metric('双人同频', '${state.totalDualSyncs}次'), _metric('配对码', state.inviteCode)]))),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _partnerCard(name: '${state.self.nickname}（我）', focusMin: state.self.todayFocusMinutes, feedCount: state.self.todayFeedCount)),
                const SizedBox(width: 10),
                Expanded(child: _partnerCard(name: state.partner.nickname, focusMin: state.partner.todayFocusMinutes, feedCount: state.partner.todayFeedCount)),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              child: Column(
                children: [
                  SwitchListTile(title: const Text('假期小窝模式（48小时暂停掉饱腹）'), subtitle: const Text('出差或闭关备考时开启，防止猫猫饿哭'), value: state.cat.vacationActive, onChanged: (_) => controller.toggleVacationMode()),
                  const Divider(height: 1),
                  ListTile(
                    title: Text(state.unbindCooling ? '解绑冷静期中（24小时后生效）' : '解除共同领养', style: const TextStyle(color: AppTheme.cocoaText)),
                    subtitle: const Text('保留个人专注记录与金币，原猫咪封存入纪念相册'),
                    trailing: TextButton(onPressed: controller.requestUnbind, child: Text(state.unbindCooling ? '撤销解绑' : '发起解绑')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text('最近投喂与黑板留言', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 8),
            ...state.feedLogs.map((log) => Card(margin: const EdgeInsets.only(bottom: 8), child: ListTile(leading: const CircleAvatar(backgroundColor: AppTheme.linenWall, child: Text('🐾')), title: Text('${log.fedByName} 喂了 ${log.itemName}'), subtitle: Text(log.note), trailing: Text(log.timeLabel, style: const TextStyle(fontSize: 12, color: AppTheme.warmPencilLine))))),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value) => Column(children: [Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.cocoaText)), const SizedBox(height: 4), Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.warmPencilLine))]);

  Widget _partnerCard({required String name, required int focusMin, required int feedCount}) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 8), Text('今日专注：$focusMin 分钟', style: const TextStyle(fontSize: 13)), const SizedBox(height: 4), Text('今日喂食：$feedCount 次', style: const TextStyle(fontSize: 13))])));
}
