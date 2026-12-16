import 'dart:math' as math;

import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import '../device.dart';

/// Opening animation of the courier app, in the QWK identity (Royal Purple +
/// Electric Lime). The motorbike rides slowly up the road toward the
/// viewer with its engine sound, gives a small welcoming nod when it
/// arrives, and "أهلاً بك" with the QWK wordmark appears under it.
class CourierSplash extends StatefulWidget {
  const CourierSplash({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<CourierSplash> createState() => _CourierSplashState();
}

class _CourierSplashState extends State<CourierSplash>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6500),
  );

  @override
  void initState() {
    super.initState();
    Device.engineSound();
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static double _part(
    double t,
    double from,
    double to, [
    Curve curve = Curves.linear,
  ]) => curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: qwkPurple,
      body: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          final horizon = h * 0.30;
          final bikeWidth = math.min(w * 0.62, 260.0);
          return AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              // Slow approach from the far end of the road to the viewer.
              final near = _part(t, 0.03, 0.76, Curves.easeInOutSine);
              final scale = 0.08 + 0.92 * near;
              final bikeCenterY = horizon + (h * 0.43 - horizon) * near;
              // Gentle engine bob while riding, calm once it has arrived.
              final bob = math.sin(t * 70) * 2.2 * (1 - near * 0.8);
              // Welcoming nod: tilts forward and back once on arrival.
              final nod = math.sin(_part(t, 0.76, 0.88) * math.pi) * -0.07;
              final glow = _part(t, 0.1, 0.7);
              final hello = _part(t, 0.72, 0.84, Curves.easeOut);
              final mark = _part(t, 0.78, 0.92, Curves.easeOutBack);
              final markFade = _part(t, 0.78, 0.86);
              // The road scrolls toward the viewer, slowing as the bike stops.
              final roadPhase = 2.6 * _part(t, 0.0, 0.80, Curves.easeOutQuad);
              final fadeIn = _part(t, 0.0, 0.08);
              return Opacity(
                opacity: fadeIn,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _RoadPainter(horizon: horizon, phase: roadPhase),
                    ),
                    // Lime headlight glow that grows as the bike comes near.
                    Positioned(
                      left: w / 2 - 170 * scale,
                      top: bikeCenterY - 150 * scale,
                      width: 340 * scale,
                      height: 300 * scale,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              qwkLime.withValues(alpha: 0.30 * glow),
                              qwkLime.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: bikeCenterY - bikeWidth * 0.36 * scale + bob,
                      child: Center(
                        child: Transform.rotate(
                          angle: nod,
                          alignment: Alignment.bottomCenter,
                          child: Image.asset(
                            'assets/splash_bike.png',
                            width: bikeWidth * scale,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 24,
                      right: 24,
                      top: h * 0.43 + bikeWidth * 0.42,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: hello,
                            child: Transform.translate(
                              offset: Offset(0, 14 * (1 - hello)),
                              child: const Text(
                                'أهلاً بك',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Opacity(
                            opacity: markFade,
                            child: Transform.scale(
                              scale: 0.6 + 0.4 * mark,
                              child: const QwkWordmark(
                                height: 46,
                                onDark: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// A night road in perspective, with lime lane dashes flowing toward the
/// viewer. [phase] grows with time (one unit = one dash spacing).
class _RoadPainter extends CustomPainter {
  _RoadPainter({required this.horizon, required this.phase});
  final double horizon;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    // Sky: deep purple fading to royal purple at the horizon.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1C0333), qwkPurple, Color(0xFF250444)],
          stops: [0, 0.32, 1],
        ).createShader(Offset.zero & size),
    );
    // Road surface.
    final road = Path()
      ..moveTo(cx - 6, horizon)
      ..lineTo(cx + 6, horizon)
      ..lineTo(cx + w * 0.75, h)
      ..lineTo(cx - w * 0.75, h)
      ..close();
    canvas.drawPath(
      road,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF4C1D95).withValues(alpha: 0.5),
            const Color(0xFF160226),
          ],
        ).createShader(Rect.fromLTRB(0, horizon, w, h)),
    );
    // Road edges.
    final edge = Paint()
      ..color = qwkPurpleLight.withValues(alpha: 0.8)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(cx - 6, horizon), Offset(cx - w * 0.75, h), edge);
    canvas.drawLine(Offset(cx + 6, horizon), Offset(cx + w * 0.75, h), edge);
    // Lane dashes: depth p in [0,1), y grows with p² for perspective.
    const n = 7;
    final dash = Paint()..color = qwkLime;
    for (var i = 0; i < n; i++) {
      final p = ((i + phase) / n) % 1.0;
      final p2 = ((i + phase + 0.45) / n) % 1.0;
      if (p2 < p) continue; // dash wraps around the far end
      final y1 = horizon + (h - horizon) * p * p;
      final y2 = horizon + (h - horizon) * p2 * p2;
      final half1 = 1 + 7 * p;
      final half2 = 1 + 7 * p2;
      canvas.drawPath(
        Path()
          ..moveTo(cx - half1, y1)
          ..lineTo(cx + half1, y1)
          ..lineTo(cx + half2, y2)
          ..lineTo(cx - half2, y2)
          ..close(),
        dash..color = qwkLime.withValues(alpha: 0.35 + 0.6 * p),
      );
    }
  }

  @override
  bool shouldRepaint(_RoadPainter old) =>
      old.phase != phase || old.horizon != horizon;
}
