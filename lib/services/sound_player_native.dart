import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// One effect at a time. Respect the iOS silent switch and other audio.
class SoundPlayer {
  static AudioPlayer? _player;
  static Future<void>? _configuration;
  static int _generation = 0;

  static Future<void> play(String assetPath, double volume) async {
    final generation = ++_generation;
    try {
      final player = _player ??= AudioPlayer();
      _configuration ??= player.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
          android: const AudioContextAndroid(
            audioFocus: AndroidAudioFocus.none,
          ),
        ),
      );
      await _configuration;
      if (generation != _generation) return;
      await player.stop();
      if (generation != _generation) return;
      final asset = assetPath.startsWith('assets/')
          ? assetPath.substring('assets/'.length)
          : assetPath;
      await player.play(AssetSource(asset), volume: volume.clamp(0.0, 1.0));
    } catch (error) {
      _configuration = null;
      debugPrint('無法播放記分音效：$error');
    }
  }

  static void stop() {
    _generation++;
    final player = _player;
    if (player == null) return;
    unawaited(
      player.stop().catchError((Object error) {
        debugPrint('無法停止記分音效：$error');
      }),
    );
  }
}
