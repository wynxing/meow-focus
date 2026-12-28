// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/account/secure_account_api.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/features/auth/presentation/secure_account_dialog.dart';

class _FakeEnrollment extends AppController {
  int calls = 0;
  @override
  Future<AccountEnrollment> enrollSecureAccount({
    required String serverUrl,
    required String login,
    required String password,
    required String code,
    required bool recover,
  }) async {
    calls++;
    return AccountEnrollment(7, List.filled(43, 'A').join());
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
      await tester.tap(find.text('认领 / 新邀请'));
      await tester.pumpAndSettle();
      Future<void> enter(String label, String text) async {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, text);
      }

      await enter('登录名', 'synthetic');
      await enter('管理员邀请 / 认领码', 'synthetic-claim-test');
      await enter('新密码（至少15字符）', 'fictional long password');
      await enter('再次输入新密码', 'different password');
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(controller.calls, 0);
      expect(find.text('两次输入的新密码不一致。'), findsOneWidget);
      await enter('再次输入新密码', 'fictional long password');
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      expect(controller.calls, 1);
      expect(find.text('请保存账号 #7 的恢复码'), findsOneWidget);
      expect(find.text(List.filled(43, 'A').join()), findsOneWidget);
      await tester.tap(find.text('我已安全保存'));
      await tester.pumpAndSettle();
      expect(find.text('安全登录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
