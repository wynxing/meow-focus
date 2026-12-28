// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/assets/asset_manifest.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/paper_ui.dart';
import '../../../core/update/update_panel.dart';
import '../../../core/notifications/quiet_notification_panel.dart';
import 'secure_account_dialog.dart';

class PairingScreen extends ConsumerStatefulWidget {
  const PairingScreen({super.key});

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  final _serverCtrl = TextEditingController(
    text: 'http://localhost:8080/api/v1',
  );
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

  InputDecoration _fieldDecoration({String? label, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(
        fontFamily: 'MeowSans',
        fontSize: 12,
        color: AppTheme.risoInk,
      ),
      hintStyle: const TextStyle(
        fontFamily: 'MeowSans',
        fontSize: 12.5,
        color: AppTheme.risoWarmGrey,
      ),
      filled: true,
      fillColor: const Color(0xFFFBF8EF),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.risoInk, width: 1.4),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppTheme.risoTerracottaDeep,
          width: 1.8,
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: const TextStyle(
      fontFamily: 'MeowSans',
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: AppTheme.risoInk,
    ),
  );

  void _returnToPreviousPage(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      // A direct /pairing deep link has no caller to return to.
      context.go('/room');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    const breeds = [
      'orange',
      'calico',
      'ragdoll',
      'british_shorthair',
      'siamese',
    ];

    final page = Scaffold(
      backgroundColor: AppTheme.risoPaper,
      body: Stack(
        children: [
          const Positioned.fill(child: PaperGrain(opacity: 0.35)),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: Row(
                    children: [
                      PaperIconButton(
                        tooltip: '返回',
                        size: 38,
                        onPressed: () => _returnToPreviousPage(context),
                        child: const RisoGlyph(RisoGlyphKind.back, size: 18),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          '配对设置',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'MeowSans',
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.risoInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      InkPanel(
                        radius: 16,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Text(
                                  '服务器',
                                  style: TextStyle(
                                    fontFamily: 'MeowSans',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.risoInk,
                                  ),
                                ),
                                const Spacer(),
                                InkTag(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  color: state.isOnline
                                      ? AppTheme.risoPowderBlue.withValues(
                                          alpha: 0.85,
                                        )
                                      : AppTheme.risoPaper,
                                  child: Text(
                                    state.isOnline
                                        ? '${state.secureAccount ? '安全连线' : '已连线'} #${state.self.userId}'
                                        : state.secureAccount
                                        ? '安全账号待登录'
                                        : '本地演示',
                                    style: const TextStyle(
                                      fontFamily: 'MeowSans',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.risoInk,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _serverCtrl,
                              style: const TextStyle(
                                fontFamily: 'MeowSans',
                                fontSize: 13,
                                color: AppTheme.risoInk,
                              ),
                              decoration: _fieldDecoration(
                                label: '后端 API 地址',
                                hint: 'http://localhost:8080/api/v1',
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                RisoChip(
                                  label: '本机 localhost',
                                  selected: false,
                                  onTap: () => _serverCtrl.text =
                                      'http://localhost:8080/api/v1',
                                ),
                                RisoChip(
                                  label: '安卓模拟器 10.0.2.2',
                                  selected: false,
                                  onTap: () => _serverCtrl.text =
                                      'http://10.0.2.2:8080/api/v1',
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _nicknameCtrl,
                              style: const TextStyle(
                                fontFamily: 'MeowSans',
                                fontSize: 13,
                                color: AppTheme.risoInk,
                              ),
                              decoration: _fieldDecoration(label: '我的昵称'),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: PaperButton(
                                    expand: true,
                                    height: 46,
                                    fontSize: 14.5,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    label: _connecting
                                        ? '连接中...'
                                        : state.isOnline && state.secureAccount
                                        ? '账号管理'
                                        : '连接并登录',
                                    onPressed: _connecting
                                        ? null
                                        : () async {
                                            setState(() => _connecting = true);
                                            final String? msg;
                                            if (state.secureAccount ||
                                                _serverCtrl.text
                                                    .trim()
                                                    .toLowerCase()
                                                    .startsWith('https://')) {
                                              msg = await showDialog<String>(
                                                context: context,
                                                barrierDismissible: false,
                                                builder: (_) =>
                                                    SecureAccountDialog(
                                                      controller: controller,
                                                      serverUrl:
                                                          state.isOnline &&
                                                              state
                                                                  .secureAccount
                                                          ? state.serverUrl
                                                          : _serverCtrl.text,
                                                      online:
                                                          state.isOnline &&
                                                          state.secureAccount,
                                                      allowClearLocal:
                                                          state.secureAccount,
                                                    ),
                                              );
                                            } else {
                                              final confirmed =
                                                  await showDialog<bool>(
                                                    context: context,
                                                    builder: (context) =>
                                                        AlertDialog(
                                                          title: const Text(
                                                            '连接旧版测试后端？',
                                                          ),
                                                          content: const Text(
                                                            '旧版仅使用昵称而非真实账号凭据，请只连接你信任的隔离测试服务。正式安全登录请填写 HTTPS 服务器地址。',
                                                          ),
                                                          actions: [
                                                            TextButton(
                                                              onPressed: () =>
                                                                  Navigator.pop(
                                                                    context,
                                                                    false,
                                                                  ),
                                                              child: const Text(
                                                                '取消',
                                                              ),
                                                            ),
                                                            FilledButton(
                                                              onPressed: () =>
                                                                  Navigator.pop(
                                                                    context,
                                                                    true,
                                                                  ),
                                                              child: const Text(
                                                                '继续旧版测试',
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                  );
                                              if (!context.mounted) return;
                                              if (confirmed != true) {
                                                setState(
                                                  () => _connecting = false,
                                                );
                                                return;
                                              }
                                              msg = await controller
                                                  .connectAndLogin(
                                                    serverUrl: _serverCtrl.text,
                                                    nickname:
                                                        _nicknameCtrl.text,
                                                  );
                                            }
                                            if (!context.mounted) return;
                                            _serverCtrl.text = ref
                                                .read(appControllerProvider)
                                                .serverUrl;
                                            setState(() => _connecting = false);
                                            if (msg != null) {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(content: Text(msg)),
                                              );
                                            }
                                          },
                                  ),
                                ),
                                if (state.isOnline) ...[
                                  const SizedBox(width: 8),
                                  PaperButton(
                                    primary: false,
                                    height: 46,
                                    fontSize: 12.5,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    label: '切回演示',
                                    onPressed: () async {
                                      final String msg;
                                      if (state.secureAccount) {
                                        msg = await controller
                                            .signOutSecureAccount();
                                      } else {
                                        controller.disconnectToDemo();
                                        msg = '已切回本地演示模式';
                                      }
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              SnackBar(content: Text(msg)),
                                            );
                                      }
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _sectionTitle('领养猫咪'),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            width: 62,
                            height: 62,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFBF8EF),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: AppTheme.risoInk,
                                width: 1.5,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: AppTheme.risoInk,
                                  offset: Offset(2, 3),
                                  blurRadius: 0,
                                ),
                              ],
                            ),
                            child: Image.asset(
                              AssetManifest.v2CatAsset(
                                _selectedBreed,
                                study: false,
                              ),
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) =>
                                  const RisoGlyph(RisoGlyphKind.paw, size: 30),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _catNameCtrl,
                              style: const TextStyle(
                                fontFamily: 'MeowSans',
                                fontSize: 13,
                                color: AppTheme.risoInk,
                              ),
                              decoration: _fieldDecoration(label: '小猫名字'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: breeds
                            .map(
                              (b) => RisoChip(
                                label: AssetManifest.breedDisplayName(b),
                                selected: _selectedBreed == b,
                                onTap: () => setState(() => _selectedBreed = b),
                              ),
                            )
                            .toList(),
                      ),
                      if (state.isOnline &&
                          (state.isPaired || state.inviteCode.isNotEmpty)) ...[
                        const SizedBox(height: 12),
                        InkPanel(
                          radius: 14,
                          padding: const EdgeInsets.all(12),
                          shadowOffset: const Offset(2, 3),
                          color: AppTheme.risoPowderBlue.withValues(
                            alpha: 0.38,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                state.isPaired
                                    ? '已与 ${state.partner.nickname} 配对成功'
                                    : '当前配对码：${state.inviteCode}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'MeowSans',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: AppTheme.risoInk,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                state.isPaired ? '解除请到「我们」页' : '把配对码发给另一半',
                                style: const TextStyle(
                                  fontFamily: 'MeowSans',
                                  fontSize: 11.5,
                                  color: AppTheme.risoInk,
                                ),
                              ),
                              if (state.inviteCode.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: state.inviteCode),
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                '已复制配对码：${state.inviteCode}',
                                              ),
                                            ),
                                          );
                                    },
                                    child: InkTag(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 5,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const RisoGlyph(
                                            RisoGlyphKind.copy,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          const Text(
                                            '复制',
                                            style: TextStyle(
                                              fontFamily: 'MeowSans',
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.risoInk,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      PaperButton(
                        expand: true,
                        label: _adopting ? '提交中...' : '发起领养',
                        onPressed: _adopting
                            ? null
                            : () async {
                                setState(() => _adopting = true);
                                final catName = _catNameCtrl.text.trim().isEmpty
                                    ? '团子'
                                    : _catNameCtrl.text.trim();
                                final msg = await controller.adoptCat(
                                  catName,
                                  _selectedBreed,
                                );
                                if (!context.mounted) return;
                                setState(() => _adopting = false);
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(SnackBar(content: Text(msg)));
                              },
                      ),
                      const SizedBox(height: 20),
                      const Divider(
                        height: 1,
                        thickness: 1,
                        color: Color(0x3327242A),
                      ),
                      const SizedBox(height: 16),
                      _sectionTitle('加入对方的小屋'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _codeCtrl,
                        style: const TextStyle(
                          fontFamily: 'MeowSans',
                          fontSize: 13,
                          color: AppTheme.risoInk,
                        ),
                        decoration: _fieldDecoration(hint: '例如 MEOW01'),
                      ),
                      const SizedBox(height: 12),
                      PaperButton(
                        expand: true,
                        primary: false,
                        label: _pairing ? '配对中...' : '输入配对码并进入小屋',
                        onPressed: _pairing
                            ? null
                            : () async {
                                setState(() => _pairing = true);
                                final err = await controller.completePairing(
                                  _codeCtrl.text,
                                );
                                if (!context.mounted) return;
                                setState(() => _pairing = false);
                                if (err != null) {
                                  ScaffoldMessenger.of(
                                    context,
                                  ).showSnackBar(SnackBar(content: Text(err)));
                                  return;
                                }
                                context.go('/room');
                              },
                      ),
                      const SizedBox(height: 20),
                      const UpdatePanel(),
                      const SizedBox(height: 16),
                      PaperButton(
                        expand: true,
                        primary: false,
                        label: '低打扰通知',
                        onPressed: () => showQuietNotificationSettings(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return PopScope<Object?>(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _returnToPreviousPage(context);
      },
      child: page,
    );
  }
}
