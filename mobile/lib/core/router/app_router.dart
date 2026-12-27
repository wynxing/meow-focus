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
  // A shell branch is not a new Navigator page. Keep a bounded visit history
  // separately and restore branches through goBranch (not a new route).
  late final List<int> _history;
  bool _exitDialogOpen = false;

  @override
  void initState() {
    super.initState();
    final index = widget.navigationShell.currentIndex;
    _history = [0, if (index != 0) index];
  }

  @override
  void didUpdateWidget(covariant _HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = widget.navigationShell.currentIndex;
    // Also record programmatic navigation, e.g. the room's focus button.
    // A back navigation has already removed the current history entry.
    if (_history.last != index) {
      _history.add(index);
      if (_history.length > 32) {
        _history.removeAt(1); // Keep the home fallback at the bottom.
      }
    }
  }

  Future<void> _handleBack() async {
    final shell = widget.navigationShell;
    // Ignore a duplicate press while a branch change is being rendered.
    if (_history.last != shell.currentIndex || _exitDialogOpen) return;
    if (_history.length > 1) {
      _history.removeLast();
      shell.goBranch(_history.last);
      return;
    }
    // Reaching the original home page is not an instruction to close the app.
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
