import 'dart:async';
import 'dart:io' show Platform;

import 'package:alchemist/alchemist.dart';

/// Golden test policy for the whole `test/` directory:
/// * CI goldens (`test/goldens/ci`) are the committed baseline and allow a 1%
///   pixel difference to absorb renderer jitter between machines.
/// * Platform goldens (`test/goldens/<platform>`) are readable previews for
///   local development only, generated when not running in CI.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final isCi = Platform.environment.containsKey('CI');
  await AlchemistConfig.runWithConfig(
    config: AlchemistConfig(
      ciGoldensConfig: const CiGoldensConfig(diffThreshold: 0.01),
      platformGoldensConfig: PlatformGoldensConfig(enabled: !isCi),
    ),
    run: testMain,
  );
}
