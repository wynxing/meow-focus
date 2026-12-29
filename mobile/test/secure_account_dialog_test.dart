// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/account/secure_account_api.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/features/auth/presentation/secure_account_dialog.dart';

class _FakeEnrollment extends AppController {
  int calls = 0;
  String? lastPassword;
  bool rejectCommon = false;
  bool? lastRecover;
  int changes = 0;
  AccountPasswordPolicy policy = AccountPasswordPolicy.v2;
  @override
  Future<AccountPasswordPolicy> passwordPolicyForServer(
    String serverUrl,
  ) async => policy;
  @override
  Future<AccountEnrollment> enrollSecureAccount({
    required String serverUrl,
    required String login,
    required String password,
    required String code,
    required bool recover,
  }) async {
    calls++;
    lastPassword = password;
    lastRecover = recover;
    if (rejectCommon) {
      throw const AccountFailure('password_policy', reason: 'common');
    }
    return AccountEnrollment(7, List.filled(43, 'A').join());
  }

  @override
  Future<AccountEnrollment> changeSecurePassword(
    String oldPassword,
    String newPassword,
  ) async {
    changes++;
    lastPassword = newPassword;
    return AccountEnrollment(7, List.filled(43, 'B').join());
  }
}

void main() {
  testWidgets(
    'claim requires confirmation and displays original account recovery code',
    (tester) async {
      tester.view.physicalSize = const Size(400, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = _FakeEnrollment();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<String>(
                  context: context,
                  builder: (_) => SecureAccountDialog(
                    controller: controller,
                    serverUrl: 'https://example.invalid/api/v1',
                    online: false,
                  ),
                ),
                child: const Text('安全登录入口'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('安全登录入口'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('邀请码注册'));
      await tester.pumpAndSettle();
      Future<void> enter(String label, String text) async {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, text);
      }

      await enter('登录名', 'synthetic');
      await enter('邀请码 / 认领码', 'synthetic-claim-test');
      expect(find.text('8～128 个字符'), findsOneWidget);
      expect(find.text('大写字母和符号可选，越长越安全。'), findsOneWidget);
      await enter('新密码', 'a1short');
      await tester.pumpAndSettle();
      expect(find.text('密码至少 8 个字符。'), findsOneWidget);
      await enter('新密码', '87654321');
      await tester.pumpAndSettle();
      expect(find.text('密码缺少英文字母。'), findsOneWidget);
      await enter('新密码', 'lettersOnly');
      await tester.pumpAndSettle();
      expect(find.text('密码缺少数字。'), findsOneWidget);
      await enter('新密码', 'luna7cat');
      await enter('再次输入新密码', 'different1');
      await tester.pumpAndSettle();
      expect(find.text('两次输入的新密码不一致。'), findsOneWidget);
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(controller.calls, 0);
      expect(find.text('两次输入的新密码不一致。'), findsOneWidget);
      await enter('新密码', 'password123');
      await enter('再次输入新密码', 'password123');
      controller.rejectCommon = true;
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(controller.calls, 1);
      expect(find.text('这个密码太常见或曾泄漏，请换一个。'), findsOneWidget);
      controller.rejectCommon = false;
      await enter('新密码', 'luna7cat');
      await enter('再次输入新密码', 'luna7cat');
      await tester.pumpAndSettle();
      expect(find.text('两次密码一致'), findsOneWidget);
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(controller.calls, 2);
      expect(controller.lastPassword, 'luna7cat');
      expect(find.text('请保存账号 #7 的恢复码'), findsOneWidget);
      expect(find.text(List.filled(43, 'A').join()), findsOneWidget);
      await tester.tap(find.text('我已安全保存'));
      await tester.pumpAndSettle();
      expect(find.text('安全登录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'legacy server advertises original minimum, sign-in is not constrained',
    (tester) async {
      final controller = _FakeEnrollment()
        ..policy = AccountPasswordPolicy.legacy;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SecureAccountDialog(
              controller: controller,
              serverUrl: 'https://example.invalid/api/v1',
              online: false,
            ),
          ),
        ),
      );
      expect(find.text('至少一个数字'), findsNothing);
      await tester.tap(find.text('邀请码注册'));
      await tester.pumpAndSettle();
      expect(find.text('15～128 个字符'), findsOneWidget);
      expect(find.text('至少一个数字'), findsNothing);
      final password = find.widgetWithText(TextField, '新密码');
      await tester.ensureVisible(password);
      await tester.enterText(password, 'luna7cat');
      await tester.pumpAndSettle();
      expect(find.text('密码至少 15 个字符。'), findsOneWidget);
      await tester.ensureVisible(find.text('登录'));
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();
      expect(find.text('15～128 个字符'), findsNothing);
    },
  );
  testWidgets(
    'recover and change password share confirmation and new rules at small size',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = _FakeEnrollment();
      addTearDown(controller.dispose);
      Future<void> show(bool online) async {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(online),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<String>(
                    context: context,
                    builder: (_) => SecureAccountDialog(
                      controller: controller,
                      serverUrl: 'https://example.invalid/api/v1',
                      online: online,
                    ),
                  ),
                  child: const Text('入口'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('入口'));
        await tester.pumpAndSettle();
      }

      Future<void> fill(String label, String value) async {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      await show(false);
      await tester.tap(find.text('找回账号'));
      await tester.pumpAndSettle();
      expect(find.text('8～128 个字符'), findsOneWidget);
      await fill('登录名', 'sample-user');
      await fill('恢复码', 'fixture');
      await fill('新密码', 'luna7cat');
      await fill('再次输入新密码', 'mismatch1');
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(controller.calls, 0);
      expect(find.text('两次输入的新密码不一致。'), findsOneWidget);
      await fill('再次输入新密码', 'luna7cat');
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(controller.calls, 1);
      expect(controller.lastRecover, true);
      await tester.tap(find.text('我已安全保存'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await show(true);
      expect(find.text('8～128 个字符'), findsOneWidget);
      await fill('当前密码', 'legacy old password');
      await fill('新密码', 'luna7cat');
      await fill('再次输入新密码', 'wrong1');
      await tester.tap(find.text('更新密码'));
      await tester.pumpAndSettle();
      expect(controller.changes, 0);
      await fill('再次输入新密码', 'luna7cat');
      await tester.tap(find.text('更新密码'));
      await tester.pumpAndSettle();
      expect(controller.changes, 1);
      expect(controller.lastPassword, 'luna7cat');
      await tester.tap(find.text('我已安全保存'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
