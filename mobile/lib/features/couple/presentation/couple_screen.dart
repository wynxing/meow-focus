import 'package:flutter/material.dart';

class CoupleScreen extends StatelessWidget {
  const CoupleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Center(
          child: Text('“我们”双人看板（今日专注 / 喂食次数 / 纪念相册占位）'),
        ),
      ),
    );
  }
}
