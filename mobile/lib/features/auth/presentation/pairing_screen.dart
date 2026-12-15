// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';

class PairingScreen extends ConsumerStatefulWidget {
  const PairingScreen({super.key});

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  final _serverCtrl = TextEditingController(text: 'http://localhost:8080/api/v1');
  final _nicknameCtrl = TextEditingController(text: '小橘同学');
  final _catNameCtrl = TextEditingController(text: '团子');
  final _codeCtrl = TextEditingController();
  String _selectedBreed = 'orange';
  bool _connecting = false;
  bool _adopting = false;
  bool _pairing = false;

  @override
  void initState() {
    super.initState();
    final state = ref.read(appControllerProvider);
    _serverCtrl.text = state.serverUrl;
    _nicknameCtrl.text = state.self.nickname;
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _nicknameCtrl.dispose();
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
        title: const Text('联调与 1v1 配对'),
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go('/room'),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('0. 后端服务连接', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: state.isOnline
                                ? AppTheme.sageGreen.withValues(alpha: 0.28)
                                : AppTheme.linenWall,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            state.isOnline ? '已连线 #${state.self.userId}' : '本地演示',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _serverCtrl,
                      decoration: InputDecoration(
                        labelText: '后端 API 地址',
                        hintText: 'http://localhost:8080/api/v1',
                        filled: true,
                        fillColor: AppTheme.creamPaper,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(
                          label: const Text('本机 localhost', style: TextStyle(fontSize: 11)),
                          onPressed: () => _serverCtrl.text = 'http://localhost:8080/api/v1',
                        ),
                        ActionChip(
                          label: const Text('安卓模拟器 10.0.2.2', style: TextStyle(fontSize: 11)),
                          onPressed: () => _serverCtrl.text = 'http://10.0.2.2:8080/api/v1',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _nicknameCtrl,
                      decoration: InputDecoration(
                        labelText: '我的昵称',
                        filled: true,
                        fillColor: AppTheme.creamPaper,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: _connecting
                                ? null
                                : () async {
                                    setState(() => _connecting = true);
                                    final msg = await controller.connectAndLogin(
                                      serverUrl: _serverCtrl.text,
                                      nickname: _nicknameCtrl.text,
                                    );
                                    if (!context.mounted) return;
                                    _serverCtrl.text = ref.read(appControllerProvider).serverUrl;
                                    setState(() => _connecting = false);
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                                  },
                            child: Text(_connecting ? '连接中...' : '连接并登录'),
                          ),
                        ),
                        if (state.isOnline) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () {
                              controller.disconnectToDemo();
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已切回本地演示模式')),
                              );
                            },
                            child: const Text('切回演示'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text('1. 挑选初始猫咪品种', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: breeds
                  .map((b) => ChoiceChip(
                        label: Text(AssetManifest.breedDisplayName(b)),
                        selected: _selectedBreed == b,
                        onSelected: (_) => setState(() => _selectedBreed = b),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _catNameCtrl,
              decoration: InputDecoration(
                labelText: '给小猫起个名字',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            if (state.isOnline && (state.isPaired || state.inviteCode.isNotEmpty))
              Card(
                color: AppTheme.sageGreen.withValues(alpha: 0.16),
                margin: const EdgeInsets.only(bottom: 14),
                child: ListTile(
                  title: Text(
                    state.isPaired
                        ? '已与 ${state.partner.nickname} 配对成功'
                        : '当前配对码：${state.inviteCode}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: Text(
                    state.isPaired
                        ? '如需更换猫咪或解除配对，请到「我们」页面发起解绑'
                        : '把邀请码发给另一半，对方输入后即可进入同一间小屋',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: state.inviteCode.isEmpty
                      ? null
                      : TextButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: state.inviteCode));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('已复制配对码：${state.inviteCode}')),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('复制'),
                        ),
                ),
              ),
            FilledButton(
              onPressed: _adopting
                  ? null
                  : () async {
                      setState(() => _adopting = true);
                      final catName = _catNameCtrl.text.trim().isEmpty ? '团子' : _catNameCtrl.text.trim();
                      final msg = await controller.adoptCat(catName, _selectedBreed);
                      if (!context.mounted) return;
                      setState(() => _adopting = false);
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                    },
              child: Text(_adopting
                  ? '提交中...'
                  : (state.inviteCode.isEmpty
                      ? '发起领养并生成配对码'
                      : '发起领养（当前邀请码：${state.inviteCode}）')),
            ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 16),
            const Text('2. 或者输入对方配对码加入小屋', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            TextField(
              controller: _codeCtrl,
              decoration: InputDecoration(
                hintText: '例如 MEOW01',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _pairing
                  ? null
                  : () async {
                      setState(() => _pairing = true);
                      final err = await controller.completePairing(_codeCtrl.text);
                      if (!context.mounted) return;
                      setState(() => _pairing = false);
                      if (err != null) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                        return;
                      }
                      context.go('/room');
                    },
              child: Text(_pairing ? '配对中...' : '输入配对码并进入小屋'),
            ),
          ],
        ),
      ),
    );
  }
}
