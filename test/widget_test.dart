import 'dart:io';
import 'dart:ui';

import 'package:cinnamoroll_run/game/game_engine.dart';
import 'package:cinnamoroll_run/main.dart';
import 'package:cinnamoroll_run/models/game_models.dart';
import 'package:cinnamoroll_run/rendering/world_painter.dart';
import 'package:cinnamoroll_run/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GameEngine unit tests', () {
    test('starts run, switches lanes, jumps, and slides', () {
      final engine = GameEngine(saveData: SaveData(), seed: 42);
      expect(engine.phase, GamePhase.menu);

      engine.startNewRun();
      expect(engine.phase, GamePhase.playing);
      expect(engine.targetLane, 0);

      engine.swipeLeft();
      expect(engine.targetLane, -1);

      engine.swipeRight();
      engine.swipeRight();
      expect(engine.targetLane, 1);

      engine.swipeUp();
      engine.update(0.05);
      expect(engine.isJumping, isTrue);

      engine.swipeDown();
      for (var i = 0; i < 10; i++) {
        engine.update(0.04);
      }
      expect(engine.isSliding, isTrue);
    });

    test('collects food and increments treats and score', () {
      final engine = GameEngine(saveData: SaveData(), seed: 7);
      engine.startNewRun();
      engine.entities.clear();
      engine.entities.add(
        TrackEntity(
          kind: EntityKind.food,
          lane: 0,
          z: 1.5,
          foodType: FoodType.strawberryCake,
        ),
      );

      engine.update(0.016);
      expect(engine.runTreats, FoodType.strawberryCake.treats);
      expect(engine.score, greaterThanOrEqualTo(FoodType.strawberryCake.points));
    });

    test('Cloud Shield absorbs a fatal tall blocker hit', () {
      final engine = GameEngine(saveData: SaveData(), seed: 9);
      engine.startNewRun();
      engine.invulnerableTimer = 0.0;
      engine.activePowerUps[PowerUpType.shield] = 10.0;
      engine.entities.clear();
      engine.entities.add(
        TrackEntity(
          kind: EntityKind.obstacle,
          lane: 0,
          z: 1.0,
          obstacleType: ObstacleType.tallBlocker,
        ),
      );

      engine.update(0.016);
      expect(engine.phase, GamePhase.playing);
      expect(engine.hasPowerUp(PowerUpType.shield), isFalse);
    });

    test('advances pastel theme zone automatically with distance and never spawns floor gaps', () {
      final engine = GameEngine(saveData: SaveData(), seed: 11);
      engine.startNewRun();
      final initialZone = engine.zoneIndex;
      engine.distance = 350.0;
      engine.update(0.016);

      expect(engine.pendingTurn, isNull);
      expect(engine.zoneIndex, (initialZone + 1) % ThemeZone.values.length);
      expect(
        engine.entities.any((e) => e.obstacleType == ObstacleType.gap),
        isFalse,
      );
    });

    test('switches cleanly between Cinnamoroll, Pompompurin, and Pochacco', () {
      expect(SanrioCharacter.all.length, 3);
      final save = SaveData();
      final engine = GameEngine(saveData: save);
      final purin = SanrioCharacter.byId(SanrioCharacterId.pompompurin);

      final selected = engine.selectOrUnlockCharacter(purin);
      expect(selected, isTrue);
      expect(save.selectedCharacter, SanrioCharacterId.pompompurin);
    });

    test('returnToMenu immediately clears screenShake and cameraTilt', () {
      final engine = GameEngine(saveData: SaveData());
      engine.startNewRun();
      engine.screenShake = 0.8;
      engine.cameraTilt = 0.2;
      engine.returnToMenu();

      expect(engine.phase, GamePhase.menu);
      expect(engine.screenShake, 0.0);
      expect(engine.cameraTilt, 0.0);
    });
  });

  test('StorageService persists tiny JSON save cleanly', () async {
    final tmp = File('${Directory.systemTemp.path}/cinnarun_test_save.json');
    if (await tmp.exists()) await tmp.delete();

    final storage = StorageService(overridePath: tmp.path);
    final save = SaveData(highScore: 1234, bestDistance: 560, totalTreats: 88);
    save.selectedCharacter = SanrioCharacterId.pochacco;

    await storage.save(save);
    final bytes = await tmp.length();
    expect(bytes, lessThan(1024)); // < 1 KB!

    final loaded = await storage.load();
    expect(loaded.highScore, 1234);
    expect(loaded.bestDistance, 560);
    expect(loaded.totalTreats, 88);
    expect(loaded.selectedCharacter, SanrioCharacterId.pochacco);

    await tmp.delete();
  });

  test('WorldPainter projects runner inside visible iPhone viewport', () {
    final engine = GameEngine(saveData: SaveData());
    engine.startNewRun();
    final painter = WorldPainter(engine);
    const size = Size(393, 852); // iPhone portrait
    final proj = painter.projectPoint(size, size.height * 0.34, 0, 0, 1.6);

    expect(proj.pos.dx, closeTo(size.width * 0.5, 1.0));
    expect(proj.pos.dy, inInclusiveRange(size.height * 0.70, size.height * 0.90));
    expect(proj.scale, greaterThan(0.9));
  });

  testWidgets('CinnamorollRunApp renders menu and starts a run', (tester) async {
    await tester.pumpWidget(const CinnamorollRunApp());
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('HELLO'), findsWidgets);
    expect(find.text('SPRINT'), findsWidgets);
    expect(find.text('RUN!'), findsOneWidget);

    await tester.tap(find.text('RUN!'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('RUN!'), findsNothing);
  });
}
