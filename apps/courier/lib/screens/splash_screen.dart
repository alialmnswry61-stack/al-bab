import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../device.dart';

/// Opening animation of the courier app: the QWK motorbike rides in with an
/// engine sound, revs, and the QWK logo springs up under it.
class CourierSplash extends StatefulWidget {
  const CourierSplash({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<CourierSplash> createState() => _CourierSplashState();
}

class _CourierSplashState extends State<CourierSplash>
    with SingleTickerProviderStateMixin {
  static const _green = Color(0xFF1DB07A);
  static const _orange = Color(0xFFF26B1D);

  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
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

  double _part(
    double t,
    double from,
    double to, [
    Curve curve = Curves.linear,
  ]) => curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: Colors.white,
      body: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          // Ride in from the left, stop in the middle.
          final ride = _part(t, 0.0, 0.42, Curves.easeOutCubic);
          final x = (ride - 1) * (width * 0.5 + 260) - 48; // -48: keeps the bike, not the speed lines, centred
          // Engine bobbing while riding, a short rev shake after stopping.
          final bob = math.sin(t * 90) * 3 * (1 - ride);
          final rev = _part(t, 0.42, 0.6);
          final shake = rev > 0 && rev < 1 ? math.sin(rev * 40) * 0.035 : 0.0;
          final lines = 1 - _part(t, 0.35, 0.55);
          final logo = _part(t, 0.5, 0.78, Curves.elasticOut);
          final logoFade = _part(t, 0.5, 0.62);
          final bar = _part(t, 0.62, 0.85, Curves.easeOutCubic);
          return Stack(
            alignment: Alignment.center,
            fit: StackFit.expand,
            children: [
              // Soft green glow growing behind the bike.
              Center(
                child: Container(
                  width: 320 * (0.6 + 0.4 * ride),
                  height: 320 * (0.6 + 0.4 * ride),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        _green.withValues(alpha: 0.18 * ride),
                        _green.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.translate(
                    offset: Offset(x, bob),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.ltr,
                      children: [
                        // Speed lines behind the bike.
                        Opacity(
                          opacity: lines,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (final (w, c) in [
                                (60.0, _orange),
                                (90.0, _green),
                                (50.0, _orange),
                              ])
                                Container(
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 7,
                                  ),
                                  width: w,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: c,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Transform.rotate(
                          angle: shake,
                          alignment: Alignment.bottomCenter,
                          child: Image.asset(
                            'assets/splash_bike.png',
                            width: 220,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                  Opacity(
                    opacity: logoFade,
                    child: Transform.scale(
                      scale: 0.5 + 0.5 * logo,
                      child: const Text(
                        'QWK',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 76,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          color: _green,
                          height: 1,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: 150 * bar,
                    height: 7,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_orange, _green]),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
