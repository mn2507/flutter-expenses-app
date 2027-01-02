import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/arrival.dart';
import 'sea_look.dart';
import 'whale.dart';

/// How tall the sea at the top of a tab is. The same in every tab, so that
/// moving between them reads as one sea.
double seaHeightOf(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final height = isShort(context) ? 250.0 : (size.height * 0.4).clamp(300.0, size.width < 600 ? 372.0 : 340.0);
  return (height + MediaQuery.paddingOf(context).top).roundToDouble();
}

double _whaleWidth(Size scene) => (scene.height * 0.26).clamp(66, scene.width < 600 ? 92 : 104);

/// How high the water may stand, as a fraction of the scene, for the whale and
/// its coin to stay clear of [text] pixels of writing above them.
double seaLevelUnder(BuildContext context, double text) {
  final height = seaHeightOf(context);
  final top = MediaQuery.paddingOf(context).top + 54 + MediaQuery.textScalerOf(context).scale(text);
  final whale = _whaleWidth(Size(MediaQuery.sizeOf(context).width, height)) * 0.82;
  return ((height - top - whale) / height).clamp(0.17, 0.44);
}

/// Room for the whale at both ends of the water.
const seaEdge = 58.0;

/// What the sea looks like at one moment: the height of the water from left to
/// right, and where the whale is. Heights are fractions of the scene, measured
/// from its bottom.
class SeaView {
  SeaView({
    required this.front,
    required this.back,
    required this.whaleX,
    this.whaleY = 0.5,
    this.dive = 0,
    this.swell = 3,
  }) : assert(front.length == samples && back.length == samples);

  /// Water at one height all the way across.
  SeaView.flat(
    double level, {
    double? back,
    double whaleX = 0.5,
    double whaleY = 0.5,
    double dive = 0,
    double swell = 3,
  }) : this(
         front: List.filled(samples, level),
         back: List.filled(samples, back ?? level),
         whaleX: whaleX,
         whaleY: whaleY,
         dive: dive,
         swell: swell,
       );

  static const samples = 65;

  final List<double> front;
  final List<double> back;

  /// Across the scene, from 0 to 1.
  final double whaleX;

  /// Down the scene, for a whale that has dived.
  final double whaleY;

  /// 0 with the whale at the surface, 1 with everything under water.
  final double dive;

  /// How high the waves go, in pixels.
  final double swell;

  static SeaView lerp(SeaView a, SeaView b, double t) {
    List<double> mix(List<double> a, List<double> b) => [for (var i = 0; i < samples; i++) a[i] + (b[i] - a[i]) * t];
    return SeaView(
      front: mix(a.front, b.front),
      back: mix(a.back, b.back),
      whaleX: lerpDouble(a.whaleX, b.whaleX, t)!,
      whaleY: lerpDouble(a.whaleY, b.whaleY, t)!,
      dive: lerpDouble(a.dive, b.dive, t)!,
      swell: lerpDouble(a.swell, b.swell, t)!,
    );
  }

  // A screen that is built again with the same figures must not wake the water.
  @override
  bool operator ==(Object other) =>
      other is SeaView &&
      whaleX == other.whaleX &&
      whaleY == other.whaleY &&
      dive == other.dive &&
      swell == other.swell &&
      listEquals(front, other.front) &&
      listEquals(back, other.back);

  @override
  int get hashCode => Object.hash(whaleX, whaleY, dive, swell, Object.hashAll(front), Object.hashAll(back));

  double _furthest(SeaView other) {
    var most = math.max((whaleX - other.whaleX).abs(), (dive - other.dive).abs());
    for (var i = 0; i < samples; i++) {
      most = math.max(most, math.max((front[i] - other.front[i]).abs(), (back[i] - other.back[i]).abs()));
    }
    return most;
  }
}

/// Water heights for a chart: [values] has one height for each step, and
/// [stepAt] says which step lies at a point across the scene. Sharp rises are
/// rounded off, as water would; past the last value it stays level.
List<double> tide(List<double> values, double Function(double x) stepAt) => [
  for (var i = 0; i < SeaView.samples; i++)
    () {
      final at = stepAt(i / (SeaView.samples - 1));
      var sum = 0.0;
      var weight = 0.0;
      for (var d = -4; d <= 4; d++) {
        final step = at.floor() + d;
        final w = math.exp(-math.pow(step - at, 2) / 2.4);
        sum += values[step.clamp(0, values.length - 1)] * w;
        weight += w;
      }
      return sum / weight;
    }(),
];

/// Something that floats: on the surface, or under water at [y].
class SeaFloater {
  const SeaFloater({required this.x, this.y, this.sink = 0, required this.size, required this.child});

  /// Across and down the scene, from 0 to 1.
  final double x;
  final double? y;

  /// How far below the surface its middle lies, in pixels.
  final double sink;
  final double size;
  final Widget child;
}

/// The moving part of the scene. Only the painters listen to it, so a wave
/// never rebuilds a widget.
class _Motion extends ChangeNotifier {
  late SeaView view;
  double phase = 0;

  /// Seconds since the coin was tossed, or null when it rests.
  double? toss;

  /// Which way the whale faces: 1 to the right, -1 to the left.
  double facing = 1;

  /// How far what floats has come up, from 0 to 1.
  double arrival = 0;

  void changed() => notifyListeners();

  double _level(List<double> heights, double x) {
    final at = x.clamp(0.0, 1.0) * (SeaView.samples - 1);
    final i = math.min(at.floor(), SeaView.samples - 2);
    return heights[i] + (heights[i + 1] - heights[i]) * (at - i);
  }

  double frontY(double x, Size size) =>
      size.height * (1 - _level(view.front, x / size.width)) +
      view.swell * (math.sin(x * 0.021 + phase * 1.6) + 0.5 * math.sin(x * 0.043 - phase * 2.1));

  double backY(double x, Size size) =>
      size.height * (1 - _level(view.back, x / size.width)) +
      view.swell * 0.8 * (math.sin(x * 0.017 - phase * 1.1 + 2) + 0.5 * math.sin(x * 0.037 + phase * 1.7));
}

/// The living picture at the top of a tab: the sky at this hour, the water and
/// the whale, with [child] written on top.
///
/// The water moves when there is something to see and then comes to rest, so a
/// screen that is only being read costs no power.
class Sea extends StatefulWidget {
  const Sea({
    super.key,
    required this.view,
    required this.look,
    required this.child,
    this.floaters = const [],
    this.cheer = 0,
    this.onTap,
    this.onScrub,
    this.label,
  });

  final SeaView view;
  final SeaLook look;
  final Widget child;
  final List<SeaFloater> floaters;

  /// The whale tosses its coin whenever this goes up.
  final int cheer;
  final VoidCallback? onTap;

  /// Called with a position from 0 to 1 while a finger is held on the water, and
  /// with null once it lifts. Without holding, a sideways move is a swipe.
  final ValueChanged<double?>? onScrub;

  /// What the picture shows, for screen readers.
  final String? label;

  @override
  State<Sea> createState() => _SeaState();
}

class _SeaState extends State<Sea> with SingleTickerProviderStateMixin {
  // Where the last scene left off. The next tab carries on from there.
  static SeaView? _lastView;
  static double _lastPhase = 0;

  /// The water keeps going this long, and takes [_calm] to come to rest.
  static const _lively = 3.5;
  static const _calm = 2.5;
  static const _tossTime = 0.95;

  final _motion = _Motion();

  /// Keep the sky, and the whole scene while it rests, as a finished picture.
  /// Scrolling it or opening a page over it then costs next to nothing.
  final _sky = SnapshotController(allowSnapshotting: true);
  final _scene = SnapshotController();
  _SkyPainter? _painted;

  late final _ticker = createTicker(_tick);
  Duration _before = Duration.zero;
  double _awake = 0;
  double _hold = 0;
  bool _seen = false;
  bool _current = true;
  bool _scrubbing = false;
  bool _still = false;
  bool _tossWaiting = false;

  @override
  void initState() {
    super.initState();
    _motion.view = _lastView ?? SeaView.flat(widget.view.dive > 0 ? 0.9 : 0.08, whaleX: widget.view.whaleX);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    final seen = TickerMode.valuesOf(context).enabled;
    final current = ModalRoute.isCurrentOf(context) ?? true;
    final opened = seen && !_seen;
    final back = seen && current && !_current;
    _seen = seen;
    _current = current;
    if (back) _hold = 0.3; // The page over this one is still on its way out.
    if (opened) {
      // This tab was just opened: start from what was on screen.
      _motion
        ..view = _lastView ?? _motion.view
        ..phase = _lastPhase;
      if (!back) _motion.arrival = 0;
      _wake();
    } else if (back) {
      _wake();
    }
    if (!current) _ticker.stop();
    _settle();
  }

  @override
  void didUpdateWidget(Sea old) {
    super.didUpdateWidget(old);
    if (widget.cheer > old.cheer) _tossWaiting = true;
    if (widget.view != old.view || _tossWaiting) _wake();
    _settle();
  }

  /// Takes a picture of the scene if nothing in it moves.
  void _settle() {
    _scene
      ..clear()
      ..allowSnapshotting = !_ticker.isActive || _hold > 0;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _motion.dispose();
    _sky.dispose();
    _scene.dispose();
    super.dispose();
  }

  void _wake() {
    _awake = 0;
    if (_still) {
      _motion
        ..view = widget.view
        ..arrival = 1
        ..changed();
      _lastView = widget.view;
      _tossWaiting = false;
      return;
    }
    if (_ticker.isActive || !_current) return;
    _before = Duration.zero;
    _ticker.start();
  }

  void _toss() {
    if (_still || _motion.toss != null) return;
    HapticFeedback.lightImpact();
    _motion.toss = 0;
    _wake();
  }

  void _tick(Duration elapsed) {
    // A long frame, or a pause, must not make the water jump.
    final dt = math.min((elapsed - _before).inMicroseconds / 1e6, 0.05);
    _before = elapsed;
    if (_hold > 0) {
      _hold -= dt;
      return;
    }
    _scene.allowSnapshotting = false;
    _awake += dt;
    final m = _motion;
    final speed = 1 - Curves.easeInOut.transform(((_awake - _lively) / _calm).clamp(0.0, 1.0));
    m.phase += dt * speed;

    final before = m.view.whaleX;
    m.view = SeaView.lerp(m.view, widget.view, 1 - math.exp(-dt * (_scrubbing ? 14 : 4.5)));
    final away = m.view._furthest(widget.view);
    if (away < 0.0005) m.view = widget.view;
    final pace = (m.view.whaleX - before) / math.max(dt, 0.001);
    final face = pace < -0.2 ? -1.0 : 1.0;
    m.facing += (face - m.facing) * (1 - math.exp(-dt * 16));
    m.arrival += (1 - m.arrival) * (1 - math.exp(-dt * 5));

    if (_tossWaiting && away < 0.02) {
      _tossWaiting = false;
      m.toss ??= 0;
    }
    if (m.toss case final t?) m.toss = t + dt > _tossTime ? null : t + dt;

    _lastView = m.view;
    _lastPhase = m.phase;
    m.changed();
    if (speed == 0 && away == 0 || _awake > 20) {
      m
        ..arrival = 1
        ..facing = 1
        ..changed();
      _ticker.stop();
      _settle();
    }
  }

  void _scrub(Offset? at) {
    final width = context.size!.width;
    _scrubbing = at != null;
    widget.onScrub!(at == null ? null : ((at.dx - seaEdge) / (width - seaEdge * 2)).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final colors = context.colors;
    final sky = _SkyPainter(look, MediaQuery.paddingOf(context).top);
    if (_painted?.shouldRepaint(sky) ?? true) _sky.clear();
    _painted = sky;
    final under = widget.view.dive > 0.5;
    final ink = under ? Colors.white : look.ink;
    final height = seaHeightOf(context);
    final scrub = widget.onScrub == null
        ? null
        : (
            start: (LongPressStartDetails d) => _scrub(d.localPosition),
            update: (LongPressMoveUpdateDetails d) => _scrub(d.localPosition),
            end: () => _scrub(null),
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ink == Colors.white ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: SizedBox(
        height: height,
        child: Semantics(
          label: widget.label,
          button: widget.onTap != null,
          onTap: widget.onTap,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (d) {
              final size = context.size!;
              final whale = Offset(_motion.view.whaleX * size.width, _whaleY(_motion, size));
              if ((d.localPosition - whale).distance < 56) return _toss();
              widget.onTap?.call();
            },
            onLongPressStart: scrub?.start,
            onLongPressMoveUpdate: scrub?.update,
            onLongPressEnd: scrub == null ? null : (_) => scrub.end(),
            onLongPressCancel: scrub?.end,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Ends just above the edge, so that no line of water shows below
                  // the page.
                  Positioned.fill(
                    bottom: 2,
                    child: SnapshotWidget(
                      controller: _sky,
                      child: CustomPaint(painter: sky),
                    ),
                  ),
                  Positioned.fill(
                    bottom: 2,
                    child: SnapshotWidget(
                      controller: _scene,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(painter: _WaterPainter(_motion, look, colors.accent, colors.onAccent)),
                          if (widget.floaters.isNotEmpty)
                            ExcludeSemantics(
                              child: Flow(
                                clipBehavior: Clip.none,
                                delegate: _FloatDelegate(_motion, widget.floaters),
                                children: [for (final f in widget.floaters) RepaintBoundary(child: f.child)],
                              ),
                            ),
                          CustomPaint(painter: _SurfacePainter(_motion, look)),
                        ],
                      ),
                    ),
                  ),
                  // The page rises out of the water.
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      height: 26,
                      width: double.infinity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.scheme.surface,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                        ),
                      ),
                    ),
                  ),
                  RepaintBoundary(
                    child: SafeArea(
                      bottom: false,
                      child: IconTheme.merge(
                        data: IconThemeData(color: ink),
                        child: IconButtonTheme(
                          data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: ink)),
                          child: DefaultTextStyle.merge(
                            style: TextStyle(color: ink),
                            child: FadeTransition(opacity: TabArrival.of(context), child: widget.child),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _whaleY(_Motion m, Size size) => lerpDouble(
  m.frontY(m.view.whaleX * size.width, size) + 2,
  m.view.whaleY * size.height + 5 * math.sin(m.phase * 1.3),
  Curves.easeInOut.transform(m.view.dive.clamp(0.0, 1.0)),
)!;

class _SkyPainter extends CustomPainter {
  const _SkyPainter(this.look, this.top);

  final SeaLook look;

  /// Height of the status bar.
  final double top;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: const Alignment(0, 0.5),
          colors: [look.sky.$1, look.sky.$2],
        ).createShader(rect),
    );
    if (look.stars) {
      final random = math.Random(11);
      for (var i = 0; i < (size.width / 9).clamp(40, 120); i++) {
        final at = Offset(random.nextDouble() * size.width, math.pow(random.nextDouble(), 1.4) * size.height * 0.62);
        final paint = Paint()..color = Colors.white.withValues(alpha: 0.2 + random.nextDouble() * 0.6);
        final radius = 0.5 + random.nextDouble() * 0.9;
        // Kept clear of what is written on the sky.
        if (at.dy > top && at.dx < math.max(size.width * 0.6, 420)) continue;
        canvas.drawCircle(at, radius, paint);
      }
    }
    // High up it stands beside the month, clear of what is written further right.
    final high = look.sunAt.dy < 0.5;
    final sun = size.width < 900 && high
        ? Offset(size.width * 0.62, top + 31)
        : Offset(look.sunAt.dx * size.width, look.sunAt.dy * size.height);
    final radius = high ? 17.0 : 34.0;
    if (!look.stars) canvas.drawCircle(sun, radius * 1.6, Paint()..color = look.sun.withValues(alpha: 0.35));
    canvas.drawCircle(sun, radius, Paint()..color = look.sun);
    if (look.stars) {
      // A bite out of the disc makes it a moon.
      canvas.drawCircle(
        sun + const Offset(-8, -5),
        radius * 0.86,
        Paint()..color = Color.lerp(look.sky.$1, look.sky.$2, sun.dy / size.height * 1.3)!,
      );
    }
    if (look.clouds > 0) {
      final paint = Paint()..color = Colors.white.withValues(alpha: look.clouds * 0.75);
      for (final (x, y, w) in [(0.62, 0.36, 74.0), (0.93, 0.47, 56.0), if (size.width > 700) (0.36, 0.42, 84.0)]) {
        final at = Offset(x * size.width, y * size.height);
        RRect puff(double dx, double dy, double width, double height) => RRect.fromRectAndRadius(
          Rect.fromCenter(center: at + Offset(dx, dy), width: width, height: height),
          Radius.circular(height / 2),
        );
        canvas.drawPath(
          Path.combine(
            PathOperation.union,
            Path()..addRRect(puff(0, 0, w, w * 0.22)),
            Path()..addRRect(puff(-w * 0.06, -w * 0.13, w * 0.5, w * 0.26)),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.look.sky != look.sky || old.look.sunAt != look.sunAt || old.look.stars != look.stars;
}

typedef _Wave = double Function(double x, Size size);

/// The line of a wave, or with [floor] the area from it down to there. Only
/// what shows is filled: painting water over water costs time on every frame.
Path _surface(Size size, _Wave y, {_Wave? floor}) {
  const step = 7.0;
  final end = size.width + step;
  final path = Path()..moveTo(0, y(0, size));
  for (var x = step; x < end; x += step) {
    path.lineTo(x, y(x, size));
  }
  if (floor != null) {
    for (var x = (end / step).floor() * step; x >= 0; x -= step) {
      path.lineTo(x, floor(x, size));
    }
    path.close();
  }
  return path;
}

double _bottom(double x, Size size) => size.height;

/// The water with the whale in it.
class _WaterPainter extends CustomPainter {
  _WaterPainter(this.motion, this.look, this.coin, this.onCoin) : super(repaint: motion);

  final _Motion motion;
  final SeaLook look;
  final Color coin;
  final Color onCoin;

  @override
  void paint(Canvas canvas, Size size) {
    final m = motion;
    final rect = Offset.zero & size;
    if (m.view.dive < 0.98) {
      // Down to just below the front wave, which covers the seam.
      canvas.drawPath(
        _surface(size, m.backY, floor: (x, size) => math.max(m.backY(x, size), m.frontY(x, size) + 2)),
        Paint()..color = look.far,
      );
    }
    canvas.drawPath(
      _surface(size, m.frontY, floor: _bottom),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(0, lerpDouble(0, -1, m.view.dive)!),
          end: Alignment.bottomCenter,
          colors: [look.water, look.deep],
        ).createShader(rect),
    );
    // The wave behind stays readable where the water in front is higher.
    if (m.view.dive < 0.98) {
      canvas.drawPath(
        _surface(size, m.backY),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = look.far.withValues(alpha: 0.75 * (1 - m.view.dive)),
      );
    }
    if (m.view.dive > 0.02) _light(canvas, size);

    final x = m.view.whaleX * size.width;
    final slope = (m.frontY(x + 16, size) - m.frontY(x - 16, size)) / 32;
    final toss = m.toss == null ? 0.0 : m.toss! / _SeaState._tossTime;
    final flight = math.sin(toss * math.pi);
    canvas
      ..save()
      ..translate(x, _whaleY(m, size) - flight * 6)
      ..rotate(math.atan(slope) * 0.7 * (1 - m.view.dive) - flight * 0.12)
      ..scale(m.facing.abs() < 0.08 ? 0.08 : m.facing, 1);
    paintWhale(
      canvas,
      width: _whaleWidth(size),
      body: look.whale,
      belly: look.belly,
      water: Color.lerp(look.water, Colors.white, 0.35)!,
      coin: coin,
      onCoin: onCoin,
      flap: math.sin(m.phase * 2.6) * 0.8,
      eye: m.phase % 3.7 > 3.55 ? 0.1 : 1,
      jet: (1 - m.view.dive) * (0.92 + 0.08 * math.sin(m.phase * 4) + flight * 0.5),
      toss: 8 * math.sin(m.phase * 2) + flight * 170,
      spin: toss * math.pi * 4,
    );
    canvas.restore();
  }

  /// Light falling through the surface, and bubbles going up.
  void _light(Canvas canvas, Size size) {
    final strength = ((motion.view.dive - 0.4) / 0.6).clamp(0.0, 1.0);
    for (final (i, (at, width)) in const [(0.12, 46.0), (0.34, 26.0), (0.6, 60.0), (0.85, 30.0)].indexed) {
      final x = at * size.width + 10 * math.sin(motion.phase * 0.5 + i);
      final lean = size.height * 0.34;
      canvas.drawPath(
        Path()
          ..moveTo(x, 0)
          ..lineTo(x + width, 0)
          ..lineTo(x + width * 1.7 - lean, size.height)
          ..lineTo(x - lean, size.height)
          ..close(),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.13 * strength),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(Offset.zero & size),
      );
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.4 * strength);
    for (var i = 0; i < 9; i++) {
      final up = (i * 0.137 + motion.phase * (0.035 + i % 3 * 0.012)) % 1;
      final x = (i * 0.618 + 0.07) % 1 * size.width + 5 * math.sin(motion.phase + i * 2);
      canvas.drawCircle(Offset(x, size.height * (1 - up)), 2.0 + i % 4 * 1.3, paint);
    }
  }

  @override
  bool shouldRepaint(_WaterPainter old) => old.look != look || old.coin != coin;
}

/// The water in front of the whale and of what floats.
class _SurfacePainter extends CustomPainter {
  _SurfacePainter(this.motion, this.look) : super(repaint: motion);

  final _Motion motion;
  final SeaLook look;

  @override
  void paint(Canvas canvas, Size size) {
    final show = 1 - motion.view.dive;
    if (show < 0.02) return;
    // Only as deep as anything floats.
    canvas
      ..drawPath(
        _surface(size, motion.frontY, floor: (x, size) => math.min(motion.frontY(x, size) + 44, size.height)),
        Paint()..color = look.water.withValues(alpha: 0.5 * show),
      )
      ..drawPath(
        _surface(size, motion.frontY),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Colors.white.withValues(alpha: 0.55 * show),
      );
  }

  @override
  bool shouldRepaint(_SurfacePainter old) => old.look != look;
}

/// Moves what floats with the water, without laying it out again.
class _FloatDelegate extends FlowDelegate {
  _FloatDelegate(this.motion, this.floaters) : super(repaint: motion);

  final _Motion motion;
  final List<SeaFloater> floaters;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(floaters[i].size));

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.size;
    for (final (i, f) in floaters.indexed) {
      final x = f.x * size.width;
      // They come up from below the picture.
      final late = (1 - motion.arrival) * (size.height * 0.6 + i * 26);
      final double y;
      var turn = 0.0;
      if (f.y case final down?) {
        y = down * size.height + 5 * math.sin(motion.phase * 1.2 + i * 1.9);
      } else {
        y = motion.frontY(x, size) + f.sink;
        turn = (motion.frontY(x + 14, size) - motion.frontY(x - 14, size)) / 28 * 0.9;
      }
      context.paintChild(
        i,
        transform: Matrix4.translationValues(x, y + late, 0)
          ..rotateZ(turn)
          ..translateByDouble(-f.size / 2, -f.size / 2, 0, 1),
      );
    }
  }

  @override
  bool shouldRelayout(_FloatDelegate old) =>
      !listEquals([for (final f in old.floaters) f.size], [for (final f in floaters) f.size]);

  @override
  bool shouldRepaint(_FloatDelegate old) => true;
}
