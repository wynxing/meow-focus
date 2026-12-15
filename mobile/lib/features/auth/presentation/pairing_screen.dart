// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/providers/app_providers.dart';

class PairingScreen extends ConsumerStatefulWidget {
  const PairingScreen({super.key});

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  final _catNameCtrl = TextEditingController(text: '团子');
  final _codeCtrl = TextEditingController();
  String _selectedBreed = 'orange';

  @override
  void dispose() {
    _catNameCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    const breeds = ['orange', 'calico', 'ragdoll', 'british_shorthair', 'siamese'];

    return Scaffold(
      appBar: AppBar(
        title: const Text('领养与 1v1 配对'),
        backgroundColor: Colors.transparent,
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => context.go('/room')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('1. 挑选初始猫咪品种', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: breeds.map((b) => ChoiceChip(label: Text(AssetManifest.breedDisplayName(b)), selected: _selectedBreed == b, onSelected: (_) => setState(() => _selectedBreed = b))).toList()),
            const SizedBox(height: 14),
            TextField(controller: _catNameCtrl, decoration: InputDecoration(labelText: '给小猫起个名字', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none))),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                controller.adoptCat(_catNameCtrl.text.trim().isEmpty ? '团子' : _catNameCtrl.text, _selectedBreed);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已发起领养，分享配对码 ${state.inviteCode} 给另一半吧')));
              },
              child: Text('发起领养（当前邀请码：${state.inviteCode}）'),
            ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 16),
            const Text('2. 或者输入对方配对码加入小屋', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            TextField(controller: _codeCtrl, decoration: InputDecoration(hintText: '例如 MEOW01', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none))),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () {
                controller.completePairing(_codeCtrl.text);
                context.go('/room');
              },
              child: const Text('输入配对码并进入小屋'),
            ),
          ],
        ),
      ),
    );
  }
}
