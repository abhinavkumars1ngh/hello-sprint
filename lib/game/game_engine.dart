import 'dart:math' as math;
import 'dart:ui';

import '../models/game_models.dart';

enum GamePhase { menu, playing, paused, gameOver }

enum HapticKind { light, medium, heavy, selection }

class GameEngine {
  GameEngine({
    required this.saveData,
    this.onHaptic,
    this.onSaveRequested,
    int? seed,
  }) : _rng = math.Random(seed);

  final SaveData saveData;
  final void Function(HapticKind kind)? onHaptic;
  final VoidCallback? onSaveRequested;
  final math.Random _rng;

  GamePhase phase = GamePhase.menu;

  // Run stats
  double distance = 0.0;
  int score = 0;
  int runTreats = 0;
  bool isNewBest = false;
  String gameOverReason = '';

  // World & motion (cozy, forgiving speed curve)
  double speed = 20.5;
  static const double baseSpeed = 20.5;
  static const double maxSpeed = 40.0;
  double worldTime = 0.0;
  double trackScroll = 0.0;

  // Curvature & orbiting landmark
  double roadCurve = 0.0;
  double targetCurve = 0.0;
  double curveTimer = 3.0;
  double orbitAngle = 0.0;
  double cameraTilt = 0.0;
  double screenShake = 0.0;
  double turnSweep = 0.0; // -1..1 visual whip on 90-degree turn

  // Theme zone cycling
  int zoneIndex = 0;
  ThemeZone get currentZone => ThemeZone.values[zoneIndex % ThemeZone.values.length];

  // Player state
  int targetLane = 0; // -1, 0, 1
  double playerLaneX = 0.0;
  double jumpY = 0.0;
  double jumpVel = 0.0;
  double slideTimer = 0.0;
  double runAnimPhase = 0.0;
  double invulnerableTimer = 0.0;

  bool get isJumping => jumpY > 0.01 || jumpVel > 0.0;
  bool get isSliding => slideTimer > 0.0 && jumpY <= 0.05;

  // Chaser mechanic (Temple Run stumble & pursuit)
  double chaserProximity = 0.0; // 0 = far, 1 = right behind player

  // Active power-up timers
  final Map<PowerUpType, double> activePowerUps = {};

  bool hasPowerUp(PowerUpType type) => (activePowerUps[type] ?? 0.0) > 0.0;

  // World entities
  final List<TrackEntity> entities = [];
  TurnEvent? pendingTurn;
  double _nextSpawnZ = 28.0;
  double _nextTurnDistance = 220.0;

  // Visual effects
  final List<Particle> particles = [];
  final List<FloatingText> floatingTexts = [];

  static const double _jumpVelocity = 13.0;
  static const double _gravity = 29.0;
  static const double _slideDuration = 0.85;
  static const double _horizonZ = 115.0;

  SanrioCharacter get activeCharacter =>
      SanrioCharacter.byId(saveData.selectedCharacter);

  void startNewRun() {
    phase = GamePhase.playing;
    distance = 0.0;
    score = 0;
    runTreats = 0;
    isNewBest = false;
    gameOverReason = '';

    speed = baseSpeed;
    trackScroll = 0.0;
    roadCurve = 0.0;
    targetCurve = 0.0;
    curveTimer = 4.0;
    cameraTilt = 0.0;
    screenShake = 0.0;
    turnSweep = 0.0;
    zoneIndex = 0;

    targetLane = 0;
    playerLaneX = 0.0;
    jumpY = 0.0;
    jumpVel = 0.0;
    slideTimer = 0.0;
    invulnerableTimer = 1.0;
    chaserProximity = 0.0; // Start relaxed & welcoming

    activePowerUps.clear();
    entities.clear();
    particles.clear();
    floatingTexts.clear();
    pendingTurn = null;
    _nextTurnDistance = 220.0;

    // Seed inviting warm-up trail of cinnamon rolls + generously spaced starter waves
    for (var i = 0; i < 5; i++) {
      entities.add(
        TrackEntity(
          kind: EntityKind.food,
          lane: 0,
          z: 16.0 + i * 5.0,
          foodType: FoodType.cinnamonRoll,
        ),
      );
    }
    _spawnWaveAt(48.0, forcedPattern: 0); // Generous warm-up dodge
    _spawnWaveAt(88.0, forcedPattern: 1); // Jumpable Swiss roll hurdle
    _nextSpawnZ = 128.0;

    onHaptic?.call(HapticKind.medium);
  }

  void pause() {
    if (phase == GamePhase.playing) {
      phase = GamePhase.paused;
    }
  }

  void resume() {
    if (phase == GamePhase.paused) {
      phase = GamePhase.playing;
    }
  }

  void returnToMenu() {
    phase = GamePhase.menu;
    entities.clear();
    particles.clear();
    floatingTexts.clear();
    pendingTurn = null;
    activePowerUps.clear();
    chaserProximity = 0.0;
    screenShake = 0.0;
    cameraTilt = 0.0;
    turnSweep = 0.0;
  }

  // --- Controls ---

  void swipeLeft() {
    if (phase != GamePhase.playing) return;

    // Check if we're in a left-turn zone first!
    if (_tryCompleteTurn(TurnDirection.left)) return;

    if (targetLane > -1) {
      targetLane--;
      cameraTilt = -0.14;
      onHaptic?.call(HapticKind.selection);
    } else {
      // Gentle harmless bounce on outer cloud rail (never punishes extra swipes!)
      cameraTilt = -0.06;
      onHaptic?.call(HapticKind.light);
    }
  }

  void swipeRight() {
    if (phase != GamePhase.playing) return;

    if (_tryCompleteTurn(TurnDirection.right)) return;

    if (targetLane < 1) {
      targetLane++;
      cameraTilt = 0.14;
      onHaptic?.call(HapticKind.selection);
    } else {
      cameraTilt = 0.06;
      onHaptic?.call(HapticKind.light);
    }
  }

  void swipeUp() {
    if (phase != GamePhase.playing) return;
    if (jumpY <= 0.08) {
      jumpVel = _jumpVelocity;
      slideTimer = 0.0;
      onHaptic?.call(HapticKind.light);
      _spawnBurst(0.5 + playerLaneX * 0.18, 0.80, activeCharacter.trailColor, 8);
    }
  }

  void swipeDown() {
    if (phase != GamePhase.playing) return;
    if (jumpY > 0.05) {
      // Fast-fall slam into slide!
      jumpVel = -22.0;
    }
    slideTimer = _slideDuration;
    onHaptic?.call(HapticKind.light);
  }

  bool _tryCompleteTurn(TurnDirection dir) {
    final turn = pendingTurn;
    if (turn == null || turn.completed) return false;
    if (turn.z <= 18.0 && turn.z >= -3.5) {
      if (turn.direction == dir) {
        _completeTurn(turn);
        return true;
      } else {
        // Swiped the wrong way at a corner!
        _handleFatalHit('Missed the ${turn.direction.name} corner!');
        return true;
      }
    }
    return false;
  }

  void _completeTurn(TurnEvent turn) {
    turn.completed = true;
    turnSweep = turn.direction == TurnDirection.left ? -1.0 : 1.0;
    orbitAngle += turn.direction == TurnDirection.left ? 1.15 : -1.15;
    zoneIndex = (zoneIndex + 1) % ThemeZone.values.length;
    targetLane = 0;
    final bonus = hasPowerUp(PowerUpType.doubleTreats) ? 300 : 150;
    score += bonus;
    _spawnFloatingText('+$bonus ${currentZone.name}!', 0.5, 0.34, const Color(0xFFFF6B9D));
    _spawnBurst(0.5, 0.55, currentZone.edgeColor, 18);
    onHaptic?.call(HapticKind.medium);

    // Clear any leftover entities behind the turn
    entities.removeWhere((e) => e.z < turn.z + 10.0);
    _nextSpawnZ = math.max(_nextSpawnZ, 26.0);
    pendingTurn = null;
  }

  // --- Frame Update ---

  void update(double rawDt) {
    final dt = rawDt.clamp(0.0, 0.05);
    worldTime += dt;

    if (phase == GamePhase.menu) {
      // Gentle living attract-mode backdrop
      trackScroll += 10.0 * dt;
      runAnimPhase += 6.0 * dt;
      orbitAngle += 0.08 * dt;
      roadCurve = math.sin(worldTime * 0.45) * 0.35;
      return;
    }

    if (phase != GamePhase.playing) {
      _updateEffects(dt);
      return;
    }

    // Gentle speed progression & dash boost
    final targetBaseSpeed = (baseSpeed + distance * 0.011).clamp(baseSpeed, maxSpeed);
    final dashMultiplier = hasPowerUp(PowerUpType.dash) ? 1.55 : 1.0;
    speed += (targetBaseSpeed * dashMultiplier - speed) * math.min(1.0, dt * 4.0);

    final dz = speed * dt;
    distance += dz * 0.55;
    trackScroll += dz;
    runAnimPhase += speed * 0.34 * dt;

    // Score ticks up continuously with distance
    final scoreMult = hasPowerUp(PowerUpType.doubleTreats) ? 2 : 1;
    score += (dz * 0.8 * scoreMult).round();

    // Orbit around the central cloud-island landmark
    orbitAngle += (0.04 + roadCurve.abs() * 0.08) * dt;

    // Smooth road curvature
    curveTimer -= dt;
    if (curveTimer <= 0.0) {
      curveTimer = 3.2 + _rng.nextDouble() * 3.5;
      targetCurve = (_rng.nextDouble() * 2.0 - 1.0) * 0.85;
    }
    roadCurve += (targetCurve - roadCurve) * math.min(1.0, dt * 1.1);

    // Camera polish
    cameraTilt *= math.pow(0.02, dt).toDouble();
    screenShake = math.max(0.0, screenShake - dt * 3.5);
    turnSweep *= math.pow(0.015, dt).toDouble();

    // Player lane interpolation
    playerLaneX += (targetLane - playerLaneX) * math.min(1.0, dt * 15.0);

    // Jump physics
    if (jumpY > 0.0 || jumpVel != 0.0) {
      jumpY += jumpVel * dt;
      jumpVel -= _gravity * dt;
      if (jumpY <= 0.0) {
        jumpY = 0.0;
        jumpVel = 0.0;
      }
    }

    // Slide & invulnerability timers
    if (slideTimer > 0.0) slideTimer = math.max(0.0, slideTimer - dt);
    if (invulnerableTimer > 0.0) {
      invulnerableTimer = math.max(0.0, invulnerableTimer - dt);
    }

    // Chaser decays smoothly if running cleanly
    if (chaserProximity > 0.0) {
      chaserProximity = math.max(0.0, chaserProximity - dt * 0.22);
    }

    // Active power-up countdowns
    final expired = <PowerUpType>[];
    activePowerUps.forEach((key, val) {
      final next = val - dt;
      if (next <= 0.0) {
        expired.add(key);
      } else {
        activePowerUps[key] = next;
      }
    });
    for (final k in expired) {
      activePowerUps.remove(k);
    }

    // Advance entities & turn
    _updateTurn(dz);
    _updateEntities(dz, dt);
    _spawnTrackContent(dz);
    _updateEffects(dt);
  }

  void _updateTurn(double dz) {
    // Smoothly cycle pastel café zones every 220m without jarring forced turns.
    if (distance >= _nextTurnDistance) {
      zoneIndex = (zoneIndex + 1) % ThemeZone.values.length;
      _nextTurnDistance = distance + 220.0;
      _spawnFloatingText(currentZone.name, 0.5, 0.34, currentZone.edgeColor);
      _spawnBurst(0.5, 0.50, currentZone.edgeColor, 14);
    }
  }

  void _updateEntities(double dz, double dt) {
    final magnetActive = hasPowerUp(PowerUpType.magnet);
    final dashActive = hasPowerUp(PowerUpType.dash);
    final doubleActive = hasPowerUp(PowerUpType.doubleTreats);

    for (final e in entities) {
      e.z -= dz;

      // Magnet pulls nearby food smoothly toward the player
      if (magnetActive &&
          e.kind == EntityKind.food &&
          !e.collected &&
          e.z < 26.0 &&
          e.z > -1.0) {
        e.lane += (playerLaneX - e.lane) * math.min(1.0, dt * 11.0);
        e.yOffset += (jumpY - e.yOffset) * math.min(1.0, dt * 8.0);
      }

      // Collision window around player (z in [-1.6, 2.2])
      if (e.z <= 2.2 && e.z >= -1.6) {
        final laneDist = (e.lane - playerLaneX).abs();

        if (e.kind == EntityKind.food && !e.collected) {
          final collectRadius = magnetActive ? 0.95 : 0.58;
          final verticalOk = (jumpY - e.yOffset).abs() < 1.35;
          if (laneDist < collectRadius && verticalOk) {
            e.collected = true;
            final food = e.foodType ?? FoodType.cinnamonRoll;
            final mult = doubleActive ? 2 : 1;
            final gainedTreats = food.treats * mult;
            final gainedPoints = food.points * mult;
            runTreats += gainedTreats;
            score += gainedPoints;
            onHaptic?.call(HapticKind.light);

            final sx = 0.5 + playerLaneX * 0.18;
            final sy = 0.72 - jumpY * 0.08;
            _spawnBurst(sx, sy, const Color(0xFFFFD166), 6);
            if (food == FoodType.goldenCrown || food == FoodType.pudding) {
              _spawnFloatingText('+$gainedTreats ${food.name}!', sx, sy - 0.05, const Color(0xFFFF9F1C));
            }
          }
        } else if (e.kind == EntityKind.powerUp && !e.collected) {
          if (laneDist < 0.62 && jumpY < 1.6) {
            e.collected = true;
            final p = e.powerUpType!;
            activePowerUps[p] = p.duration;
            onHaptic?.call(HapticKind.medium);
            _spawnBurst(0.5 + playerLaneX * 0.18, 0.72, p.color, 16);
            _spawnFloatingText(p.name, 0.5, 0.36, p.color);
          }
        } else if (e.kind == EntityKind.obstacle && !e.hit) {
          final obs = e.obstacleType!;
          final inObstacleDepth = e.z <= 1.6 && e.z >= -1.0;
          if (obs == ObstacleType.gap) {
            if (e.z <= 1.0 && e.z >= -1.0 && jumpY < 0.30 && !dashActive) {
              e.hit = true;
              _handleFatalHit('Fell into a cloud gap!');
            }
          } else if (inObstacleDepth && laneDist < 0.36) {
            if (dashActive) {
              // Smash right through obstacles during Cinnamon Dash!
              e.hit = true;
              score += 50;
              _spawnBurst(0.5 + e.lane * 0.18, 0.72, const Color(0xFFFFC145), 12);
            } else if (invulnerableTimer <= 0.0) {
              if (obs == ObstacleType.lowFence) {
                if (jumpY < 0.48) {
                  e.hit = true;
                  _triggerStumble('Tripped on a Swiss roll hurdle!');
                }
              } else if (obs == ObstacleType.highArch) {
                if (!isSliding) {
                  e.hit = true;
                  _triggerStumble('Bumped a café arch!');
                }
              } else if (obs == ObstacleType.tallBlocker) {
                e.hit = true;
                _handleFatalHit('Bumped into a giant pastry!');
              }
            }
          }
        }
      }
    }

    entities.removeWhere((e) => e.z < -8.0 || e.collected);
  }

  void _triggerStumble(String reason) {
    if (hasPowerUp(PowerUpType.dash)) return;
    if (invulnerableTimer > 0.0) return;

    if (chaserProximity > 0.35) {
      _handleFatalHit('Caught by Chowder! ($reason)');
      return;
    }

    chaserProximity = 1.0;
    invulnerableTimer = 1.25;
    screenShake = 0.45;
    speed = math.max(baseSpeed * 0.88, speed * 0.85);
    onHaptic?.call(HapticKind.medium);
    _spawnFloatingText('Stumbled! Watch out!', 0.5, 0.42, const Color(0xFFFF5E7E));
  }

  void _handleFatalHit(String reason) {
    if (hasPowerUp(PowerUpType.shield)) {
      activePowerUps.remove(PowerUpType.shield);
      invulnerableTimer = 1.2;
      screenShake = 0.45;
      chaserProximity = 0.0;
      onHaptic?.call(HapticKind.medium);
      _spawnBurst(0.5 + playerLaneX * 0.18, 0.72, const Color(0xFF69C9FF), 20);
      _spawnFloatingText('Cloud Shield Saved!', 0.5, 0.38, const Color(0xFF69C9FF));
      return;
    }

    phase = GamePhase.gameOver;
    gameOverReason = reason;
    screenShake = 0.45;
    onHaptic?.call(HapticKind.heavy);

    // Persist progress
    saveData.totalTreats += runTreats;
    if (score > saveData.highScore) {
      saveData.highScore = score;
      isNewBest = true;
    }
    if (distance.round() > saveData.bestDistance) {
      saveData.bestDistance = distance.round();
    }
    onSaveRequested?.call();
  }

  void _spawnTrackContent(double dz) {
    _nextSpawnZ -= dz;
    while (_nextSpawnZ <= _horizonZ - 6.0) {
      // Don't clutter right on top of an upcoming corner turn
      final turn = pendingTurn;
      if (turn != null && (turn.z - _nextSpawnZ).abs() < 20.0) {
        _nextSpawnZ += 16.0;
        continue;
      }
      final spacing = _spawnWaveAt(_nextSpawnZ);
      _nextSpawnZ += spacing;
    }
  }

  double _spawnWaveAt(double spawnZ, {int? forcedPattern}) {
    final pattern = forcedPattern ?? _rng.nextInt(7);
    // Generous breathing room early on, tightening gently only at higher distances
    final extraSpace = (14.0 - distance * 0.012).clamp(4.0, 14.0);

    switch (pattern) {
      case 0:
        // One or two tall blockers + clear open lane lined with cinnamon rolls
        final openLane = _rng.nextInt(3) - 1;
        for (var l = -1; l <= 1; l++) {
          if (l != openLane) {
            entities.add(TrackEntity(
              kind: EntityKind.obstacle,
              lane: l.toDouble(),
              z: spawnZ,
              obstacleType: ObstacleType.tallBlocker,
              variant: _rng.nextInt(3),
            ));
          } else {
            _spawnFoodLine(l.toDouble(), spawnZ - 6.0, 4, _pickFood());
          }
        }
        return 29.0 + extraSpace;

      case 1:
        // Low Swiss roll hurdle across all 3 lanes with jump-arc food over it!
        final lane = (_rng.nextInt(3) - 1).toDouble();
        for (var l = -1; l <= 1; l++) {
          entities.add(TrackEntity(
            kind: EntityKind.obstacle,
            lane: l.toDouble(),
            z: spawnZ,
            obstacleType: ObstacleType.lowFence,
          ));
        }
        for (var i = -2; i <= 2; i++) {
          final arcY = math.max(0.0, 1.55 - (i * i) * 0.34);
          entities.add(TrackEntity(
            kind: EntityKind.food,
            lane: lane,
            z: spawnZ + i * 3.0,
            yOffset: arcY,
            foodType: i == 0 ? FoodType.strawberryCake : FoodType.cinnamonRoll,
          ));
        }
        return 31.0 + extraSpace;

      case 2:
        // High café arch to slide under + treats right underneath
        final lane = (_rng.nextInt(3) - 1).toDouble();
        for (var l = -1; l <= 1; l++) {
          entities.add(TrackEntity(
            kind: EntityKind.obstacle,
            lane: l.toDouble(),
            z: spawnZ,
            obstacleType: ObstacleType.highArch,
          ));
        }
        _spawnFoodLine(lane, spawnZ - 5.0, 4, FoodType.macaron);
        return 30.0 + extraSpace;

      case 3:
        // Single tall patisserie blocker + cozy treat line in open lane
        final blockLane = _rng.nextInt(3) - 1;
        final treatLane = blockLane == 0 ? (_rng.nextBool() ? -1 : 1) : 0;
        entities.add(TrackEntity(
          kind: EntityKind.obstacle,
          lane: blockLane.toDouble(),
          z: spawnZ,
          obstacleType: ObstacleType.tallBlocker,
          variant: _rng.nextInt(3),
        ));
        _spawnFoodLine(treatLane.toDouble(), spawnZ - 5.0, 4, FoodType.pudding);
        return 28.0 + extraSpace;

      case 4:
        // Diagonal sweet food slalom with a single tall obstacle
        final startLane = _rng.nextBool() ? -1 : 1;
        for (var i = 0; i < 5; i++) {
          final l = (startLane * (1 - i * 0.5)).clamp(-1.0, 1.0);
          entities.add(TrackEntity(
            kind: EntityKind.food,
            lane: l,
            z: spawnZ + i * 4.0,
            foodType: _pickFood(),
          ));
        }
        entities.add(TrackEntity(
          kind: EntityKind.obstacle,
          lane: (-startLane).toDouble(),
          z: spawnZ + 4.0,
          obstacleType: ObstacleType.tallBlocker,
          variant: _rng.nextInt(3),
        ));
        return 32.0 + extraSpace;

      case 5:
        // Mixed obstacle row (1 tall, 1 low hurdle, 1 clear) + treats
        final lanes = [-1, 0, 1]..shuffle(_rng);
        entities.add(TrackEntity(
          kind: EntityKind.obstacle,
          lane: lanes[0].toDouble(),
          z: spawnZ,
          obstacleType: ObstacleType.tallBlocker,
          variant: _rng.nextInt(3),
        ));
        entities.add(TrackEntity(
          kind: EntityKind.obstacle,
          lane: lanes[1].toDouble(),
          z: spawnZ,
          obstacleType: ObstacleType.lowFence,
        ));
        _spawnFoodLine(lanes[2].toDouble(), spawnZ - 5.0, 4, _pickFood());
        return 30.0 + extraSpace;

      default:
        // Pure bonus treat runway + Power-Up!
        final lane = (_rng.nextInt(3) - 1).toDouble();
        _spawnFoodLine(lane, spawnZ, 5, _pickFood());
        if (_rng.nextDouble() < 0.65) {
          final pType = PowerUpType.values[_rng.nextInt(PowerUpType.values.length)];
          final pLane = ((lane.round() + (_rng.nextBool() ? 1 : -1)).clamp(-1, 1)).toDouble();
          entities.add(TrackEntity(
            kind: EntityKind.powerUp,
            lane: pLane,
            z: spawnZ + 8.0,
            powerUpType: pType,
          ));
        }
        return 30.0 + extraSpace;
    }
  }

  void _spawnFoodLine(double lane, double startZ, int count, FoodType type) {
    for (var i = 0; i < count; i++) {
      entities.add(TrackEntity(
        kind: EntityKind.food,
        lane: lane,
        z: startZ + i * 3.8,
        foodType: i == count - 1 && _rng.nextDouble() < 0.14
            ? FoodType.goldenCrown
            : type,
      ));
    }
  }

  FoodType _pickFood() {
    final r = _rng.nextDouble();
    if (r < 0.34) return FoodType.cinnamonRoll;
    if (r < 0.56) return FoodType.macaron;
    if (r < 0.74) return FoodType.strawberryCake;
    if (r < 0.88) return FoodType.milkTea;
    if (r < 0.97) return FoodType.pudding;
    return FoodType.goldenCrown;
  }

  void _spawnBurst(double normX, double normY, Color color, int count) {
    for (var i = 0; i < count; i++) {
      final angle = _rng.nextDouble() * math.pi * 2;
      final spd = 0.08 + _rng.nextDouble() * 0.24;
      particles.add(Particle(
        x: normX,
        y: normY,
        vx: math.cos(angle) * spd,
        vy: math.sin(angle) * spd - 0.12,
        size: 3.0 + _rng.nextDouble() * 4.5,
        color: color,
        life: 0.35 + _rng.nextDouble() * 0.35,
      ));
    }
  }

  void _spawnFloatingText(String text, double normX, double normY, Color color) {
    floatingTexts.add(FloatingText(text: text, x: normX, y: normY, color: color));
  }

  void _updateEffects(double dt) {
    if (screenShake > 0.0) {
      screenShake = math.max(0.0, screenShake - dt * 2.4);
    }
    for (final p in particles) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy += 0.45 * dt;
      p.life -= dt;
    }
    particles.removeWhere((p) => p.life <= 0.0);

    for (final ft in floatingTexts) {
      ft.y -= 0.10 * dt;
      ft.life -= dt;
    }
    floatingTexts.removeWhere((ft) => ft.life <= 0.0);
  }

  // Character unlocking / selection
  bool selectOrUnlockCharacter(SanrioCharacter character) {
    if (saveData.unlockedCharacters.contains(character.id)) {
      saveData.selectedCharacter = character.id;
      onSaveRequested?.call();
      onHaptic?.call(HapticKind.selection);
      return true;
    }
    if (saveData.totalTreats >= character.unlockCost) {
      saveData.totalTreats -= character.unlockCost;
      saveData.unlockedCharacters.add(character.id);
      saveData.selectedCharacter = character.id;
      onSaveRequested?.call();
      onHaptic?.call(HapticKind.medium);
      return true;
    }
    onHaptic?.call(HapticKind.heavy);
    return false;
  }
}
