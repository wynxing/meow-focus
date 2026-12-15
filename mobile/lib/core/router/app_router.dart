// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/pairing_screen.dart';
import '../../features/couple/presentation/couple_screen.dart';
import '../../features/focus/presentation/focus_screen.dart';
import '../../features/room/presentation/room_screen.dart';
import '../../features/shop/presentation/shop_screen.dart';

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

class _HomeShell extends StatelessWidget {
  const _HomeShell({required this.navigationShell});
  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: navigationShell.goBranch,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: '小屋'),
          NavigationDestination(icon: Icon(Icons.timer_rounded), label: '专注'),
          NavigationDestination(icon: Icon(Icons.storefront_rounded), label: '商店'),
          NavigationDestination(icon: Icon(Icons.favorite_rounded), label: '我们'),
        ],
      ),
    );
  }
}
