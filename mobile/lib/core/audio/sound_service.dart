import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

abstract class SoundService {
  Future<void> playWhiteNoise(String label);
  Future<void> stopWhiteNoise();
  Future<void> playCompletionChime();
  void dispose();
}

class AudioplayersSoundService implements SoundService {
  AudioPlayer? _noisePlayer;
  AudioPlayer? _chimePlayer;

  static const Map<String, String> _noiseAssets = {
    '雨声': 'audio/rain.wav',
    '壁炉': 'audio/fireplace.wav',
    '猫呼噜': 'audio/purr.wav',
  };

  @override
  Future<void> playWhiteNoise(String label) async {
    final asset = _noiseAssets[label];
    if (asset == null) {
      await stopWhiteNoise();
      return;
    }
    try {
      _noisePlayer ??= AudioPlayer();
      await _noisePlayer!.setReleaseMode(ReleaseMode.loop);
      await _noisePlayer!.setVolume(0.55);
      await _noisePlayer!.play(AssetSource(asset));
    } catch (_) {
      // Ignore platform audio unavailability in tests or unsupported environments.
    }
  }

  @override
  Future<void> stopWhiteNoise() async {
    try {
      await _noisePlayer?.stop();
    } catch (_) {
      // Ignore platform audio errors during teardown.
    }
  }

  @override
  Future<void> playCompletionChime() async {
    try {
      await HapticFeedback.mediumImpact();
      _chimePlayer ??= AudioPlayer();
      await _chimePlayer!.setReleaseMode(ReleaseMode.stop);
      await _chimePlayer!.setVolume(0.8);
      await _chimePlayer!.play(AssetSource('audio/complete_chime.wav'));
    } catch (_) {
      // Ignore platform audio errors in tests.
    }
  }

  @override
  void dispose() {
    try {
      _noisePlayer?.dispose();
      _chimePlayer?.dispose();
    } catch (_) {
      // Ignore dispose errors.
    }
  }
}
