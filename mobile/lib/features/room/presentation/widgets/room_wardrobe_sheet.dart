// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/assets/asset_manifest.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/paper_ui.dart';

/// The room uses the same catalog/inventory/action journal as the shop.
/// Nothing in this sheet invents local furniture ownership.
void showRoomWardrobe(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.76,
      ),
      child: const _RoomWardrobeSheet(),
    ),
  );
}

class _RoomWardrobeSheet extends ConsumerStatefulWidget {
  const _RoomWardrobeSheet();

  @override
  ConsumerState<_RoomWardrobeSheet> createState() => _RoomWardrobeSheetState();
}

class _RoomWardrobeSheetState extends ConsumerState<_RoomWardrobeSheet> {
  String? _busyItem;
  String? _message;

  static const _hints = {
    'toy_feather': '点点羽毛，猫咪会追着看',
    'decor_sunflower_bed': '轻点猫窝，陪它歇一会儿',
    'decor_window': '给小屋添一束暖阳',
    'decor_starry_wall': '点亮挂毯上的小星星',
  };

  InventoryItem? _owned(AppViewState state, String id) {
    for (final entry in state.inventory) {
      if (entry.itemId == id && entry.quantity > 0) return entry;
    }
    return null;
  }

  Future<void> _act(ShopItem item, InventoryItem? entry) async {
    if (_busyItem != null) return;
    final app = ref.read(appControllerProvider.notifier);
    setState(() {
      _busyItem = item.id;
      _message = null;
    });
    final String message;
    if (entry != null) {
      final next = !entry.isEquipped;
      final error = await app.setDecorEquipped(item.id, next);
      message = error ?? (next ? '已经摆上小屋了' : '已收回小屋背包');
    } else {
      // Existing unique-item receipt flow protects coins from dropped
      // responses, rapid taps and simultaneous partner purchases.
      message = await app.buyItem(item.id);
    }
    if (!mounted) return;
    setState(() {
      _busyItem = null;
      _message = message;
    });
  }

  Future<void> _confirm() async {
    if (_busyItem != null) return;
    setState(() {
      _busyItem = 'pending';
      _message = null;
    });
    final message = await ref
        .read(appControllerProvider.notifier)
        .confirmPendingSharedAction();
    if (!mounted) return;
    setState(() {
      _busyItem = null;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final app = ref.read(appControllerProvider.notifier);
    final items = state.shopCatalog
        .where((item) => item.category == 'toy' || item.category == 'decor')
        .toList();
    final pending = app.hasPendingSharedAction;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: SafeArea(
        top: false,
        child: InkPanel(
          radius: 24,
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const RisoGlyph(RisoGlyphKind.shop, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '装扮小屋',
                      style: TextStyle(
                        fontFamily: 'MeowSans',
                        color: AppTheme.risoInk,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const RisoGlyph(RisoGlyphKind.coin, size: 18),
                  const SizedBox(width: 5),
                  Text(
                    '${state.self.coins}',
                    style: const TextStyle(
                      fontFamily: 'MeowSans',
                      color: AppTheme.risoInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: '关闭装扮',
                    child: PaperButton(
                      label: '关闭',
                      height: 32,
                      fontSize: 12,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      primary: false,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
              const Text(
                '买过一次，就能随心摆放',
                style:
                    TextStyle(fontFamily: 'MeowSans', color: AppTheme.risoInk),
              ),
              if (pending)
                TextButton(
                  onPressed: _busyItem == null ? _confirm : null,
                  child: const Text('确认或重试上一笔'),
                ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 12),
                  itemBuilder: (_, index) {
                    final item = items[index];
                    final owned = _owned(state, item.id);
                    final asset = AssetManifest.v2ItemIconAsset(item.id);
                    final buttonLabel = _busyItem == item.id
                        ? '处理中'
                        : owned == null
                            ? '购买 ${item.price}'
                            : owned.isEquipped
                                ? '收起'
                                : '摆上';
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 46,
                          height: 46,
                          child: asset == null
                              ? const RisoGlyph(RisoGlyphKind.shop, size: 30)
                              : Image.asset(
                                  asset,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const RisoGlyph(
                                      RisoGlyphKind.shop,
                                      size: 30),
                                ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: const TextStyle(
                                  fontFamily: 'MeowSans',
                                  color: AppTheme.risoInk,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                _hints[item.id] ?? item.description,
                                style: const TextStyle(
                                  fontFamily: 'MeowSans',
                                  color: AppTheme.risoInk,
                                  height: 1.3,
                                  fontSize: 11,
                                ),
                              ),
                              if (owned != null)
                                Text(
                                  owned.isEquipped ? '已摆放' : '已拥有',
                                  style: const TextStyle(
                                    fontFamily: 'MeowSans',
                                    color: AppTheme.risoTerracottaDeep,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        PaperButton(
                          key: ValueKey('room-decor-action-${item.id}'),
                          height: 38,
                          fontSize: 12,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          primary: owned == null,
                          label: buttonLabel,
                          onPressed:
                              _busyItem != null || (owned == null && pending)
                                  ? null
                                  : () => _act(item, owned),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text(
                    _message!,
                    key: const ValueKey('room-wardrobe-status'),
                    style: const TextStyle(
                      fontFamily: 'MeowSans',
                      color: AppTheme.risoTerracottaDeep,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
