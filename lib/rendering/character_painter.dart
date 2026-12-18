import 'dart:math' as math;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/game_models.dart';

const Color _kInk = Color(0xFF4A353B);

/// Draws the dynamic ground shadow & power-up aura beneath the native iOS
/// SceneKit 3D .usdz character (or a lightweight fallback in headless tests).
void drawSanrioRunner({
  required Canvas canvas,
  required Offset baseCenter,
  required double scale,
  required SanrioCharacterId characterId,
  required double runPhase,
  required double jumpY,
  required bool isSliding,
  required bool hasShield,
  required bool hasDash,
  bool native3DActive = false,
  double jumpVel = 0.0,
  double laneTilt = 0.0,
}) {
  canvas.save();

  // Dynamic ground shadow anchored on the track
  final shadowScale = (1.0 - jumpY * 0.22).clamp(0.42, 1.0);
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(baseCenter.dx, baseCenter.dy + 4 * scale),
      width: 64 * scale * shadowScale,
      height: 16 * scale * shadowScale,
    ),
    Paint()..color = Color.fromARGB((82 * shadowScale).round(), 59, 47, 74),
  );

  final jumpPx = jumpY * 50.0 * scale;
  canvas.translate(baseCenter.dx, baseCenter.dy - jumpPx);

  if (hasDash) {
    canvas.drawCircle(
      Offset(0, -44 * scale),
      50 * scale,
      Paint()
        ..color = const Color(0x75FFC145)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
  }

  // When running outside iOS (e.g. headless widget tests), draw a simple silhouette.
  if (!native3DActive) {
    final ch = SanrioCharacter.byId(characterId);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(0, -34 * scale), width: 42 * scale, height: 48 * scale),
      Paint()..color = ch.primaryColor,
    );
  }

  if (hasShield) {
    canvas.drawCircle(
      Offset(0, -46 * scale),
      56 * scale,
      Paint()..color = const Color(0x3669C9FF),
    );
    canvas.drawCircle(
      Offset(0, -46 * scale),
      56 * scale,
      Paint()
        ..color = const Color(0xCC9BE0FF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * scale,
    );
  }

  canvas.restore();
}

/// Portrait badge for Cinnamoroll, Pompompurin, and Pochacco in menus.
class SanrioAvatar extends StatelessWidget {
  const SanrioAvatar({
    super.key,
    required this.characterId,
    this.size = 72,
  });

  final SanrioCharacterId characterId;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (characterId == SanrioCharacterId.cinnamoroll) {
      return SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          'assets/characters/cinnamoroll_portrait.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => CustomPaint(
            painter: _CelAvatarPainter(characterId),
          ),
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CelAvatarPainter(characterId),
      ),
    );
  }
}

class _CelAvatarPainter extends CustomPainter {
  _CelAvatarPainter(this.id);

  final SanrioCharacterId id;

  Paint _ink(double w) => Paint()
    ..color = _kInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100.0;
    final c = Offset(size.width * 0.5, size.height * 0.58);
    final ink = _ink(2.8 * s);

    // Ears
    switch (id) {
      case SanrioCharacterId.cinnamoroll:
        for (final side in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(c.dx + side * 22 * s, c.dy - 2 * s);
          canvas.rotate(side * 0.35);
          final r = Rect.fromLTWH(side < 0 ? -34 * s : 0, -8 * s, 34 * s, 17 * s);
          canvas.drawOval(r, Paint()..color = Colors.white);
          canvas.drawOval(r, ink);
          canvas.restore();
        }
        break;
      case SanrioCharacterId.pompompurin:
        for (final side in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(c.dx + side * 21 * s, c.dy - 5 * s);
          canvas.rotate(side * 0.55);
          final r = Rect.fromLTWH(side < 0 ? -20 * s : 0, -5 * s, 20 * s, 13 * s);
          canvas.drawOval(r, Paint()..color = const Color(0xFFFFE791));
          canvas.drawOval(r, ink);
          canvas.restore();
        }
        break;
      case SanrioCharacterId.pochacco:
        for (final side in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(c.dx + side * 21 * s, c.dy - 7 * s);
          canvas.rotate(side * 0.48);
          final r = Rect.fromLTWH(side < 0 ? -22 * s : 0, -5 * s, 22 * s, 12 * s);
          canvas.drawOval(r, Paint()..color = const Color(0xFF2B2D42));
          canvas.drawOval(r, ink);
          canvas.restore();
        }
        break;
    }

    // Head
    final headColor = id == SanrioCharacterId.pompompurin
        ? const Color(0xFFFFE791)
        : const Color(0xFFFFFFFF);
    final shadowColor = id == SanrioCharacterId.pompompurin
        ? const Color(0xFFF0CB65)
        : const Color(0xFFDCE6F2);
    final headRect = Rect.fromCenter(center: c, width: 54 * s, height: 44 * s);
    canvas.save();
    canvas.clipPath(Path()..addOval(headRect));
    canvas.drawOval(headRect, Paint()..color = headColor);
    canvas.drawOval(
      Rect.fromCenter(center: c + Offset(0, 15 * s), width: 60 * s, height: 22 * s),
      Paint()..color = shadowColor,
    );
    canvas.restore();
    canvas.drawOval(headRect, ink);

    // Eyes
    final eyeColor = id == SanrioCharacterId.cinnamoroll
        ? const Color(0xFF4BA3E3)
        : const Color(0xFF2E2228);
    final eyeY = c.dy + 2 * s;
    for (final side in [-1.0, 1.0]) {
      final ex = c.dx + side * 11.5 * s;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(ex, eyeY), width: 5.8 * s, height: 7.0 * s),
        Paint()..color = eyeColor,
      );
      canvas.drawCircle(
        Offset(ex - 1.2 * s, eyeY - 1.6 * s),
        1.5 * s,
        Paint()..color = Colors.white,
      );
    }

    // Cheeks
    final cheek = Paint()..color = const Color(0x99FF8FB6);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx - 17 * s, eyeY + 5.5 * s), width: 8.5 * s, height: 4.8 * s),
      cheek,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx + 17 * s, eyeY + 5.5 * s), width: 8.5 * s, height: 4.8 * s),
      cheek,
    );

    // Mouth
    final mouth = Path()
      ..moveTo(c.dx - 5 * s, eyeY + 4.5 * s)
      ..quadraticBezierTo(c.dx - 2.5 * s, eyeY + 8 * s, c.dx, eyeY + 5 * s)
      ..quadraticBezierTo(c.dx + 2.5 * s, eyeY + 8 * s, c.dx + 5 * s, eyeY + 4.5 * s);
    canvas.drawPath(mouth, _ink(2.1 * s));

    // Top accessory
    if (id == SanrioCharacterId.pompompurin) {
      final beret = Rect.fromCenter(center: Offset(c.dx, c.dy - 21 * s), width: 28 * s, height: 11 * s);
      canvas.drawOval(beret, Paint()..color = const Color(0xFF7B4420));
      canvas.drawOval(beret, ink);
      canvas.drawLine(
        Offset(c.dx, c.dy - 26 * s),
        Offset(c.dx, c.dy - 31 * s),
        Paint()
          ..color = const Color(0xFF7B4420)
          ..strokeWidth = 3 * s
          ..strokeCap = StrokeCap.round,
      );
    } else if (id == SanrioCharacterId.pochacco) {
      for (final dx in [-4.5, 0.0, 4.5]) {
        canvas.drawLine(
          Offset(c.dx + dx * s, c.dy - 21 * s),
          Offset(c.dx + dx * 1.4 * s, c.dy - 28 * s),
          Paint()
            ..color = const Color(0xFF2B2D42)
            ..strokeWidth = 2.8 * s
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    // Reference math to keep dart analyzer happy if needed
    assert(math.pi > 0);
  }

  @override
  bool shouldRepaint(covariant _CelAvatarPainter oldDelegate) => oldDelegate.id != id;
}
