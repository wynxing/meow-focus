import 'package:flutter/material.dart';

class RoomScreen extends StatelessWidget {
  const RoomScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Center(
          child: Text('2.5D 治愈小屋首页（猫咪舞台 / 饱腹度 / 喂食黑板占位）'),
        ),
      ),
    );
  }
}
