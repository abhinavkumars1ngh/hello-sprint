// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'rendering/sprite_assets.dart';
import 'ui/game_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Keep memory & cache footprint tiny: only cache our ~0.5 MB character sprites.
  PaintingBinding.instance.imageCache.maximumSize = 16;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 10 * 1024 * 1024;

  // Lock strictly to portrait mode for iPhone one-handed Temple Run play.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SpriteAssets.loadAll();

  runApp(const CinnamorollRunApp());
}

class CinnamorollRunApp extends StatelessWidget {
  const CinnamorollRunApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cinnamoroll Sky Café Run',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7EC8F8),
          primary: const Color(0xFF56B4F5),
          secondary: const Color(0xFFFF6B9D),
        ),
      ),
      home: const GameScreen(),
    );
  }
}
