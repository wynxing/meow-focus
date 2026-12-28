import 'package:flutter/services.dart';

import 'secure_account_api.dart';

/// Account secrets are never stored in SharedPreferences. Android uses an
/// authenticated-encryption file in noBackupFilesDir with an AndroidKeyStore key.
abstract class AccountVault {
  Future<SecureAccountSession?> read();
  Future<void> write(SecureAccountSession session);
  Future<void> clear();
}

class AndroidAccountVault implements AccountVault {
  const AndroidAccountVault();
  static const _channel = MethodChannel('meow_focus/account_vault');

  @override
  Future<SecureAccountSession?> read() async {
    try {
      final raw = await _channel.invokeMethod<String>('read');
      return raw == null ? null : SecureAccountSession.decode(raw);
    } catch (_) {
      throw const AccountFailure('vault_unavailable');
    }
  }

  @override
  Future<void> write(SecureAccountSession session) async {
    try {
      await _channel.invokeMethod<void>('write', session.encode());
    } catch (_) {
      throw const AccountFailure('vault_unavailable');
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clear');
    } catch (_) {
      throw const AccountFailure('vault_unavailable');
    }
  }
}

class InMemoryAccountVault implements AccountVault {
  SecureAccountSession? _session;
  @override
  Future<SecureAccountSession?> read() async => _session;
  @override
  Future<void> write(SecureAccountSession session) async {
    _session = session;
  }

  @override
  Future<void> clear() async {
    _session = null;
  }
}
