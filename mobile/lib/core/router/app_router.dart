// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/pairing_screen.dart';
import '../../features/couple/presentation/couple_screen.dart';
import '../../features/focus/presentation/focus_screen.dart';
import '../../features/room/presentation/room_screen.dart';
import '../../features/shop/presentation/shop_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/paper_ui.dart';

final appRouter = GoRouter(
  initialLocation: '/room',
  routes: [
    GoRoute(
      path: '/pairing',
      builder: (_, __) => const PairingScreen(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) => _HomeShell(
        navigationShell: navigationShell,
      ),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/room', builder: (_, __) => const RoomScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/focus', builder: (_, __) => const FocusScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/shop', builder: (_, __) => const ShopScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/couple', builder: (_, __) => const CoupleScreen())],
        ),
      ],
    ),
  ],
);

class _HomeShell extends StatefulWidget {
  const _HomeShell({required this.navigationShell});
  final StatefulNavigationShell navigationShell;

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  bool _exitDialogOpen = false;

  Future<void> _handleBack() async {
    final shell = widget.navigationShell;
    if (_exitDialogOpen) return;
    // Bottom tabs are sibling destinations, not a browser-style history.
    // Return directly to the primary tab; goBranch keeps each tab's state.
    // Actual pushed routes and overlays are popped by their Navigator first.
    if (shell.currentIndex != 0) {
      shell.goBranch(0);
      return;
    }
    // At the primary tab, require explicit confirmation before leaving.
    // In particular, do not implicitly abort a running focus session.
    _exitDialogOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('退出 MeowFocus？'),
          content: const Text('确定要返回手机桌面吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('继续使用'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('退出应用'),
            ),
          ],
        ),
      );
      if (mounted && confirmed == true) {
        await SystemNavigator.pop();
      }
    } finally {
      _exitDialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final page = Scaffold(
      backgroundColor: AppTheme.risoPaper,
      body: navigationShell,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppTheme.risoPaper,
          border: Border(top: BorderSide(color: AppTheme.risoInk, width: 1.6)),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: Colors.transparent,
              elevation: 0,
              surfaceTintColor: Colors.transparent,
              height: 62,
              indicatorColor: AppTheme.risoTerracotta,
              indicatorShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppTheme.risoInk, width: 1.4),
              ),
              labelTextStyle: WidgetStateProperty.resolveWith(
                (states) => TextStyle(
                  fontFamily: 'MeowSans',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: states.contains(WidgetState.selected) ? AppTheme.risoTerracottaDeep : AppTheme.risoInk,
                ),
              ),
            ),
          ),
          child: NavigationBar(
            selectedIndex: navigationShell.currentIndex,
            onDestinationSelected: navigationShell.goBranch,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: const [
              NavigationDestination(
                icon: RisoGlyph(RisoGlyphKind.home, size: 22),
                selectedIcon: RisoGlyph(RisoGlyphKind.home, size: 22, color: AppTheme.risoPaper),
                label: '小屋',
              ),
              NavigationDestination(
                icon: RisoGlyph(RisoGlyphKind.timer, size: 22),
                selectedIcon: RisoGlyph(RisoGlyphKind.timer, size: 22, color: AppTheme.risoPaper),
                label: '专注',
              ),
              NavigationDestination(
                icon: RisoGlyph(RisoGlyphKind.shop, size: 22),
                selectedIcon: RisoGlyph(RisoGlyphKind.shop, size: 22, color: AppTheme.risoPaper),
                label: '商店',
              ),
              NavigationDestination(
                icon: RisoGlyph(RisoGlyphKind.heart, size: 22),
                selectedIcon: RisoGlyph(RisoGlyphKind.heart, size: 22, color: AppTheme.risoPaper),
                label: '我们',
              ),
            ],
          ),
        ),
      ),
    );
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: page,
    );
  }
}
