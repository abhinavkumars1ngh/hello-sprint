import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../game/game_engine.dart';
import '../models/game_models.dart';
import '../rendering/character_painter.dart';
import '../rendering/sprite_assets.dart';
import '../rendering/world_painter.dart';
import '../services/storage_service.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, this.storage});

  final StorageService? storage;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final StorageService _storage;
  late GameEngine _engine;
  late final Ticker _ticker;
  final FocusNode _focusNode = FocusNode();
  static const MethodChannel _runner3DChannel =
      MethodChannel('sanrio_3d_runner/control');

  bool get _useNative3D =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      WidgetsBinding.instance is WidgetsFlutterBinding;

  Duration _lastTick = Duration.zero;
  Offset? _pointerStart;
  bool _swipeConsumed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _storage = widget.storage ?? StorageService();
    _engine = GameEngine(
      saveData: SaveData(),
      onHaptic: _handleHaptic,
      onSaveRequested: _persistSave,
    );
    _ticker = createTicker(_onTick)..start();
    _loadSave();
    unawaited(SpriteAssets.loadAll());
  }

  Future<void> _loadSave() async {
    final loaded = await _storage.load();
    if (!mounted) return;
    setState(() {
      _engine.saveData
        ..highScore = loaded.highScore
        ..bestDistance = loaded.bestDistance
        ..totalTreats = loaded.totalTreats
        ..selectedCharacter = loaded.selectedCharacter
        ..hapticsEnabled = loaded.hapticsEnabled
        ..unlockedCharacters.addAll(loaded.unlockedCharacters);
    });
  }

  void _persistSave() {
    unawaited(_storage.save(_engine.saveData));
  }

  void _handleHaptic(HapticKind kind) {
    if (!_engine.saveData.hapticsEnabled) return;
    switch (kind) {
      case HapticKind.light:
        HapticFeedback.lightImpact();
        break;
      case HapticKind.medium:
        HapticFeedback.mediumImpact();
        break;
      case HapticKind.heavy:
        HapticFeedback.heavyImpact();
        break;
      case HapticKind.selection:
        HapticFeedback.selectionClick();
        break;
    }
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    _engine.update(dt);
    if (_useNative3D) {
      _syncNative3DRunner();
    }
    if (mounted) {
      setState(() {});
    }
  }

  void _syncNative3DRunner() {
    unawaited(
      _runner3DChannel.invokeMethod<void>('updateState', {
        'character': _engine.saveData.selectedCharacter.name,
        'laneX': _engine.playerLaneX,
        'laneTilt': _engine.targetLane - _engine.playerLaneX,
        'jumpY': _engine.jumpY,
        'isSliding': _engine.isSliding,
        'runPhase': _engine.runAnimPhase,
        'trackScroll': _engine.trackScroll,
        'chaserProximity': _engine.chaserProximity,
        'isMenu': _engine.phase == GamePhase.menu,
      }).catchError((_) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (_engine.phase == GamePhase.playing) {
        setState(() => _engine.pause());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // Low-latency flick detection (fires mid-drag, just like Temple Run!)
  void _onPointerDown(PointerDownEvent event) {
    _pointerStart = event.localPosition;
    _swipeConsumed = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_engine.phase != GamePhase.playing || _swipeConsumed || _pointerStart == null) {
      return;
    }
    final delta = event.localPosition - _pointerStart!;
    const threshold = 24.0;
    if (delta.distance < threshold) return;

    _swipeConsumed = true;
    if (delta.dx.abs() > delta.dy.abs()) {
      if (delta.dx < 0) {
        _engine.swipeLeft();
      } else {
        _engine.swipeRight();
      }
    } else {
      if (delta.dy < 0) {
        _engine.swipeUp();
      } else {
        _engine.swipeDown();
      }
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointerStart = null;
    _swipeConsumed = false;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_engine.phase == GamePhase.playing) {
      if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) {
        _engine.swipeLeft();
        return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyD) {
        _engine.swipeRight();
        return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.keyW ||
          key == LogicalKeyboardKey.space) {
        _engine.swipeUp();
        return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.keyS) {
        _engine.swipeDown();
        return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.escape) {
        _engine.pause();
        return KeyEventResult.handled;
      }
    } else if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.enter) {
      _engine.startNewRun();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _openCharacterSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBFE),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0xFFB5E6FF), width: 3),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x334A3B52),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Sanrio Runners',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF4A3B52),
                        ),
                      ),
                      _PillBadge(
                        icon: Icons.bakery_dining_rounded,
                        label: '${_engine.saveData.totalTreats} Treats',
                        color: const Color(0xFFFFE5EE),
                        textColor: const Color(0xFFD63B77),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: SanrioCharacter.all.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.12,
                    ),
                    itemBuilder: (context, index) {
                      final ch = SanrioCharacter.all[index];
                      final unlocked = _engine.saveData.unlockedCharacters.contains(ch.id);
                      final selected = _engine.saveData.selectedCharacter == ch.id;
                      final canAfford = _engine.saveData.totalTreats >= ch.unlockCost;

                      return GestureDetector(
                        onTap: () {
                          final ok = _engine.selectOrUnlockCharacter(ch);
                          if (ok) {
                            setSheetState(() {});
                            setState(() {});
                          }
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFFE7F6FF)
                                : const Color(0xFFFFF6FA),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF56B4F5)
                                  : const Color(0xFFFFCFE2),
                              width: selected ? 3 : 1.6,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SanrioAvatar(characterId: ch.id, size: 58),
                              const SizedBox(height: 4),
                              Text(
                                ch.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: Color(0xFF4A3B52),
                                ),
                              ),
                              const SizedBox(height: 3),
                              if (selected)
                                const Text(
                                  'READY',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF2B8ED6),
                                  ),
                                )
                              else if (unlocked)
                                const Text(
                                  'Tap to select',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF8B7B94),
                                  ),
                                )
                              else
                                Text(
                                  'Unlock: ${ch.unlockCost} 🍥',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: canAfford
                                        ? const Color(0xFF2E9E5B)
                                        : const Color(0xFFD65A7E),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF8CD5FF),
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKeyEvent,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Live 2.5D perspective game canvas
              RepaintBoundary(
                child: CustomPaint(
                  painter: WorldPainter(_engine, native3DActive: _useNative3D),
                  size: Size.infinite,
                ),
              ),

              // Native iOS SceneKit Metal 3D .usdz character overlay
              if (_useNative3D)
                const IgnorePointer(
                  child: UiKitView(
                    viewType: 'sanrio_3d_runner',
                  ),
                ),

              // Phase overlays
              if (_engine.phase == GamePhase.menu) _buildMenuOverlay(),
              if (_engine.phase == GamePhase.playing) _buildPlayingHud(),
              if (_engine.phase == GamePhase.paused) _buildPauseOverlay(),
              if (_engine.phase == GamePhase.gameOver) _buildGameOverOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMenuOverlay() {
    final active = _engine.activeCharacter;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        child: Column(
          children: [
            // Top bar: Treats + Haptics toggle
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _PillBadge(
                  icon: Icons.bakery_dining_rounded,
                  label: '${_engine.saveData.totalTreats}',
                  color: Colors.white.withValues(alpha: 0.92),
                  textColor: const Color(0xFFD63B77),
                ),
                if (_engine.saveData.highScore > 0)
                  _PillBadge(
                    icon: Icons.emoji_events_rounded,
                    label: '${_engine.saveData.highScore}',
                    color: Colors.white.withValues(alpha: 0.92),
                    textColor: const Color(0xFFE69100),
                  ),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.9),
                    foregroundColor: const Color(0xFF4A3B52),
                  ),
                  onPressed: () {
                    setState(() {
                      _engine.saveData.hapticsEnabled = !_engine.saveData.hapticsEnabled;
                    });
                    _persistSave();
                  },
                  icon: Icon(
                    _engine.saveData.hapticsEnabled
                        ? Icons.vibration_rounded
                        : Icons.do_not_disturb_on_rounded,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Dreamy Sanrio Pastel Logo Badge
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xF5FFFFFF),
                    Color(0xF5FFF1F8),
                    Color(0xF5EBF7FF),
                  ],
                ),
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: Colors.white, width: 3.5),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x407EC8F8),
                    blurRadius: 18,
                    spreadRadius: 1,
                    offset: Offset(0, 6),
                  ),
                  BoxShadow(
                    color: Color(0x30FF8BB8),
                    blurRadius: 10,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Icon(Icons.auto_awesome_rounded, color: Color(0xFFFFD147), size: 20),
                      const SizedBox(width: 8),
                      _OutlinedLogoWord(
                        text: 'HELLO',
                        gradientColors: const [Color(0xFF56B4F5), Color(0xFF3A8DDE)],
                        strokeColor: Colors.white,
                        shadowColor: const Color(0x554BA3E3),
                      ),
                      const SizedBox(width: 8),
                      _OutlinedLogoWord(
                        text: 'SPRINT',
                        gradientColors: const [Color(0xFFFF7EB3), Color(0xFFFF4D88)],
                        strokeColor: Colors.white,
                        shadowColor: const Color(0x55FF5E97),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.auto_awesome_rounded, color: Color(0xFFFFD147), size: 20),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 22,
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFB5E6FF),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.favorite_rounded, size: 12, color: Color(0xFFFF8BB8)),
                      const SizedBox(width: 6),
                      const Icon(Icons.star_rounded, size: 15, color: Color(0xFFFFCE45)),
                      const SizedBox(width: 6),
                      const Icon(Icons.favorite_rounded, size: 12, color: Color(0xFF7EC8F8)),
                      const SizedBox(width: 8),
                      Container(
                        width: 22,
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFC5DC),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const Spacer(),

            // Selected character preview badge
            GestureDetector(
              onTap: _openCharacterSheet,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFFFB7D5), width: 2.2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SanrioAvatar(characterId: active.id, size: 52),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          active.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF4A3B52),
                          ),
                        ),
                        Text(
                          active.tagline,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF8B7B94),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.swap_horiz_rounded, color: Color(0xFFFF6B9D)),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Big Play Button
            SizedBox(
              width: double.infinity,
              height: 60,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF6B9D),
                  foregroundColor: Colors.white,
                  elevation: 6,
                  shadowColor: const Color(0x66FF6B9D),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                ),
                onPressed: () => setState(() => _engine.startNewRun()),
                child: const Text(
                  'RUN!',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.2,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Controls hint
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text(
                'Swipe ◄ ► Dodge  •  ▲ Jump  •  ▼ Slide',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF5A4964),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayingHud() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Score & Distance
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFB5E6FF), width: 2),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_engine.score}',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF4A3B52),
                          height: 1.05,
                        ),
                      ),
                      Text(
                        '${_engine.distance.round()}m • ${_engine.currentZone.name}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF6B8BB8),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // Treats + Pause
                _PillBadge(
                  icon: Icons.bakery_dining_rounded,
                  label: '${_engine.runTreats}',
                  color: Colors.white.withValues(alpha: 0.88),
                  textColor: const Color(0xFFD63B77),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.88),
                    foregroundColor: const Color(0xFF4A3B52),
                  ),
                  onPressed: () => setState(() => _engine.pause()),
                  icon: const Icon(Icons.pause_rounded),
                ),
              ],
            ),

            // Active Power-Up pills
            if (_engine.activePowerUps.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _engine.activePowerUps.entries.map((entry) {
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: entry.key.color.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${entry.key.name} ${entry.value.toStringAsFixed(1)}s',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPauseOverlay() {
    return Container(
      color: const Color(0x663B2F4A),
      alignment: Alignment.center,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBFE),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xFFB5E6FF), width: 3),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'PAUSED',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: Color(0xFF4A3B52),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF56B4F5),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
                onPressed: () => setState(() => _engine.resume()),
                child: const Text('RESUME', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF4A3B52),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
                onPressed: () => setState(() => _engine.returnToMenu()),
                child: const Text('MAIN MENU', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGameOverOverlay() {
    return Container(
      color: const Color(0x703B2F4A),
      alignment: Alignment.center,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 26),
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBFE),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: const Color(0xFFFFB7D5), width: 3),
          boxShadow: const [
            BoxShadow(color: Color(0x403B2F4A), blurRadius: 20),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_engine.isNewBest)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFD147),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  '★ NEW HIGH SCORE! ★',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF5C3B00),
                  ),
                ),
              ),
            SanrioAvatar(characterId: _engine.saveData.selectedCharacter, size: 68),
            const SizedBox(height: 6),
            const Text(
              'SWEET RUN!',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: Color(0xFF4A3B52),
              ),
            ),
            if (_engine.gameOverReason.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _engine.gameOverReason,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF8B7B94),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _StatColumn(label: 'SCORE', value: '${_engine.score}'),
                _StatColumn(label: 'DISTANCE', value: '${_engine.distance.round()}m'),
                _StatColumn(label: 'TREATS', value: '+${_engine.runTreats}'),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF6B9D),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                ),
                onPressed: () => setState(() => _engine.startNewRun()),
                child: const Text(
                  'RUN AGAIN',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4A3B52),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    onPressed: _openCharacterSheet,
                    child: const Text('Runners', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4A3B52),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    onPressed: () => setState(() => _engine.returnToMenu()),
                    child: const Text('Menu', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OutlinedLogoWord extends StatelessWidget {
  const _OutlinedLogoWord({
    required this.text,
    required this.gradientColors,
    required this.strokeColor,
    required this.shadowColor,
  });

  final String text;
  final List<Color> gradientColors;
  final Color strokeColor;
  final Color shadowColor;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Crisp white sticker outline + soft pastel drop shadow
        Text(
          text,
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5.5
              ..strokeJoin = StrokeJoin.round
              ..color = strokeColor,
            shadows: [
              Shadow(
                color: shadowColor,
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
        ),
        // Glossy pastel gradient fill
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: gradientColors,
          ).createShader(bounds),
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.icon,
    required this.label,
    required this.color,
    required this.textColor,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x1A4A3B52), blurRadius: 8)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: textColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 14,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: Color(0xFF4A3B52),
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF8B7B94),
          ),
        ),
      ],
    );
  }
}
