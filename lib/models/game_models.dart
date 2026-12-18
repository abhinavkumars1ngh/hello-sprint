import 'dart:ui';

enum SanrioCharacterId {
  cinnamoroll,
  pompompurin,
  pochacco,
}

class SanrioCharacter {
  const SanrioCharacter({
    required this.id,
    required this.name,
    required this.tagline,
    required this.unlockCost,
    required this.primaryColor,
    required this.accentColor,
    required this.trailColor,
  });

  final SanrioCharacterId id;
  final String name;
  final String tagline;
  final int unlockCost;
  final Color primaryColor;
  final Color accentColor;
  final Color trailColor;

  static const List<SanrioCharacter> all = [
    SanrioCharacter(
      id: SanrioCharacterId.cinnamoroll,
      name: 'Cinnamoroll',
      tagline: 'Fluffy cloud pup & café star',
      unlockCost: 0,
      primaryColor: Color(0xFFFFFFFF),
      accentColor: Color(0xFF7EC8F8),
      trailColor: Color(0xFFB5E6FF),
    ),
    SanrioCharacter(
      id: SanrioCharacterId.pompompurin,
      name: 'Pompompurin',
      tagline: 'Cozy pudding-loving pup',
      unlockCost: 0,
      primaryColor: Color(0xFFFFE58A),
      accentColor: Color(0xFF8C5327),
      trailColor: Color(0xFFFFF0B8),
    ),
    SanrioCharacter(
      id: SanrioCharacterId.pochacco,
      name: 'Pochacco',
      tagline: 'Sporty banana-ice-cream pup',
      unlockCost: 0,
      primaryColor: Color(0xFFFFFFFF),
      accentColor: Color(0xFF2B2D42),
      trailColor: Color(0xFFFF9B85),
    ),
  ];

  static SanrioCharacter byId(SanrioCharacterId id) {
    return all.firstWhere((c) => c.id == id, orElse: () => all.first);
  }
}

enum FoodType {
  cinnamonRoll(name: 'Cinnamon Roll', treats: 1, points: 15),
  macaron(name: 'Macaron', treats: 1, points: 12),
  strawberryCake(name: 'Shortcake', treats: 2, points: 25),
  milkTea(name: 'Milk Tea', treats: 2, points: 22),
  pudding(name: 'Purin Pudding', treats: 3, points: 35),
  goldenCrown(name: 'Golden Roll', treats: 5, points: 100);

  const FoodType({
    required this.name,
    required this.treats,
    required this.points,
  });

  final String name;
  final int treats;
  final int points;
}

enum ObstacleType {
  lowFence, // Jump over (macaron wafer fence)
  highArch, // Slide under (frosting ribbon arch)
  tallBlocker, // Dodge left/right (giant teacup / cake tower)
  gap, // Jump across broken cloud plank
}

enum PowerUpType {
  magnet(name: 'Treat Magnet', duration: 8.0, color: Color(0xFFFF6B9D)),
  shield(name: 'Cloud Shield', duration: 15.0, color: Color(0xFF69C9FF)),
  dash(name: 'Cinnamon Dash', duration: 4.5, color: Color(0xFFFFC145)),
  doubleTreats(name: '2x Sweet', duration: 10.0, color: Color(0xFFB388FF));

  const PowerUpType({
    required this.name,
    required this.duration,
    required this.color,
  });

  final String name;
  final double duration;
  final Color color;
}

enum ThemeZone {
  cloudBakery(
    name: 'Cloud Café',
    skyTop: Color(0xFF8CD5FF),
    skyBottom: Color(0xFFFFEBF5),
    roadLight: Color(0xFFFFF8EE),
    roadDark: Color(0xFFFFEBD6),
    edgeColor: Color(0xFF89CFF0),
    groundColor: Color(0xFFDFF4FF),
  ),
  strawberryGarden(
    name: 'Berry Meadow',
    skyTop: Color(0xFFFFB7D5),
    skyBottom: Color(0xFFFFF2DF),
    roadLight: Color(0xFFFFF5F8),
    roadDark: Color(0xFFFFE0EA),
    edgeColor: Color(0xFFFF7AA8),
    groundColor: Color(0xFFFFE5EE),
  ),
  starlightCafe(
    name: 'Starlight Plaza',
    skyTop: Color(0xFF5A529B),
    skyBottom: Color(0xFFE6B7FF),
    roadLight: Color(0xFFF6F0FF),
    roadDark: Color(0xFFE7DAFF),
    edgeColor: Color(0xFFA98BFF),
    groundColor: Color(0xFF8D7FC7),
  ),
  puddingBridge(
    name: 'Purin Terrace',
    skyTop: Color(0xFF9EE4FF),
    skyBottom: Color(0xFFFFF3C7),
    roadLight: Color(0xFFFFFCEB),
    roadDark: Color(0xFFFFF0BF),
    edgeColor: Color(0xFFF5B642),
    groundColor: Color(0xFFFFF5D1),
  );

  const ThemeZone({
    required this.name,
    required this.skyTop,
    required this.skyBottom,
    required this.roadLight,
    required this.roadDark,
    required this.edgeColor,
    required this.groundColor,
  });

  final String name;
  final Color skyTop;
  final Color skyBottom;
  final Color roadLight;
  final Color roadDark;
  final Color edgeColor;
  final Color groundColor;
}

enum EntityKind { food, obstacle, powerUp }

class TrackEntity {
  TrackEntity({
    required this.kind,
    required this.lane,
    required this.z,
    this.yOffset = 0.0,
    this.foodType,
    this.obstacleType,
    this.powerUpType,
    this.collected = false,
    this.hit = false,
    this.variant = 0,
  });

  final EntityKind kind;
  double lane; // -1.0 (left), 0.0 (center), 1.0 (right)
  double z; // distance ahead of player in world units
  double yOffset; // vertical offset (for arc foods)
  final FoodType? foodType;
  final ObstacleType? obstacleType;
  final PowerUpType? powerUpType;
  bool collected;
  bool hit;
  final int variant;
}

enum TurnDirection { left, right }

class TurnEvent {
  TurnEvent({
    required this.z,
    required this.direction,
    this.completed = false,
  });

  double z;
  final TurnDirection direction;
  bool completed;
}

class Particle {
  Particle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.size,
    required this.color,
    required this.life,
  }) : maxLife = life;

  double x;
  double y;
  double vx;
  double vy;
  double size;
  final Color color;
  double life;
  final double maxLife;
}

class FloatingText {
  FloatingText({
    required this.text,
    required this.x,
    required this.y,
    required this.color,
    this.life = 0.85,
  }) : maxLife = life;

  final String text;
  double x;
  double y;
  final Color color;
  double life;
  final double maxLife;
}

class SaveData {
  SaveData({
    this.highScore = 0,
    this.bestDistance = 0,
    this.totalTreats = 0,
    this.selectedCharacter = SanrioCharacterId.cinnamoroll,
    Set<SanrioCharacterId>? unlockedCharacters,
    this.hapticsEnabled = true,
  }) : unlockedCharacters = unlockedCharacters ??
            {
              SanrioCharacterId.cinnamoroll,
              SanrioCharacterId.pompompurin,
              SanrioCharacterId.pochacco,
            };

  int highScore;
  int bestDistance;
  int totalTreats;
  SanrioCharacterId selectedCharacter;
  final Set<SanrioCharacterId> unlockedCharacters;
  bool hapticsEnabled;

  Map<String, dynamic> toJson() => {
        'highScore': highScore,
        'bestDistance': bestDistance,
        'totalTreats': totalTreats,
        'selectedCharacter': selectedCharacter.name,
        'unlockedCharacters': unlockedCharacters.map((e) => e.name).toList(),
        'hapticsEnabled': hapticsEnabled,
      };

  factory SaveData.fromJson(Map<String, dynamic> json) {
    final unlocked = <SanrioCharacterId>{
      SanrioCharacterId.cinnamoroll,
      SanrioCharacterId.pompompurin,
      SanrioCharacterId.pochacco,
    };
    final rawList = json['unlockedCharacters'];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is String) {
          for (final id in SanrioCharacterId.values) {
            if (id.name == item) unlocked.add(id);
          }
        }
      }
    }

    var selected = SanrioCharacterId.cinnamoroll;
    final rawSelected = json['selectedCharacter'];
    if (rawSelected is String) {
      for (final id in SanrioCharacterId.values) {
        if (id.name == rawSelected && unlocked.contains(id)) {
          selected = id;
        }
      }
    }

    return SaveData(
      highScore: (json['highScore'] as num?)?.toInt() ?? 0,
      bestDistance: (json['bestDistance'] as num?)?.toInt() ?? 0,
      totalTreats: (json['totalTreats'] as num?)?.toInt() ?? 0,
      selectedCharacter: selected,
      unlockedCharacters: unlocked,
      hapticsEnabled: (json['hapticsEnabled'] as bool?) ?? true,
    );
  }
}
