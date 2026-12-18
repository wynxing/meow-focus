// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/models/app_models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';

class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({super.key});

  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  String _selectedCategory = 'all';
  String? _busyItemId;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final items = _selectedCategory == 'all'
        ? state.shopCatalog
        : state.shopCatalog
            .where((e) => e.category == _selectedCategory)
            .toList();

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('喵喵杂货铺', style: Theme.of(context).textTheme.headlineSmall),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.honeyGold.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        const Text('🪙'),
                        const SizedBox(width: 4),
                        Text('${state.self.coins}',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterChip('all', '全部'),
                    _filterChip('staple', '主食'),
                    _filterChip('snack', '零食'),
                    _filterChip('toy', '玩具'),
                    _filterChip('decor', '小屋装扮'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final item = items[i];
                    final inv = _findInventory(state.inventory, item.id);
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 24,
                              backgroundColor: AppTheme.linenWall,
                              child: AssetManifest.itemIconAsset(item.id) != null
                                  ? Image.asset(
                                      AssetManifest.itemIconAsset(item.id)!,
                                      width: 34,
                                      height: 34,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => Text(_emojiFor(item.category),
                                          style: const TextStyle(fontSize: 22)),
                                    )
                                  : Text(_emojiFor(item.category),
                                      style: const TextStyle(fontSize: 22)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          item.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15),
                                        ),
                                      ),
                                      if (inv != null && inv.quantity > 0) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          (item.category == 'decor' || item.category == 'toy')
                                              ? (inv.isEquipped ? '已摆放' : '已拥有')
                                              : '背包 x${inv.quantity}',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.sageGreen,
                                              fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(item.description,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.warmPencilLine)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if ((item.category == 'decor' || item.category == 'toy') &&
                                inv != null &&
                                inv.quantity > 0)
                              OutlinedButton(
                                onPressed: _busyItemId != null
                                    ? null
                                    : () async {
                                        final messenger = ScaffoldMessenger.of(context);
                                        setState(() => _busyItemId = item.id);
                                        final err = await controller.toggleEquipDecor(item.id);
                                        if (!mounted) return;
                                        setState(() => _busyItemId = null);
                                        if (err != null) {
                                          messenger.showSnackBar(SnackBar(content: Text(err)));
                                        }
                                      },
                                child: Text(_busyItemId == item.id
                                    ? '处理中'
                                    : (inv.isEquipped ? '收起' : '摆上')),
                              )
                            else
                              FilledButton(
                                onPressed: _busyItemId != null
                                    ? null
                                    : () async {
                                        final messenger = ScaffoldMessenger.of(context);
                                        setState(() => _busyItemId = item.id);
                                        final msg = await controller.buyItem(item.id);
                                        if (!mounted) return;
                                        setState(() => _busyItemId = null);
                                        messenger.showSnackBar(
                                            SnackBar(content: Text(msg)));
                                      },
                                child: Text(_busyItemId == item.id
                                    ? '购买中'
                                    : '🪙 ${item.price}'),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterChip(String id, String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _selectedCategory == id,
          onSelected: (_) => setState(() => _selectedCategory = id),
        ),
      );

  InventoryItem? _findInventory(List<InventoryItem> list, String itemId) {
    for (final entry in list) {
      if (entry.itemId == itemId) return entry;
    }
    return null;
  }

  String _emojiFor(String category) {
    switch (category) {
      case 'staple':
        return '🥣';
      case 'snack':
        return '🐟';
      case 'toy':
        return '🪶';
      case 'decor':
        return '🪴';
      default:
        return '🎁';
    }
  }
}
