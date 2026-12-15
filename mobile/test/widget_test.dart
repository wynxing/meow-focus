import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/core/audio/sound_service.dart';
import 'package:meow_focus/core/config/android_manifest_patcher.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/main.dart';

class _FakeSoundService implements SoundService {
  String? activeNoise;
  int stopCount = 0;
  int chimeCount = 0;

  @override
  Future<void> playWhiteNoise(String label) async {
    if (label == '关闭') {
      activeNoise = null;
      stopCount++;
    } else {
      activeNoise = label;
    }
  }

  @override
  Future<void> stopWhiteNoise() async {
    activeNoise = null;
    stopCount++;
  }

  @override
  Future<void> playCompletionChime() async {
    chimeCount++;
  }

  @override
  void dispose() {}
}

void main() {
  testWidgets('MeowFocus boots to 2.5D room home shell', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(_FakeSoundService()),
        ],
        child: const MeowFocusApp(),
      ),
    );
    await tester.pump();

    expect(find.text('开始专注'), findsOneWidget);
    expect(find.text('喂食'), findsOneWidget);
    expect(find.text('小屋'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
  });

  test('AssetManifest resolves v2 sprites and shop icons', () {
    expect(
      AssetManifest.catSpriteAsset('orange', CatActionState.idleNap),
      'assets/images/room/cat_orange_idle_nap.png',
    );
    expect(
      AssetManifest.catSpriteAsset('ragdoll', CatActionState.hungryBox),
      'assets/images/room/cat_ragdoll_hungry_box.png',
    );
    expect(
      AssetManifest.itemIconAsset('staple_basic'),
      'assets/images/room/food_kibble.png',
    );
  });

  test('ApiClient normalizes base URL and parses backend models', () {
    final client = ApiClient(baseUrl: 'http://10.0.2.2:8080/');
    expect(client.baseUrl, 'http://10.0.2.2:8080/api/v1');

    final inv = InventoryItem.fromJson({
      'item_id': 'staple_basic',
      'item_name': '营养猫粮',
      'category': 'staple',
      'quantity': 4,
      'is_equipped': false,
    });
    expect(inv.quantity, 4);

    final log = FeedingLogEntry.fromJson({
      'fed_by_name': '阿丸',
      'item_name': '营养猫粮',
      'note': '加油',
      'created_at': '2026-12-14T10:30:00Z',
    });
    expect(log.fedByName, '阿丸');
    expect(log.note, '加油');
  });

  test('FocusTimerNotifier controls white noise lifecycle', () {
    final sound = _FakeSoundService();
    final timer = FocusTimerNotifier(soundService: sound);
    addTearDown(timer.dispose);

    timer.selectNoise('雨声');
    expect(sound.activeNoise, isNull);

    timer.start(() {});
    expect(sound.activeNoise, '雨声');

    timer.selectNoise('猫呼噜');
    expect(sound.activeNoise, '猫呼噜');

    timer.abort();
    expect(sound.activeNoise, isNull);
    expect(sound.stopCount, greaterThan(0));
  });

  test('patchAndroidManifestXml injects INTERNET, cleartext, and label idempotently', () {
    const raw = '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="meow_focus"
        android:name="\${applicationName}">
    </application>
</manifest>
''';
    final once = patchAndroidManifestXml(raw);
    expect(once, contains('android.permission.INTERNET'));
    expect(once, contains('android:usesCleartextTraffic="true"'));
    expect(once, contains('android:label="喵时 MeowFocus"'));
    expect(patchAndroidManifestXml(once), equals(once));
  });
}
