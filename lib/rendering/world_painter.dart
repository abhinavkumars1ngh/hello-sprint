import 'dart:math' as math;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../game/game_engine.dart';
import '../models/game_models.dart';
import 'character_painter.dart';

class WorldPainter extends CustomPainter {
  WorldPainter(this.engine, {this.native3DActive = false});

  final GameEngine engine;
  final bool native3DActive;

  static const double _horizonFrac = 0.34;
  static const double _playerZ = 1.6;
  static const double _zOffset = 5.0;
  static const double _focalRef = _playerZ + _zOffset; // 6.6 => persp = 1.0 at player
  static const double _maxZ = 115.0;

  @override
  void paint(Canvas canvas, Size size) {
    final zone = engine.currentZone;
    final horizonY = size.height * _horizonFrac;

    canvas.save();

    // Brief screen shake ONLY during active gameplay or the initial collision bump — NEVER on Main Menu or Pause!
    if ((engine.phase == GamePhase.playing || engine.phase == GamePhase.gameOver) &&
        engine.screenShake > 0.01) {
      final mag = engine.screenShake * 7.0;
      final sx = math.sin(engine.worldTime * 42.0) * mag;
      final sy = math.cos(engine.worldTime * 51.0) * mag * 0.65;
      canvas.translate(sx, sy);
    }
    final totalTilt = engine.cameraTilt + engine.turnSweep * 0.16;
    if (totalTilt.abs() > 0.002) {
      canvas.translate(size.width * 0.5, size.height * 0.75);
      canvas.rotate(totalTilt * 0.45);
      canvas.translate(-size.width * 0.5, -size.height * 0.75);
    }

    // 1. Sky & Clouds
    _drawSky(canvas, size, horizonY, zone);

    // 2. Orbiting Central Sky-Island Landmark (Castle & Ferris Wheel)
    _drawOrbitingLandmark(canvas, size, horizonY, zone);

    // 3. Soft Cloud Sea below horizon
    final groundRect = Rect.fromLTWH(0, horizonY, size.width, size.height - horizonY);
    canvas.drawRect(
      groundRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [zone.skyBottom, zone.groundColor],
        ).createShader(groundRect),
    );

    // 4. Curved 3D Perspective Track + Side Scenery + Turn Junction
    _drawTrack(canvas, size, horizonY, zone);
    _drawSideScenery(canvas, size, horizonY, zone);

    final turn = engine.pendingTurn;
    if (turn != null && turn.z < _maxZ && turn.z > -4.0) {
      _drawTurnJunction(canvas, size, horizonY, turn, zone);
    }

    // 5. Entities sorted back-to-front (painter's algorithm)
    final sorted = List<TrackEntity>.from(engine.entities)
      ..sort((a, b) => b.z.compareTo(a.z));

    bool runnerDrawn = false;
    const playerZ = 1.6;

    for (final e in sorted) {
      if (!runnerDrawn && e.z < playerZ) {
        _drawRunner(canvas, size, horizonY);
        runnerDrawn = true;
      }
      if (e.z > _maxZ || e.z < -2.0) continue;
      if (e.kind == EntityKind.obstacle && e.obstacleType == ObstacleType.gap) {
        continue; // Gaps are rendered directly into the track
      }
      _drawEntity(canvas, size, horizonY, e);
    }

    if (!runnerDrawn) {
      _drawRunner(canvas, size, horizonY);
    }

    // 6. Chaser fallback (on iOS, native SceneKit renders 3D Chowder Nano instead!)
    if (!native3DActive && engine.chaserProximity > 0.04 && engine.phase != GamePhase.menu) {
      _drawChaser(canvas, size);
    }

    // 7. Cinnamon Dash speed lines
    if (engine.hasPowerUp(PowerUpType.dash)) {
      _drawSpeedLines(canvas, size);
    }

    // 8. Sparkle particles & floating bonus texts
    _drawParticlesAndTexts(canvas, size);

    canvas.restore();
  }

  /// Projects world (laneX, yHeight, zDepth) to screen Offset + perspective scale.
  /// At z = _playerZ (1.6), persp = 1.0 and ground screenY = 0.85 * size.height.
  ({Offset pos, double scale, double halfRoadWidth}) projectPoint(
    Size size,
    double horizonY,
    double laneX,
    double yHeight,
    double z,
  ) {
    final safeZ = math.max(0.5, z + _zOffset);
    final persp = _focalRef / safeZ;
    final groundSpan = size.height * 0.51;
    final screenY = horizonY + (1.0 - yHeight * 0.14) * groundSpan * persp;

    // Quadratic road bend + turn whip
    final depthFrac = (z / _maxZ).clamp(0.0, 1.0);
    final curveShift =
        (engine.roadCurve * depthFrac * depthFrac + engine.turnSweep * 0.45 * depthFrac) *
            size.width *
            0.55;

    final halfRoadWidth = size.width * 0.48 * persp;
    final laneSpacing = halfRoadWidth * 0.62;
    final centerX = size.width * 0.5 + curveShift - engine.playerLaneX * (persp * 22.0);
    final screenX = centerX + laneX * laneSpacing;
    final scale = persp * (size.width / 340.0);

    return (pos: Offset(screenX, screenY), scale: scale, halfRoadWidth: halfRoadWidth);
  }

  ({Offset pos, double scale, double halfRoadWidth}) _project(
    Size size,
    double horizonY,
    double laneX,
    double yHeight,
    double z,
  ) =>
      projectPoint(size, horizonY, laneX, yHeight, z);

  void _drawSky(Canvas canvas, Size size, double horizonY, ThemeZone zone) {
    final skyRect = Rect.fromLTWH(0, 0, size.width, horizonY + 14);
    canvas.drawRect(
      skyRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [zone.skyTop, zone.skyBottom],
        ).createShader(skyRect),
    );

    // Dreamy pastel rainbow arc across the sky
    final rainbowCenter = Offset(size.width * 0.5, horizonY + 18);
    const rainbowColors = [
      Color(0x38FF9EC3),
      Color(0x38FFD88A),
      Color(0x38A7F3C8),
      Color(0x389BE0FF),
      Color(0x38D4B5FF),
    ];
    for (var i = 0; i < rainbowColors.length; i++) {
      final r = size.width * (0.58 - i * 0.032);
      canvas.drawArc(
        Rect.fromCircle(center: rainbowCenter, radius: r),
        math.pi,
        math.pi,
        false,
        Paint()
          ..color = rainbowColors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9.0,
      );
    }

    // Soft pastel sun / moon glow
    final sunX = size.width * 0.80 - math.sin(engine.orbitAngle * 0.5) * 30;
    final sunY = horizonY * 0.36;
    canvas.drawCircle(
      Offset(sunX, sunY),
      38,
      Paint()..color = const Color(0x55FFF7D6),
    );
    canvas.drawCircle(
      Offset(sunX, sunY),
      23,
      Paint()..color = const Color(0xFFFFFCE8),
    );

    // Cute twinkling pastel stars in the sky (matching the app icon!)
    final starCount = zone == ThemeZone.starlightCafe ? 18 : 8;
    for (var i = 0; i < starCount; i++) {
      final sx = ((i * 79.3 + engine.orbitAngle * 20) % (size.width - 28)) + 14;
      final sy = 36.0 + (i * 37.1) % (horizonY - 68);
      final twinkle = 0.65 + math.sin(engine.worldTime * 3.2 + i * 1.3) * 0.35;
      final r = (zone == ThemeZone.starlightCafe ? 4.5 : 6.0) * twinkle;
      final starPaint = Paint()
        ..color = const Color(0xFFFFE97D).withValues(alpha: 0.78 * twinkle);
      canvas.drawOval(Rect.fromCenter(center: Offset(sx, sy), width: r * 2.1, height: r * 0.75), starPaint);
      canvas.drawOval(Rect.fromCenter(center: Offset(sx, sy), width: r * 0.75, height: r * 2.1), starPaint);
    }

    // Drifting 3D-shaded fluffy clouds
    for (var i = 0; i < 6; i++) {
      final cx = ((i * 110.0 + engine.worldTime * (7 + i * 1.8) - engine.orbitAngle * 35) %
              (size.width + 130)) -
          65;
      final cy = 44.0 + (i % 3) * 42.0;
      _drawFluffyCloud(canvas, Offset(cx, cy), 0.72 + (i % 2) * 0.28);
    }

    // Rolling pastel green & mint Sanrio meadow hills along the horizon (matching the app icon!)
    final hillFarColor = zone == ThemeZone.starlightCafe
        ? const Color(0xFF7B76B8)
        : const Color(0xFFAEE8C8);
    final hillNearColor = zone == ThemeZone.starlightCafe
        ? const Color(0xFF6B65A6)
        : const Color(0xFF94DFAF);
    for (var i = -1; i <= 4; i++) {
      final hx = i * (size.width * 0.32) - (engine.orbitAngle * 28 % (size.width * 0.32));
      canvas.drawOval(
        Rect.fromCenter(center: Offset(hx, horizonY + 8), width: size.width * 0.50, height: 68),
        Paint()..color = hillFarColor,
      );
    }
    for (var i = -1; i <= 4; i++) {
      final hx = i * (size.width * 0.28) + 32 - (engine.orbitAngle * 42 % (size.width * 0.28));
      canvas.drawOval(
        Rect.fromCenter(center: Offset(hx, horizonY + 14), width: size.width * 0.42, height: 50),
        Paint()..color = hillNearColor,
      );
    }
  }

  void _drawFluffyCloud(Canvas canvas, Offset c, double s, [Paint? overridePaint]) {
    if (overridePaint != null) {
      canvas.drawCircle(c, 18 * s, overridePaint);
      canvas.drawCircle(c + Offset(-16 * s, 4 * s), 13 * s, overridePaint);
      canvas.drawCircle(c + Offset(16 * s, 4 * s), 14 * s, overridePaint);
      return;
    }
    // Soft underside shadow + bright creamy puff top for 3D depth
    final under = Paint()..color = const Color(0xCCDCF0FF);
    final top = Paint()..color = const Color(0xF5FFFFFF);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: c + Offset(0, 9 * s), width: 46 * s, height: 15 * s),
        Radius.circular(8 * s),
      ),
      under,
    );
    canvas.drawCircle(c + Offset(-16 * s, 4 * s), 13.5 * s, top);
    canvas.drawCircle(c + Offset(16 * s, 4 * s), 14.5 * s, top);
    canvas.drawCircle(c, 18.5 * s, top);
  }

  /// Draws the giant Cinnamoroll Cloud Bakery Castle & Pastel Ferris Wheel that
  /// you run around on the floating sky-island!
  void _drawOrbitingLandmark(Canvas canvas, Size size, double horizonY, ThemeZone zone) {
    final baseX = size.width * 0.5 + math.sin(engine.orbitAngle) * size.width * 0.34;
    final baseY = horizonY + 4;

    canvas.save();
    canvas.translate(baseX, baseY);

    // Floating cloud island base
    _drawFluffyCloud(canvas, const Offset(-26, -4), 1.35, Paint()..color = const Color(0xE8FFFFFF));
    _drawFluffyCloud(canvas, const Offset(24, -2), 1.45, Paint()..color = const Color(0xF2FFFFFF));

    // Spinning pastel Ferris wheel beside the castle
    final wheelCenter = const Offset(48, -42);
    final wheelPaint = Paint()
      ..color = const Color(0xCCFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(wheelCenter, 26, wheelPaint);
    for (var i = 0; i < 8; i++) {
      final a = engine.worldTime * 0.45 + i * math.pi / 4;
      final gx = wheelCenter.dx + math.cos(a) * 26;
      final gy = wheelCenter.dy + math.sin(a) * 26;
      canvas.drawLine(wheelCenter, Offset(gx, gy), wheelPaint..strokeWidth = 1.1);
      canvas.drawCircle(
        Offset(gx, gy),
        4.2,
        Paint()..color = i.isEven ? const Color(0xFFFFA8C8) : const Color(0xFF8CD5FF),
      );
    }

    // Pastel Bakery Castle towers
    final towerPaint = Paint()..color = const Color(0xFFFDF8FF);
    final roofPaint = Paint()..color = zone.edgeColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-34, -46, 56, 42), const Radius.circular(6)),
      towerPaint,
    );
    // Center spire
    canvas.drawRect(const Rect.fromLTWH(-18, -68, 24, 24), towerPaint);
    final spire = Path()
      ..moveTo(-21, -68)
      ..lineTo(-6, -92)
      ..lineTo(9, -68)
      ..close();
    canvas.drawPath(spire, roofPaint);

    // Side turrets
    for (final tx in [-34.0, 10.0]) {
      final roof = Path()
        ..moveTo(tx - 2, -46)
        ..lineTo(tx + 7, -64)
        ..lineTo(tx + 16, -46)
        ..close();
      canvas.drawPath(roof, roofPaint);
    }

    // Cute Cinnamoroll arch window
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-13, -34, 14, 22), const Radius.circular(7)),
      Paint()..color = const Color(0xFFFFD6E8),
    );

    canvas.restore();
  }

  void _drawTrack(Canvas canvas, Size size, double horizonY, ThemeZone zone) {
    const int segments = 46;
    const double stepZ = _maxZ / segments;

    for (var i = segments - 1; i >= 0; i--) {
      final zFar = (i + 1) * stepZ;
      final zNear = i * stepZ;

      final pFar = _project(size, horizonY, 0, 0, zFar);
      final pNear = _project(size, horizonY, 0, 0, zNear);

      final stripeIndex = ((zNear + engine.trackScroll) / 4.5).floor();
      final isLight = stripeIndex.isEven;

      // Smooth continuous pastel boardwalk quad
      final roadPath = Path()
        ..moveTo(pFar.pos.dx - pFar.halfRoadWidth, pFar.pos.dy)
        ..lineTo(pFar.pos.dx + pFar.halfRoadWidth, pFar.pos.dy)
        ..lineTo(pNear.pos.dx + pNear.halfRoadWidth, pNear.pos.dy)
        ..lineTo(pNear.pos.dx - pNear.halfRoadWidth, pNear.pos.dy)
        ..close();

      canvas.drawPath(
        roadPath,
        Paint()..color = isLight ? zone.roadLight : zone.roadDark,
      );

      // Pastel curb / railing ribbons on left & right edges
      final curbWFar = pFar.halfRoadWidth * 0.09;
      final curbWNear = pNear.halfRoadWidth * 0.09;
      final curbColor = isLight ? zone.edgeColor : const Color(0xFFFFFFFF);
      final curbPaint = Paint()..color = curbColor;

      for (final side in [-1.0, 1.0]) {
        final edgePath = Path()
          ..moveTo(pFar.pos.dx + side * pFar.halfRoadWidth, pFar.pos.dy)
          ..lineTo(pFar.pos.dx + side * (pFar.halfRoadWidth + curbWFar), pFar.pos.dy)
          ..lineTo(pNear.pos.dx + side * (pNear.halfRoadWidth + curbWNear), pNear.pos.dy)
          ..lineTo(pNear.pos.dx + side * pNear.halfRoadWidth, pNear.pos.dy)
          ..close();
        canvas.drawPath(edgePath, curbPaint);
      }

      // Soft 3-lane divider dashes
      if (isLight) {
        final dashPaint = Paint()
          ..color = zone.edgeColor.withValues(alpha: 0.42)
          ..strokeWidth = (pNear.scale * 2.2).clamp(0.8, 3.0);
        for (final laneDiv in [-0.33, 0.33]) {
          canvas.drawLine(
            Offset(pFar.pos.dx + pFar.halfRoadWidth * laneDiv, pFar.pos.dy),
            Offset(pNear.pos.dx + pNear.halfRoadWidth * laneDiv, pNear.pos.dy),
            dashPaint,
          );
        }
      }
    }
  }

  void _drawSideScenery(Canvas canvas, Size size, double horizonY, ThemeZone zone) {
    const spacing = 12.0;
    final offset = engine.trackScroll % spacing;

    // White Sanrio park bridge railing posts & pastel bushes along both sides of the track!
    for (var z = _maxZ - offset; z > 2.0; z -= spacing) {
      final idx = ((z + engine.trackScroll) / spacing).round();
      for (final side in [-1.0, 1.0]) {
        // White bridge balustrade post right along the curb
        final railProj = _project(size, horizonY, side * 1.72, 0, z);
        final rs = railProj.scale;
        if (rs >= 0.05) {
          final rp = railProj.pos;
          final postRect = Rect.fromLTWH(rp.dx - 3.5 * rs, rp.dy - 24 * rs, 7 * rs, 24 * rs);
          canvas.drawRRect(
            RRect.fromRectAndRadius(postRect, Radius.circular(3 * rs)),
            Paint()
              ..shader = const LinearGradient(
                colors: [Color(0xFFFFFFFF), Color(0xFFDCEEFB)],
              ).createShader(postRect),
          );
          canvas.drawCircle(
            Offset(rp.dx, rp.dy - 25 * rs),
            4.5 * rs,
            Paint()..color = idx.isEven ? const Color(0xFFFFB7D5) : const Color(0xFF9BE0FF),
          );
        }

        // Lush 3D-shaded pastel park trees & meadow bushes further out
        final proj = _project(size, horizonY, side * 2.55, 0, z);
        final s = proj.scale;
        if (s < 0.06) continue;

        final pos = proj.pos;
        if ((idx + (side > 0 ? 1 : 0)).isEven) {
          // 3D-shaded pastel cotton-candy & mint park tree
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(pos.dx, pos.dy - 14 * s), width: 8 * s, height: 28 * s),
              Radius.circular(3 * s),
            ),
            Paint()..color = const Color(0xFFC49275),
          );
          final puffCenter = Offset(pos.dx, pos.dy - 35 * s);
          final colors = side < 0
              ? const [Color(0xFFFFD8E8), Color(0xFFFFA8C8)]
              : const [Color(0xFFC7F6D8), Color(0xFF8CDFB1)];
          canvas.drawCircle(
            puffCenter,
            20 * s,
            Paint()
              ..shader = RadialGradient(
                center: const Alignment(-0.3, -0.35),
                colors: colors,
              ).createShader(Rect.fromCircle(center: puffCenter, radius: 20 * s)),
          );
        } else {
          // Soft fluffy cloud bush with twinkling pastel star lamp
          canvas.drawRect(
            Rect.fromCenter(center: Offset(pos.dx, pos.dy - 22 * s), width: 4.5 * s, height: 44 * s),
            Paint()..color = const Color(0xFFFFFFFF),
          );
          canvas.drawCircle(
            Offset(pos.dx, pos.dy - 46 * s),
            9.5 * s,
            Paint()..color = const Color(0x55FFF1A8),
          );
          canvas.drawCircle(
            Offset(pos.dx, pos.dy - 46 * s),
            6.0 * s,
            Paint()..color = const Color(0xFFFFF6BF),
          );
        }
      }
    }
  }

  void _drawTurnJunction(
    Canvas canvas,
    Size size,
    double horizonY,
    TurnEvent turn,
    ThemeZone zone,
  ) {
    final proj = _project(size, horizonY, 0, 0, math.max(0.5, turn.z));
    final s = proj.scale;
    final dirSign = turn.direction == TurnDirection.left ? -1.0 : 1.0;

    // Perpendicular branch road visual
    final branchHeight = math.max(10.0, proj.halfRoadWidth * 0.55);
    final branchRect = dirSign < 0
        ? Rect.fromLTWH(0, proj.pos.dy - branchHeight * 0.5, proj.pos.dx + proj.halfRoadWidth, branchHeight)
        : Rect.fromLTWH(proj.pos.dx - proj.halfRoadWidth, proj.pos.dy - branchHeight * 0.5, size.width, branchHeight);
    canvas.drawRect(branchRect, Paint()..color = zone.roadLight);

    // Floating directional arrow sign above the junction
    final signPos = Offset(proj.pos.dx, proj.pos.dy - 58 * s);
    final pulse = 1.0 + math.sin(engine.worldTime * 10.0) * 0.1;
    final signW = 74 * s * pulse;
    final signH = 32 * s * pulse;

    final signRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: signPos, width: signW, height: signH),
      Radius.circular(10 * s),
    );
    canvas.drawRRect(signRRect, Paint()..color = const Color(0xFFFF5E97));
    canvas.drawRRect(
      signRRect,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * s,
    );

    // Draw crisp arrow vector inside sign
    final arrow = Path();
    if (turn.direction == TurnDirection.left) {
      arrow
        ..moveTo(signPos.dx - 18 * s, signPos.dy)
        ..lineTo(signPos.dx - 2 * s, signPos.dy - 9 * s)
        ..lineTo(signPos.dx - 2 * s, signPos.dy - 4 * s)
        ..lineTo(signPos.dx + 18 * s, signPos.dy - 4 * s)
        ..lineTo(signPos.dx + 18 * s, signPos.dy + 4 * s)
        ..lineTo(signPos.dx - 2 * s, signPos.dy + 4 * s)
        ..lineTo(signPos.dx - 2 * s, signPos.dy + 9 * s)
        ..close();
    } else {
      arrow
        ..moveTo(signPos.dx + 18 * s, signPos.dy)
        ..lineTo(signPos.dx + 2 * s, signPos.dy - 9 * s)
        ..lineTo(signPos.dx + 2 * s, signPos.dy - 4 * s)
        ..lineTo(signPos.dx - 18 * s, signPos.dy - 4 * s)
        ..lineTo(signPos.dx - 18 * s, signPos.dy + 4 * s)
        ..lineTo(signPos.dx + 2 * s, signPos.dy + 4 * s)
        ..lineTo(signPos.dx + 2 * s, signPos.dy + 9 * s)
        ..close();
    }
    canvas.drawPath(arrow, Paint()..color = const Color(0xFFFFFFFF));
  }

  void _drawEntity(Canvas canvas, Size size, double horizonY, TrackEntity e) {
    final bob = e.kind != EntityKind.obstacle
        ? math.sin(engine.worldTime * 5.0 + e.z * 0.4) * 0.25
        : 0.0;
    final proj = _project(size, horizonY, e.lane, e.yOffset + bob, e.z);
    final s = proj.scale;
    if (s < 0.04) return;

    switch (e.kind) {
      case EntityKind.food:
        _drawFood(canvas, proj.pos, s, e.foodType ?? FoodType.cinnamonRoll);
        break;
      case EntityKind.obstacle:
        _drawObstacle(canvas, proj.pos, s, e.obstacleType!, e.variant);
        break;
      case EntityKind.powerUp:
        _drawPowerUp(canvas, proj.pos, s, e.powerUpType!);
        break;
    }
  }

  void _drawFood(Canvas canvas, Offset pos, double s, FoodType type) {
    final c = Offset(pos.dx, pos.dy - 18 * s);
    final outline = Paint()
      ..color = const Color(0xFF5C4238)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (1.8 * s).clamp(0.7, 2.5);

    // Subtle ground shadow
    canvas.drawOval(
      Rect.fromCenter(center: pos, width: 22 * s, height: 6 * s),
      Paint()..color = const Color(0x303B2F4A),
    );

    switch (type) {
      case FoodType.cinnamonRoll:
        // Golden baked cinnamon roll with icing swirl!
        canvas.drawCircle(c, 13 * s, Paint()..color = const Color(0xFFE9A96B));
        canvas.drawCircle(c, 13 * s, outline);
        canvas.drawCircle(c, 9.5 * s, Paint()..color = const Color(0xFFFFF5E6));
        final swirl = Path()
          ..addArc(Rect.fromCircle(center: c, radius: 6.5 * s), 0, math.pi * 1.5)
          ..addArc(Rect.fromCircle(center: c, radius: 3.2 * s), math.pi * 1.5, math.pi * 1.3);
        canvas.drawPath(
          swirl,
          Paint()
            ..color = const Color(0xFFB36A3C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.1 * s).clamp(0.8, 3.0)
            ..strokeCap = StrokeCap.round,
        );
        break;

      case FoodType.macaron:
        // Pastel pink/mint French macaron
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: c + Offset(0, -5 * s), width: 24 * s, height: 9 * s), Radius.circular(6 * s)),
          Paint()..color = const Color(0xFFFF9EC3),
        );
        canvas.drawRect(
          Rect.fromCenter(center: c, width: 22 * s, height: 5 * s),
          Paint()..color = const Color(0xFFFFF9E6),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: c + Offset(0, 5 * s), width: 24 * s, height: 9 * s), Radius.circular(6 * s)),
          Paint()..color = const Color(0xFFFF9EC3),
        );
        break;

      case FoodType.strawberryCake:
        // Strawberry shortcake slice
        final cake = Path()
          ..moveTo(c.dx - 13 * s, c.dy + 9 * s)
          ..lineTo(c.dx + 13 * s, c.dy + 9 * s)
          ..lineTo(c.dx + 13 * s, c.dy - 6 * s)
          ..lineTo(c.dx - 11 * s, c.dy - 9 * s)
          ..close();
        canvas.drawPath(cake, Paint()..color = const Color(0xFFFFFBF2));
        canvas.drawPath(cake, outline);
        canvas.drawRect(
          Rect.fromLTWH(c.dx - 12 * s, c.dy, 24 * s, 3.5 * s),
          Paint()..color = const Color(0xFFFF5C8A),
        );
        // Strawberry on top
        canvas.drawCircle(c + Offset(0, -11 * s), 5.5 * s, Paint()..color = const Color(0xFFFF3B5C));
        break;

      case FoodType.milkTea:
        // Boba milk tea cup with straw
        final cup = Path()
          ..moveTo(c.dx - 9 * s, c.dy - 9 * s)
          ..lineTo(c.dx + 9 * s, c.dy - 9 * s)
          ..lineTo(c.dx + 7 * s, c.dy + 11 * s)
          ..lineTo(c.dx - 7 * s, c.dy + 11 * s)
          ..close();
        canvas.drawPath(cup, Paint()..color = const Color(0xFFF3CFA2));
        canvas.drawPath(cup, outline);
        // Straw
        canvas.drawLine(
          c + Offset(2 * s, -9 * s),
          c + Offset(5 * s, -18 * s),
          Paint()
            ..color = const Color(0xFF7EC8F8)
            ..strokeWidth = 3.2 * s
            ..strokeCap = StrokeCap.round,
        );
        // Boba pearls
        for (final px in [-4.0, 0.0, 4.0]) {
          canvas.drawCircle(c + Offset(px * s, 7 * s), 2.1 * s, Paint()..color = const Color(0xFF3E2723));
        }
        break;

      case FoodType.pudding:
        // Purin caramel custard pudding
        final body = Path()
          ..moveTo(c.dx - 12 * s, c.dy + 10 * s)
          ..lineTo(c.dx + 12 * s, c.dy + 10 * s)
          ..lineTo(c.dx + 9 * s, c.dy - 7 * s)
          ..lineTo(c.dx - 9 * s, c.dy - 7 * s)
          ..close();
        canvas.drawPath(body, Paint()..color = const Color(0xFFFFE57F));
        canvas.drawPath(body, outline);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: c + Offset(0, -7 * s), width: 19 * s, height: 6 * s), Radius.circular(4 * s)),
          Paint()..color = const Color(0xFF8D4E23),
        );
        break;

      case FoodType.goldenCrown:
        // Glowing golden cinnamon roll bonus!
        canvas.drawCircle(c, 18 * s, Paint()..color = const Color(0x55FFD166));
        canvas.drawCircle(c, 14 * s, Paint()..color = const Color(0xFFFFD147));
        canvas.drawCircle(c, 14 * s, outline);
        canvas.drawCircle(c, 7 * s, Paint()..color = const Color(0xFFFFF8D6));
        break;
    }
  }

  void _drawObstacle(Canvas canvas, Offset pos, double s, ObstacleType type, int variant) {
    // Soft 3D ambient occlusion shadow beneath every patisserie prop
    canvas.drawOval(
      Rect.fromCenter(center: pos + Offset(0, 3 * s), width: 68 * s, height: 15 * s),
      Paint()..color = const Color(0x423B2F4A),
    );

    switch (type) {
      case ObstacleType.lowFence:
        // 3D-shaded Strawberry Cream Swiss Roll Hurdle resting on biscuit posts!
        for (final px in [-24.0, 24.0]) {
          final postRect = Rect.fromLTWH(pos.dx + px * s - 5 * s, pos.dy - 26 * s, 10 * s, 26 * s);
          canvas.drawRRect(
            RRect.fromRectAndRadius(postRect, Radius.circular(4 * s)),
            Paint()
              ..shader = const LinearGradient(
                colors: [Color(0xFFFFE4B5), Color(0xFFE0A96D)],
              ).createShader(postRect),
          );
        }
        // Plush 3D cylindrical strawberry cake roll
        final rollRect = Rect.fromCenter(
          center: Offset(pos.dx, pos.dy - 20 * s),
          width: 64 * s,
          height: 24 * s,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rollRect, Radius.circular(12 * s)),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFB5D0), Color(0xFFFF6E9F), Color(0xFFD94A7B)],
            ).createShader(rollRect),
        );
        // Glossy white cream icing drizzle on top
        final dripRect = Rect.fromLTWH(pos.dx - 26 * s, pos.dy - 31 * s, 52 * s, 9 * s);
        canvas.drawRRect(
          RRect.fromRectAndRadius(dripRect, Radius.circular(5 * s)),
          Paint()..color = const Color(0xF5FFFDF9),
        );
        // Right-end spiral cross-section (3D cylinder depth!)
        final endCenter = Offset(pos.dx + 24 * s, pos.dy - 20 * s);
        canvas.drawOval(
          Rect.fromCenter(center: endCenter, width: 12 * s, height: 22 * s),
          Paint()..color = const Color(0xFFFFF6EB),
        );
        canvas.drawOval(
          Rect.fromCenter(center: endCenter, width: 6 * s, height: 12 * s),
          Paint()
            ..color = const Color(0xFFFF7AA8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.0 * s).clamp(0.8, 3.0),
        );
        break;

      case ObstacleType.highArch:
        // 3D-shaded Pastel Café Cloud-Ribbon Archway (clear open tunnel underneath to SLIDE!)
        for (final px in [-29.0, 21.0]) {
          final colRect = Rect.fromLTWH(pos.dx + px * s, pos.dy - 82 * s, 9 * s, 82 * s);
          canvas.drawRRect(
            RRect.fromRectAndRadius(colRect, Radius.circular(4.5 * s)),
            Paint()
              ..shader = const LinearGradient(
                colors: [Color(0xFFFFFFFF), Color(0xFFFFD1E3), Color(0xFFE59BB8)],
              ).createShader(colRect),
          );
        }
        // Plush 3D sky-blue café signboard canopy high overhead
        final canopyRect = Rect.fromLTWH(pos.dx - 33 * s, pos.dy - 88 * s, 66 * s, 32 * s);
        canvas.drawRRect(
          RRect.fromRectAndRadius(canopyRect, Radius.circular(14 * s)),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF9BE0FF), Color(0xFF5CB8F2), Color(0xFF3E8FD1)],
            ).createShader(canopyRect),
        );
        // Glossy 3D highlight rim across top of canopy
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(pos.dx - 26 * s, pos.dy - 85 * s, 52 * s, 7 * s),
            Radius.circular(4 * s),
          ),
          Paint()..color = const Color(0x88FFFFFF),
        );
        // Scalloped white café awning clouds along bottom edge of arch
        for (var i = -2; i <= 2; i++) {
          canvas.drawCircle(
            Offset(pos.dx + i * 12.0 * s, pos.dy - 56 * s),
            7.2 * s,
            Paint()..color = const Color(0xFFFFFBFE),
          );
        }
        break;

      case ObstacleType.tallBlocker:
        // 3D-shaded Giant Sanrio Patisserie Blockers (DODGE Left/Right!)
        if (variant % 3 == 0) {
          // Variant 0: Giant 3D Strawberry Shortcake Tower
          final t1 = Rect.fromLTWH(pos.dx - 30 * s, pos.dy - 36 * s, 60 * s, 36 * s);
          canvas.drawRRect(
            RRect.fromRectAndRadius(t1, Radius.circular(12 * s)),
            Paint()
              ..shader = const LinearGradient(
                colors: [Color(0xFFFFFBF4), Color(0xFFFFE9D6), Color(0xFFE8C5A8)],
              ).createShader(t1),
          );
          canvas.drawRect(
            Rect.fromLTWH(pos.dx - 29 * s, pos.dy - 21 * s, 58 * s, 6 * s),
            Paint()..color = const Color(0xFFFF6E9F),
          );
          final t2 = Rect.fromLTWH(pos.dx - 22 * s, pos.dy - 68 * s, 44 * s, 34 * s);
          canvas.drawRRect(
            RRect.fromRectAndRadius(t2, Radius.circular(11 * s)),
            Paint()
              ..shader = const LinearGradient(
                colors: [Color(0xFFFFCBE0), Color(0xFFFF8BB8), Color(0xFFD95B8B)],
              ).createShader(t2),
          );
          // Whipped cream cloud + glossy 3D strawberry on top
          canvas.drawCircle(Offset(pos.dx, pos.dy - 73 * s), 12 * s, Paint()..color = Colors.white);
          final berryCenter = Offset(pos.dx, pos.dy - 83 * s);
          canvas.drawCircle(
            berryCenter,
            10 * s,
            Paint()
              ..shader = RadialGradient(
                center: const Alignment(-0.35, -0.35),
                colors: const [Color(0xFFFF8A9D), Color(0xFFFF2E55), Color(0xFFC21638)],
              ).createShader(Rect.fromCircle(center: berryCenter, radius: 10 * s)),
          );
        } else if (variant % 3 == 1) {
          // Variant 1: Giant 3D Cinnamoroll Sky-Blue Porcelain Teacup
          canvas.drawOval(
            Rect.fromCenter(center: Offset(pos.dx, pos.dy - 4 * s), width: 68 * s, height: 14 * s),
            Paint()..color = const Color(0xFFEBF7FF),
          );
          // Curved cup handle
          canvas.drawArc(
            Rect.fromCenter(center: Offset(pos.dx + 26 * s, pos.dy - 36 * s), width: 22 * s, height: 28 * s),
            -math.pi * 0.5,
            math.pi,
            false,
            Paint()
              ..color = const Color(0xFF7EC8F8)
              ..style = PaintingStyle.stroke
              ..strokeWidth = (6.0 * s).clamp(2.0, 8.0)
              ..strokeCap = StrokeCap.round,
          );
          final cupRect = Rect.fromLTWH(pos.dx - 28 * s, pos.dy - 64 * s, 56 * s, 60 * s);
          canvas.drawRRect(
            RRect.fromRectAndRadius(cupRect, Radius.circular(20 * s)),
            Paint()
              ..shader = const LinearGradient(
                colors: [Color(0xFFB5E6FF), Color(0xFF6EC1F8), Color(0xFF4394D4)],
              ).createShader(cupRect),
          );
          // Overflowing 3D latte foam clouds on top
          for (final ox in [-14.0, 0.0, 14.0]) {
            canvas.drawCircle(
              Offset(pos.dx + ox * s, pos.dy - 67 * s - (ox == 0 ? 5 * s : 0)),
              13 * s,
              Paint()..color = const Color(0xFFFFFBF5),
            );
          }
        } else {
          // Variant 2: Giant 3D Pompompurin Caramel Custard Pudding
          final pudPath = Path()
            ..moveTo(pos.dx - 30 * s, pos.dy - 2 * s)
            ..lineTo(pos.dx + 30 * s, pos.dy - 2 * s)
            ..lineTo(pos.dx + 22 * s, pos.dy - 68 * s)
            ..lineTo(pos.dx - 22 * s, pos.dy - 68 * s)
            ..close();
          canvas.drawPath(
            pudPath,
            Paint()
              ..shader = const LinearGradient(
                colors: [Color(0xFFFFF4B8), Color(0xFFFFDE6E), Color(0xFFE6B639)],
              ).createShader(Rect.fromLTWH(pos.dx - 30 * s, pos.dy - 68 * s, 60 * s, 66 * s)),
          );
          // Glossy dark caramel dome cap
          final capRect = Rect.fromCenter(center: Offset(pos.dx, pos.dy - 68 * s), width: 48 * s, height: 22 * s);
          canvas.drawRRect(
            RRect.fromRectAndRadius(capRect, Radius.circular(11 * s)),
            Paint()
              ..shader = const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFA85B2A), Color(0xFF6B3414)],
              ).createShader(capRect),
          );
          // Whipped cream + cherry
          canvas.drawCircle(Offset(pos.dx, pos.dy - 80 * s), 9 * s, Paint()..color = Colors.white);
          canvas.drawCircle(Offset(pos.dx, pos.dy - 88 * s), 6 * s, Paint()..color = const Color(0xFFFF3855));
        }
        break;

      case ObstacleType.gap:
        break;
    }
  }

  void _drawPowerUp(Canvas canvas, Offset pos, double s, PowerUpType type) {
    final c = Offset(pos.dx, pos.dy - 24 * s);
    final pulse = 1.0 + math.sin(engine.worldTime * 7.0) * 0.12;
    canvas.drawCircle(c, 22 * s * pulse, Paint()..color = type.color.withValues(alpha: 0.35));
    canvas.drawCircle(c, 14 * s * pulse, Paint()..color = type.color);
    canvas.drawCircle(
      c,
      14 * s * pulse,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * s,
    );
    // Bright sparkle center
    canvas.drawCircle(c, 5.5 * s, Paint()..color = const Color(0xFFFFFFFF));
  }

  void _drawRunner(Canvas canvas, Size size, double horizonY) {
    final proj = _project(size, horizonY, engine.playerLaneX, 0, _playerZ);
    drawSanrioRunner(
      canvas: canvas,
      baseCenter: proj.pos,
      scale: (proj.scale * 1.32).clamp(0.95, 1.85),
      characterId: engine.saveData.selectedCharacter,
      runPhase: engine.runAnimPhase,
      jumpY: engine.jumpY,
      isSliding: engine.isSliding,
      hasShield: engine.hasPowerUp(PowerUpType.shield),
      hasDash: engine.hasPowerUp(PowerUpType.dash),
      native3DActive: native3DActive,
      jumpVel: engine.jumpVel,
      laneTilt: engine.targetLane - engine.playerLaneX,
    );
  }

  void _drawChaser(Canvas canvas, Size size) {
    // Mischievous dark-lavender Cinnamon Storm Cloud looming behind!
    final prox = engine.chaserProximity.clamp(0.0, 1.0);
    final cy = size.height + 70 - prox * 115;
    final cx = size.width * 0.5 + engine.playerLaneX * 55;
    final puff = Paint()..color = const Color(0xD84C3B66);

    canvas.drawCircle(Offset(cx, cy), 56, puff);
    canvas.drawCircle(Offset(cx - 46, cy + 12), 42, puff);
    canvas.drawCircle(Offset(cx + 46, cy + 12), 42, puff);

    // Cute mischievous glowing eyes on the chaser cloud
    final eyePaint = Paint()..color = const Color(0xFFFFD166);
    canvas.drawCircle(Offset(cx - 16, cy - 12), 6, eyePaint);
    canvas.drawCircle(Offset(cx + 16, cy - 12), 6, eyePaint);
  }

  void _drawSpeedLines(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 10; i++) {
      final side = i.isEven ? 0.08 : 0.92;
      final x = size.width * side + math.sin(i * 3.1) * 24;
      final y = ((engine.worldTime * 900 + i * 110) % size.height);
      canvas.drawLine(Offset(x, y), Offset(x, y + 42), paint);
    }
  }

  void _drawParticlesAndTexts(Canvas canvas, Size size) {
    for (final p in engine.particles) {
      final alpha = (p.life / p.maxLife).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(p.x * size.width, p.y * size.height),
        p.size * alpha,
        Paint()..color = p.color.withValues(alpha: alpha),
      );
    }

    for (final ft in engine.floatingTexts) {
      final alpha = (ft.life / ft.maxLife).clamp(0.0, 1.0);
      final tp = TextPainter(
        text: TextSpan(
          text: ft.text,
          style: TextStyle(
            color: ft.color.withValues(alpha: alpha),
            fontSize: 18,
            fontWeight: FontWeight.w900,
            shadows: [
              Shadow(
                color: Colors.white.withValues(alpha: alpha),
                blurRadius: 6,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(ft.x * size.width - tp.width * 0.5, ft.y * size.height - tp.height * 0.5),
      );
    }
  }

  @override
  bool shouldRepaint(covariant WorldPainter oldDelegate) => true;
}
