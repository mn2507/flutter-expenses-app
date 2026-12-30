import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The colors of the sea and the sky, which follow the time of day. A dark
/// theme always gets the night, with a glow that still tells the hour.
class SeaLook {
  const SeaLook({
    required this.sky,
    required this.far,
    required this.water,
    required this.deep,
    required this.ink,
    required this.whale,
    required this.belly,
    required this.sun,
    required this.sunAt,
    this.stars = false,
    this.clouds = 0,
  });

  /// Top and horizon.
  final (Color, Color) sky;

  /// The wave behind.
  final Color far;

  /// The surface, and what it turns into below.
  final Color water;
  final Color deep;

  /// Text on the sky.
  final Color ink;
  final Color whale;
  final Color belly;
  final Color sun;

  /// Where the sun or moon stands, as fractions of the scene.
  final Offset sunAt;
  final bool stars;

  /// How clearly the clouds show.
  final double clouds;

  bool get isDark => ink == Colors.white;

  static SeaLook now(BuildContext context) => at(DateTime.now(), context.theme.brightness);

  static SeaLook at(DateTime time, Brightness brightness) {
    final hour = time.hour + time.minute / 60;
    final dawn = hour >= 5.5 && hour < 8;
    final day = hour >= 8 && hour < 17;
    final dusk = hour >= 17 && hour < 19.5;
    if (brightness == Brightness.dark || !(dawn || day || dusk)) {
      final glow = dawn || dusk ? const Color(0xFF6B4668) : (day ? const Color(0xFF1F5A74) : const Color(0xFF24406F));
      return SeaLook(
        sky: (const Color(0xFF0B1230), glow),
        far: const Color(0xFF2B6A8E),
        water: const Color(0xFF15678A),
        deep: const Color(0xFF0A2A42),
        ink: Colors.white,
        whale: const Color(0xFF0B1020),
        belly: const Color(0xFFE8F1F7),
        sun: const Color(0xFFF3ECD2),
        sunAt: const Offset(0.8, 0.27),
        stars: true,
      );
    }
    if (dawn || dusk) {
      return SeaLook(
        sky: dawn
            ? (const Color(0xFFBFDDF0), const Color(0xFFFFD9B0))
            : (const Color(0xFFFFB98A), const Color(0xFFFFE2B0)),
        far: const Color(0xFF77B0BE),
        water: const Color(0xFF237E9C),
        deep: const Color(0xFF0F4A66),
        ink: const Color(0xFF15171C),
        whale: const Color(0xFF15171C),
        belly: Colors.white,
        sun: const Color(0xFFFFF4DC),
        sunAt: Offset(dawn ? 0.2 : 0.78, 0.62),
        clouds: 0.5,
      );
    }
    return SeaLook(
      sky: (const Color(0xFFB4E0F3), const Color(0xFFE9F7FA)),
      far: const Color(0xFF86CADC),
      water: const Color(0xFF1C8FB2),
      deep: const Color(0xFF0D5877),
      ink: const Color(0xFF15171C),
      whale: const Color(0xFF15171C),
      belly: Colors.white,
      sun: Colors.white,
      sunAt: Offset(0.3 + (hour - 8) / 9 * 0.5, 0.2 + ((hour - 12.5) / 4.5).abs() * 0.12),
      clouds: 0.9,
    );
  }
}
