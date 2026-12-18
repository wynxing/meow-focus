// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/providers/app_providers.dart';

import 'support/ui_test_harness.dart';

/// 见 docs/UI_GUIDELINES.md：主界面不放解释性长文案，
/// 单条可见中文文本不超过 [maxCopyLength] 个字，超出的说明应收进按需层。
const int maxCopyLength = 24;

class _CopyScreenCase {
  const _CopyScreenCase(this.label, this.path, this.buildState);

  final String label;
  final String path;
  final AppViewState Function() buildState;
}

const _screens = <_CopyScreenCase>[
  _CopyScreenCase('room paired', '/room', roomPairedDay),
  _CopyScreenCase('room night hungry', '/room', roomNightHungry),
  _CopyScreenCase('room online no cat', '/room', roomOnlineNoCat),
  _CopyScreenCase('focus idle', '/focus', roomPairedDay),
  _CopyScreenCase('shop catalog', '/shop', roomPairedDay),
  _CopyScreenCase('couple cooling', '/couple', coupleCooling),
  _CopyScreenCase('pairing offline', '/pairing', pairingOffline),
];

final _cjk = RegExp(r'[\u4e00-\u9fff]');

/// 收集当前界面树里超过 [maxCopyLength] 字的中文文本。
List<String> longCjkTexts(WidgetTester tester) {
  final offenders = <String>[];
  for (final element in find.byType(Text).evaluate()) {
    final widget = element.widget as Text;
    final copy = widget.data ?? widget.textSpan?.toPlainText() ?? '';
    if (!_cjk.hasMatch(copy)) continue;
    if (copy.runes.length > maxCopyLength) {
      offenders.add(copy);
    }
  }
  return offenders;
}

void main() {
  setUpAll(loadMeowFonts);

  testWidgets('guard catches an over-long CJK label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Text('这是一条明显超过二十四个字上限的解释性说明文案用来测试守卫能否发现'),
        ),
      ),
    );
    expect(longCjkTexts(tester), isNotEmpty);
  });

  for (final screen in _screens) {
    for (final size in <Size>[smallViewport.value, standardViewport.value]) {
      final width = size.width.toInt();
      final height = size.height.toInt();
      testWidgets('${screen.label} @ ${width}x$height keeps copy within $maxCopyLength chars', (tester) async {
        await pumpMeowRoute(
          tester,
          seeded: screen.buildState(),
          path: screen.path,
          size: size,
        );

        final offenders = longCjkTexts(tester);

        expect(
          offenders,
          isEmpty,
          reason: '${screen.label} 出现超过 $maxCopyLength 字的中文文案 $offenders；'
              '按 docs/UI_GUIDELINES.md 应收进信息弹窗、确认框或占位符',
        );
      });
    }
  }
}
