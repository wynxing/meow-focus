// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/models/app_models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';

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
        : state.shopCatalog.where((e) => e.category == _selectedCategory).toList();

    return Scaffold(
      backgroundColor: AppTheme.risoPaper,
      body: Stack(
        children: [
          const Positioned.fill(child: PaperGrain(opacity: 0.35)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const RisoGlyph(RisoGlyphKind.shop, size: 24),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '喵喵杂货铺',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: 'MeowSans', fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkTag(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const RisoGlyph(RisoGlyphKind.coin, size: 19),
                            const SizedBox(width: 5),
                            Text(
                              '${state.self.coins}',
                              style: const TextStyle(fontFamily: 'MeowSans', fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (controller.hasPendingSharedAction)
                    TextButton(
                      onPressed: _busyItemId != null ? null : () async {
                        final msg = await controller.confirmPendingSharedAction();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                      },
                      child: const Text('确认或重试上一笔'),
                    ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 4, top: 2),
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
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (ctx, i) {
                        final item = items[i];
                        final inv = _findInventory(state.inventory, item.id);
                        final iconAsset =
                            AssetManifest.v2ItemIconAsset(item.id) ?? AssetManifest.itemIconAsset(item.id);
                        final ownedDecorOrToy = (item.category == 'decor' || item.category == 'toy') &&
                            inv != null &&
                            inv.quantity > 0;
                        return InkPanel(
                          radius: 16,
                          padding: const EdgeInsets.all(11),
                          shadowOffset: const Offset(2.5, 3.5),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFBF8EF),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppTheme.risoInk, width: 1.4),
                                ),
                                child: iconAsset != null
                                    ? Image.asset(
                                        iconAsset,
                                        width: 38,
                                        height: 38,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => Text(_emojiFor(item.category),
                                            style: const TextStyle(fontSize: 22)),
                                      )
                                    : Text(_emojiFor(item.category), style: const TextStyle(fontSize: 22)),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: 'MeowSans',
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                              color: AppTheme.risoInk,
                                            ),
                                          ),
                                        ),
                                        if (inv != null && inv.quantity > 0 && !ownedDecorOrToy) ...[
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              '背包 x${inv.quantity}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontFamily: 'MeowSans',
                                                fontSize: 10.5,
                                                color: AppTheme.risoTerracottaDeep,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      item.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'MeowSans',
                                        fontSize: 11,
                                        height: 1.3,
                                        color: AppTheme.risoInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              PaperButton(
                                height: 38,
                                fontSize: 12.5,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                primary: !ownedDecorOrToy,
                                label: ownedDecorOrToy
                                    ? (_busyItemId == item.id
                                        ? '处理中'
                                        : (inv.isEquipped ? '收起' : '摆上'))
                                    : (_busyItemId == item.id ? '购买中' : '🪙 ${item.price}'),
                                onPressed: _busyItemId != null
                                    ? null
                                    : () async {
                                        final messenger = ScaffoldMessenger.of(context);
                                        setState(() => _busyItemId = item.id);
                                        if (ownedDecorOrToy) {
                                          final err = await controller.toggleEquipDecor(item.id);
                                          if (!mounted) return;
                                          setState(() => _busyItemId = null);
                                          if (err != null) {
                                            messenger.showSnackBar(SnackBar(content: Text(err)));
                                          }
                                        } else {
                                          final msg = await controller.buyItem(item.id);
                                          if (!mounted) return;
                                          setState(() => _busyItemId = null);
                                          messenger.showSnackBar(SnackBar(content: Text(msg)));
                                        }
                                      },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String id, String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: RisoChip(
          label: label,
          selected: _selectedCategory == id,
          onTap: () => setState(() => _selectedCategory = id),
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
