// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../../core/account/secure_account_api.dart';
import '../../../core/providers/app_providers.dart';

enum _AccountAction { login, claim, recover, changePassword }

class SecureAccountDialog extends StatefulWidget {
  const SecureAccountDialog({
    super.key,
    required this.controller,
    required this.serverUrl,
    required this.online,
    this.allowClearLocal = false,
  });

  final AppController controller;
  final String serverUrl;
  final bool online;
  final bool allowClearLocal;

  @override
  State<SecureAccountDialog> createState() => _SecureAccountDialogState();
}

class _SecureAccountDialogState extends State<SecureAccountDialog> {
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _oldPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  late _AccountAction _action;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _action = widget.online
        ? _AccountAction.changePassword
        : _AccountAction.login;
  }

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    _code.dispose();
    _oldPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _select(_AccountAction value) {
    setState(() {
      _action = value;
      _error = null;
      _password.clear();
      _confirmPassword.clear();
      _code.clear();
    });
  }

  Future<void> _showRecovery(AccountEnrollment enrollment) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('请保存账号 #${enrollment.userId} 的恢复码'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('恢复码只能使用一次，请保存到自己的密码管理器。不要在聊天中发送或与搭档共用。'),
                const SizedBox(height: 12),
                SelectableText(enrollment.recoveryCode),
                const SizedBox(height: 8),
                TextButton.icon(
                  icon: const Icon(Icons.copy),
                  label: const Text('复制恢复码'),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: enrollment.recoveryCode),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(content: Text('已复制，请妥善保管并清除剪贴板')),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('我已安全保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_action != _AccountAction.login &&
        _password.text != _confirmPassword.text) {
      setState(() => _error = '两次输入的新密码不一致。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_action == _AccountAction.login) {
        final result = await widget.controller.connectSecureAccount(
          serverUrl: widget.serverUrl,
          login: _login.text,
          password: _password.text,
        );
        if (!mounted) return;
        if (result.startsWith('已安全登录')) {
          _password.clear();
          Navigator.of(context).pop(result);
          return;
        }
        setState(() => _error = result);
      } else {
        final AccountEnrollment enrollment;
        if (_action == _AccountAction.changePassword) {
          enrollment = await widget.controller.changeSecurePassword(
            _oldPassword.text,
            _password.text,
          );
        } else {
          enrollment = await widget.controller.enrollSecureAccount(
            serverUrl: widget.serverUrl,
            login: _login.text,
            password: _password.text,
            code: _code.text.trim(),
            recover: _action == _AccountAction.recover,
          );
        }
        if (!mounted) return;
        _password.clear();
        _code.clear();
        _oldPassword.clear();
        _confirmPassword.clear();
        await _showRecovery(enrollment);
        if (!mounted) return;
        if (_action == _AccountAction.changePassword) {
          Navigator.of(context).pop('密码与恢复码已更新，请重新登录。');
          return;
        }
        _select(_AccountAction.login);
        setState(() => _error = '账号已就绪，请使用刚设置的密码登录。');
      }
    } catch (error) {
      if (mounted) {
        setState(
          () =>
              _error = error is AccountFailure ? error.message : '认证失败，请稍后重试。',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearLocal() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除本机登录凭据？'),
        content: const Text(
          '不会删除猫咪、共养、专注记录或本机计时日志。之后需要重新输入账号密码；离线时不能保证服务端会话已撤销。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清除本机凭据'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busy = true);
    final result = await widget.controller.signOutSecureAccount();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final change = _action == _AccountAction.changePassword;
    final signIn = _action == _AccountAction.login;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(change ? '账号保护' : '安全账号'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: AutofillGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.serverUrl,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  if (!change)
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('登录'),
                          selected: signIn,
                          onSelected: _busy
                              ? null
                              : (_) => _select(_AccountAction.login),
                        ),
                        ChoiceChip(
                          label: const Text('认领 / 新邀请'),
                          selected: _action == _AccountAction.claim,
                          onSelected: _busy
                              ? null
                              : (_) => _select(_AccountAction.claim),
                        ),
                        ChoiceChip(
                          label: const Text('找回账号'),
                          selected: _action == _AccountAction.recover,
                          onSelected: _busy
                              ? null
                              : (_) => _select(_AccountAction.recover),
                        ),
                      ],
                    ),
                  if (_action == _AccountAction.claim)
                    const Text('请向管理员获取一次性账号邀请。旧用户认领后原共养记录保留，配对码不是账号邀请。'),
                  if (_action == _AccountAction.recover)
                    const Text('输入先前安全保存的一次性恢复码。成功后旧登录会话将被撤销。'),
                  if (change)
                    const Text('更新密码会撤销所有旧登录，并生成新的恢复码。若仅需更换恢复码，可再次填写当前密码。'),
                  const SizedBox(height: 8),
                  if (!change)
                    TextField(
                      controller: _login,
                      enabled: !_busy,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(labelText: '登录名'),
                    ),
                  if (change)
                    TextField(
                      controller: _oldPassword,
                      enabled: !_busy,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: '当前密码'),
                    ),
                  if (!change && !signIn)
                    TextField(
                      controller: _code,
                      enabled: !_busy,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: _action == _AccountAction.claim
                            ? '管理员邀请 / 认领码'
                            : '恢复码',
                      ),
                    ),
                  TextField(
                    controller: _password,
                    enabled: !_busy,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    autofillHints: [
                      signIn
                          ? AutofillHints.password
                          : AutofillHints.newPassword,
                    ],
                    decoration: InputDecoration(
                      labelText: signIn ? '密码' : '新密码（至少15字符）',
                    ),
                  ),
                  if (!signIn)
                    TextField(
                      controller: _confirmPassword,
                      enabled: !_busy,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: '再次输入新密码'),
                    ),
                  if (widget.allowClearLocal && !widget.online)
                    TextButton(
                      onPressed: _busy ? null : _clearLocal,
                      child: const Text('清除本机登录凭据'),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(
              _busy
                  ? '处理中…'
                  : signIn
                  ? '安全登录'
                  : change
                  ? '更新密码'
                  : '提交',
            ),
          ),
        ],
      ),
    );
  }
}
