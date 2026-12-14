import 'package:flutter/material.dart';

class ShopScreen extends StatelessWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Center(
          child: Text('商店页（日常口粮 / 零食 / 2.5D 小屋装扮占位）'),
        ),
      ),
    );
  }
}
