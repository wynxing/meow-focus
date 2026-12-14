import 'package:flutter/material.dart';

class FocusScreen extends StatelessWidget {
  const FocusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Center(
          child: Text('番茄钟专注页（倒计时 / 白噪音 / 双人同频状态占位）'),
        ),
      ),
    );
  }
}
