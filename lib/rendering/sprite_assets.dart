import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// Holds pre-decoded UI portrait assets (3D runners are loaded natively via SceneKit .usdz).
class SpriteAssets {
  SpriteAssets._();

  static ui.Image? cinnamorollPortrait;
  static bool _loaded = false;

  static Future<void> loadAll() async {
    if (_loaded) return;
    try {
      final data = await rootBundle.load('assets/characters/cinnamoroll_portrait.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      cinnamorollPortrait = frame.image;
      _loaded = true;
    } catch (_) {
      // Safe fallback in headless unit tests.
    }
  }
}
