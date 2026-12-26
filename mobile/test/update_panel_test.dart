// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:meow_focus/core/update/release_metadata.dart';
import 'package:meow_focus/core/update/update_panel.dart';
import 'package:meow_focus/core/update/update_service.dart';

class FakeUpdate extends AppUpdateService {
  FakeUpdate({this.available = true, this.signatureMismatch = false});
  final bool available;
  final bool signatureMismatch;
  int downloads = 0;
  int installs = 0;

  @override
  Future<String> installedVersion() async => '1.0.5';

  @override
  Future<UpdateRelease?> check(String installed) async => available
      ? const UpdateRelease(
          'v1.0.6',
          '$releaseRepository/releases/download/v1.0.6/meow-focus-v1.0.6-android.apk',
          '$releaseRepository/releases/download/v1.0.6/meow-focus-v1.0.6-android.apk.sha256.txt',
          83000000,
        )
      : null;

  @override
  Future<String> download(
    UpdateRelease release,
    CancelToken cancellation,
    void Function(double) progress,
  ) async {
    downloads++;
    if (signatureMismatch) throw PlatformException(code: 'SIGNATURE');
    progress(0.5);
    progress(1);
    return List.filled(64, 'a').join();
  }

  @override
  Future<String> install(UpdateRelease release, String checksum) async {
    installs++;
    return installs == 1 ? 'permission' : 'installer';
  }
}

Future<void> setup(WidgetTester tester, FakeUpdate service) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: UpdatePanel(service: service)),
    ),
  );
  await tester.tap(find.text('检查更新'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('up to date does not provide an install action', (tester) async {
    final service = FakeUpdate(available: false);
    await setup(tester, service);
    expect(find.text('已是最新正式版'), findsOneWidget);
    expect(find.text('安装更新'), findsNothing);
    expect(service.downloads, 0);
  });

  testWidgets('explicit download, verify, permission, retry installer', (
    tester,
  ) async {
    final service = FakeUpdate();
    await setup(tester, service);
    expect(find.text('发现新版本 v1.0.6'), findsOneWidget);
    await tester.tap(find.text('下载更新（83 MB）'));
    await tester.pumpAndSettle();
    expect(find.text('下载校验通过，可以安装'), findsOneWidget);
    expect(service.installs, 0);
    await tester.tap(find.text('安装更新'));
    await tester.pumpAndSettle();
    expect(find.text('允许安装后，返回并再次点击安装'), findsOneWidget);
    await tester.tap(find.text('安装更新'));
    await tester.pumpAndSettle();
    expect(find.text('请在系统安装界面确认'), findsOneWidget);
    expect(service.installs, 2);
  });

  testWidgets('signature mismatch refuses install', (tester) async {
    final service = FakeUpdate(signatureMismatch: true);
    await setup(tester, service);
    await tester.tap(find.text('下载更新（83 MB）'));
    await tester.pumpAndSettle();
    expect(find.text('签名不同，无法覆盖安装'), findsOneWidget);
    expect(find.text('安装更新'), findsNothing);
    expect(service.installs, 0);
  });
}
