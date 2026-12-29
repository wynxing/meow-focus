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
  final _passwordFieldKey = GlobalKey();
  final _confirmFieldKey = GlobalKey();
  late _AccountAction _action;
  bool _busy = false;
  String? _error;
  String? _passwordError;
  AccountPasswordPolicy? _policy;
  bool _loadingPolicy = false;
  bool _policyFailed = false;
  bool _attempted = false;
  bool _showPassword = false;
  bool _showConfirm = false;
  bool _showOldPassword = false;

  @override
  void initState() {
    super.initState();
    _action = widget.online
        ? _AccountAction.changePassword
        : _AccountAction.login;
    if (_action == _AccountAction.changePassword) _loadPolicy();
  }

  Future<void> _loadPolicy() async {
    if (_loadingPolicy || _policy != null) return;
    setState(() {
      _loadingPolicy = true;
      _policyFailed = false;
    });
    try {
      final policy = await widget.controller.passwordPolicyForServer(
        widget.serverUrl,
      );
      if (mounted) setState(() => _policy = policy);
    } catch (_) {
      if (mounted) setState(() => _policyFailed = true);
    } finally {
      if (mounted) setState(() => _loadingPolicy = false);
    }
  }

  void _edited({bool password = false}) {
    setState(() {
      _error = null;
      if (password) _passwordError = null;
    });
  }

  String? get _confirmationError {
    if (_confirmPassword.text.isEmpty) {
      return _attempted ? '请再次输入新密码。' : null;
    }
    return _password.text == _confirmPassword.text ? null : '两次输入的新密码不一致。';
  }

  String? get _localPasswordError {
    final policy = _policy;
    if (policy == null || policy == AccountPasswordPolicy.unknown) return null;
    if (_password.text.isEmpty && !_attempted) return null;
    final n = _password.text.runes.length;
    if (n < policy.minLength) return '密码至少 ${policy.minLength} 个字符。';
    if (n > 128) return '密码最多 128 个字符。';
    if (policy.requiresLetterAndDigit && !policy.hasLetter(_password.text)) {
      return '密码缺少英文字母。';
    }
    if (policy.requiresLetterAndDigit && !policy.hasDigit(_password.text)) {
      return '密码缺少数字。';
    }
    return null;
  }

  Widget _rule(String label, bool ok) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.radio_button_unchecked,
            size: 16,
            color: ok ? colors.primary : colors.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  Widget _passwordRules() {
    final policy = _policy;
    if (_loadingPolicy) return const Text('正在确认服务器密码规则…');
    if (_policyFailed) {
      return Row(
        children: [
          const Expanded(child: Text('无法获取密码规则。')),
          TextButton(onPressed: _loadPolicy, child: const Text('重试')),
        ],
      );
    }
    if (policy == null || policy == AccountPasswordPolicy.unknown) {
      return const Text('服务器密码规则暂不受支持，请更新应用。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _rule(
          '${policy.minLength}～128 个字符',
          policy.validLength(_password.text),
        ),
        if (policy.requiresLetterAndDigit) ...[
          _rule('至少一个英文字母', policy.hasLetter(_password.text)),
          _rule('至少一个数字', policy.hasDigit(_password.text)),
          const Text('大写字母和符号可选，越长越安全。'),
        ],
        const Text('常见或泄漏密码会被拒绝，如 password123。'),
      ],
    );
  }

  void _revealField(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = key.currentContext;
      if (mounted && context != null) {
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 160),
          alignment: 0.2,
        );
      }
    });
  }

  Widget _visibility(bool visible, VoidCallback toggle) => IconButton(
    tooltip: visible ? '隐藏密码' : '显示密码',
    onPressed: _busy ? null : toggle,
    icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
  );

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
      _passwordError = null;
      _attempted = false;
      _showPassword = false;
      _showConfirm = false;
      _password.clear();
      _confirmPassword.clear();
      _code.clear();
    });
    if (value != _AccountAction.login) _loadPolicy();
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
    if (_action != _AccountAction.login) {
      setState(() {
        _attempted = true;
        _error = null;
      });
      final policy = _policy;
      if (policy == null || policy == AccountPasswordPolicy.unknown) {
        setState(() => _error = '请先确认服务器密码规则。');
        return;
      }
      if (!policy.allows(_password.text)) {
        _revealField(_passwordFieldKey);
        return;
      }
      if (_confirmationError != null) {
        _revealField(_confirmFieldKey);
        return;
      }
      if (_action == _AccountAction.changePassword &&
          _oldPassword.text.isEmpty) {
        setState(() => _error = '请输入当前密码。');
        return;
      }
      if (_action != _AccountAction.changePassword &&
          _code.text.trim().isEmpty) {
        setState(
          () =>
              _error = _action == _AccountAction.claim ? '请输入邀请码。' : '请输入恢复码。',
        );
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
      _passwordError = null;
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
        final passwordRejected =
            error is AccountFailure && error.code == 'password_policy';
        setState(() {
          if (error is AccountFailure && error.code == 'password_policy') {
            _passwordError = error.message;
          } else {
            _error = error is AccountFailure ? error.message : '认证失败，请稍后重试。';
          }
        });
        if (passwordRejected) _revealField(_passwordFieldKey);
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
                          label: const Text('邀请码注册'),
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
                    const Text('输入管理员发放的一次性邀请码。配对码不能用于注册；认领旧账号会保留原共养记录。'),
                  if (_action == _AccountAction.recover)
                    const Text('输入先前安全保存的一次性恢复码。成功后旧登录会话将被撤销。'),
                  if (change)
                    const Text('更新密码会撤销所有旧登录，并生成新的恢复码。当前密码符合新规则时也可再次使用。'),
                  const SizedBox(height: 8),
                  if (!change)
                    TextField(
                      controller: _login,
                      enabled: !_busy,
                      onChanged: (_) => _edited(),
                      autocorrect: false,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(labelText: '登录名'),
                    ),
                  if (change)
                    TextField(
                      controller: _oldPassword,
                      enabled: !_busy,
                      onChanged: (_) => _edited(),
                      obscureText: !_showOldPassword,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: '当前密码',
                        suffixIcon: _visibility(
                          _showOldPassword,
                          () => setState(
                            () => _showOldPassword = !_showOldPassword,
                          ),
                        ),
                      ),
                    ),
                  if (!change && !signIn)
                    TextField(
                      controller: _code,
                      enabled: !_busy,
                      onChanged: (_) => _edited(),
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: _action == _AccountAction.claim
                            ? '邀请码 / 认领码'
                            : '恢复码',
                      ),
                    ),
                  TextField(
                    key: _passwordFieldKey,
                    controller: _password,
                    enabled: !_busy,
                    onChanged: (_) => _edited(password: true),
                    obscureText: !_showPassword,
                    enableSuggestions: false,
                    autocorrect: false,
                    autofillHints: [
                      signIn
                          ? AutofillHints.password
                          : AutofillHints.newPassword,
                    ],
                    decoration: InputDecoration(
                      labelText: signIn ? '密码' : '新密码',
                      suffixIcon: _visibility(
                        _showPassword,
                        () => setState(() => _showPassword = !_showPassword),
                      ),
                      errorText: !signIn
                          ? (_passwordError ?? _localPasswordError)
                          : null,
                      errorMaxLines: 2,
                    ),
                  ),
                  if (!signIn) ...[
                    const SizedBox(height: 6),
                    _passwordRules(),
                    TextField(
                      key: _confirmFieldKey,
                      controller: _confirmPassword,
                      enabled: !_busy,
                      onChanged: (_) => _edited(),
                      obscureText: !_showConfirm,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: '再次输入新密码',
                        suffixIcon: _visibility(
                          _showConfirm,
                          () => setState(() => _showConfirm = !_showConfirm),
                        ),
                        errorText: _confirmationError,
                        helperText:
                            _confirmPassword.text.isNotEmpty &&
                                _confirmPassword.text == _password.text
                            ? '两次密码一致'
                            : null,
                      ),
                    ),
                  ],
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
