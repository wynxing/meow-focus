import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/main.dart';

void main() {
  testWidgets('MeowFocus boots to 2.5D room home shell', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MeowFocusApp()));
    await tester.pump();

    expect(find.text('开始专注'), findsOneWidget);
    expect(find.text('喂食'), findsOneWidget);
    expect(find.text('小屋'), findsOneWidget);
  });
}
