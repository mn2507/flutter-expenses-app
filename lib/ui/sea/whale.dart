import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'sea_look.dart';

// The whale of the app icon, drawn in its 512-square. It faces left there and
// is mirrored here, so that it swims with time. Each path is a start point and
// then curves of three points.
const _body = <double>[
  64, 318, 64, 240, 124, 200, 204, 200, 288, 200, 326, 268, 372, 268, 392, 268, 400, 254, 398, 236, //
  370, 234, 348, 214, 346, 182, 375, 179, 398, 191, 409, 212, 420, 191, 443, 177, 472, 180, //
  472, 214, 451, 235, 425, 238, 434, 334, 372, 414, 246, 414, 221, 414, 197, 414, 172, 414, 108, 414, 64, 374, 64, 318,
];
const _belly = <double>[
  70, 346, 118, 366, 178, 362, 224, 336, 250, 322, 280, 336, 280, 362, 280, 392, 252, 414, 214, 414, //
  200, 414, 186, 414, 172, 414, 120, 414, 80, 388, 70, 346,
];
const _mouth = <double>[128, 384, 164, 392, 204, 384, 238, 366];
const _jets = [
  <double>[218, 182, 218, 148, 192, 132, 160, 142],
  <double>[218, 182, 218, 148, 244, 132, 276, 142],
];
const _coinRadius = 50.0;

/// The whale's width in the 512-square.
const whaleSpan = 416.0;

/// Paints the whale with the middle of its waterline at the canvas origin.
///
/// [flap] from -1 to 1 bends the tail, [eye] from 0 to 1 opens the eye, [jet]
/// is how high the water spouts and [toss] how far the coin has flown up.
void paintWhale(
  Canvas canvas, {
  required double width,
  required Color body,
  required Color belly,
  required Color water,
  required Color coin,
  required Color onCoin,
  double flap = 0,
  double eye = 1,
  double jet = 1,
  double toss = 0,
  double spin = 0,
}) {
  Offset at(double x, double y) {
    final back = math.max(0.0, x - 250) / 220;
    return Offset(270 - x, y - 338 + flap * 34 * back * back);
  }

  Path trace(List<double> p) {
    final start = at(p[0], p[1]);
    final path = Path()..moveTo(start.dx, start.dy);
    for (var i = 2; i < p.length; i += 6) {
      final a = at(p[i], p[i + 1]);
      final b = at(p[i + 2], p[i + 3]);
      final c = at(p[i + 4], p[i + 5]);
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
    }
    return path;
  }

  canvas
    ..save()
    ..scale(width / whaleSpan);

  if (jet > 0.02) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 24
      ..strokeCap = StrokeCap.round
      ..color = water;
    final top = at(218, 182);
    canvas
      ..save()
      ..translate(top.dx, top.dy)
      ..scale(0.6 + 0.4 * jet, jet)
      ..translate(-top.dx, -top.dy);
    for (final j in _jets) {
      canvas.drawPath(trace(j), paint);
    }
    canvas
      ..restore()
      ..save()
      ..translate(top.dx, top.dy - 40 * jet - 54 - toss)
      ..scale(math.cos(spin).abs().clamp(0.12, 1), 1)
      ..drawCircle(Offset.zero, _coinRadius, Paint()..color = coin)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: _coinRadius * 0.3, height: _coinRadius * 0.96),
          const Radius.circular(_coinRadius * 0.15),
        ),
        Paint()..color = onCoin,
      )
      ..restore();
  }

  canvas
    ..drawPath(trace(_body), Paint()..color = body)
    ..drawPath(trace(_belly), Paint()..color = belly)
    ..drawPath(
      trace(_mouth),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = body,
    )
    ..drawOval(
      Rect.fromCenter(center: at(136, 296), width: 30, height: 30 * eye.clamp(0.12, 1)),
      Paint()..color = belly,
    )
    ..restore();
}

/// The whale at rest, for places where nothing else is needed.
class Whale extends StatelessWidget {
  const Whale({super.key, this.width = 120, this.water = const Color(0xFF1C8FB2), this.color, this.belly});

  final double width;
  final Color water;
  final Color? color;
  final Color? belly;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, width * 0.92),
    painter: _WhalePainter(
      color ?? const Color(0xFF15171C),
      belly ?? Colors.white,
      water,
      Theme.of(context).floatingActionButtonTheme.backgroundColor!,
      Theme.of(context).floatingActionButtonTheme.foregroundColor!,
    ),
  );
}

class _WhalePainter extends CustomPainter {
  const _WhalePainter(this.body, this.belly, this.water, this.coin, this.onCoin);

  final Color body;
  final Color belly;
  final Color water;
  final Color coin;
  final Color onCoin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(size.width / 2, size.width * 0.74);
    paintWhale(canvas, width: size.width, body: body, belly: belly, water: water, coin: coin, onCoin: onCoin);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WhalePainter old) =>
      old.body != body || old.belly != belly || old.water != water || old.coin != coin;
}

/// The whale seen through a round window, with [icon] saying what the page is
/// about. For pages that have nothing to show yet.
class Porthole extends StatelessWidget {
  const Porthole(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final look = SeaLook.now(context);
    final colors = context.colors;
    return SizedBox.square(
      dimension: 132,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipOval(child: CustomPaint(painter: _PortholePainter(look, colors.accent, colors.onAccent))),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.accent,
                shape: BoxShape.circle,
                border: Border.all(color: context.scheme.surface, width: 3),
              ),
              child: Icon(icon, size: 21, color: colors.onAccent),
            ),
          ),
        ],
      ),
    );
  }
}

class _PortholePainter extends CustomPainter {
  const _PortholePainter(this.look, this.coin, this.onCoin);

  final SeaLook look;
  final Color coin;
  final Color onCoin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = look.sky.$2);
    Path wave(double y, double phase) {
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += 4) {
        path.lineTo(x, y + 3 * math.sin(x * 0.06 + phase));
      }
      return path
        ..lineTo(size.width, size.height)
        ..close();
    }

    canvas
      ..drawPath(wave(size.height * 0.62, 1), Paint()..color = look.far)
      ..drawPath(wave(size.height * 0.7, 3), Paint()..color = look.water)
      ..save()
      ..translate(size.width * 0.48, size.height * 0.7);
    paintWhale(
      canvas,
      width: 78,
      body: look.whale,
      belly: look.belly,
      water: Color.lerp(look.water, Colors.white, 0.35)!,
      coin: coin,
      onCoin: onCoin,
    );
    canvas
      ..restore()
      ..drawPath(wave(size.height * 0.72, 3), Paint()..color = look.water.withValues(alpha: 0.5));
  }

  @override
  bool shouldRepaint(_PortholePainter old) => old.look.water != look.water || old.coin != coin;
}
