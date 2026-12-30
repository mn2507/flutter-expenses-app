import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A round tank that fills up to [value], for something being saved for. The
/// water sloshes while it rises and then lies still.
class Tank extends StatelessWidget {
  const Tank({super.key, required this.value, required this.color, required this.icon, this.size = 68});

  /// From 0 to 1.
  final double value;
  final Color color;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? value : 0, end: value.clamp(0, 1)),
    duration: const Duration(milliseconds: 1600),
    curve: Curves.easeOutCubic,
    child: Center(
      child: Icon(icon, size: size * 0.42, color: inkOn(color)),
    ),
    builder: (context, level, full) => SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.18)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Icon(icon, size: size * 0.42, color: color),
            ClipOval(
              child: ClipPath(
                clipper: _LevelClipper(level, (value - level) * 14),
                child: ColoredBox(color: color, child: full),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LevelClipper extends CustomClipper<Path> {
  const _LevelClipper(this.level, this.phase);

  final double level;
  final double phase;

  @override
  Path getClip(Size size) {
    // A full tank has no surface left to see, and an empty one no water.
    final swell = size.height * 0.035 * (level * (1 - level) * 4).clamp(0, 1);
    final y = size.height * (1 - level);
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width; x += 3) {
      path.lineTo(x, y + swell * math.sin(x / size.width * math.pi * 2.4 + phase + 0.8));
    }
    return path
      ..lineTo(size.width, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_LevelClipper old) => old.level != level;
}
