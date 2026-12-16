import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Opening animation of the shops app: the shop icon turns in on a white
/// tile over deep maroon, a gold ring pulses, light sweeps across it, then
/// the QWK name settles in gold.
class MerchantSplash extends StatefulWidget {
  const MerchantSplash({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<MerchantSplash> createState() => _MerchantSplashState();
}

class _MerchantSplashState extends State<MerchantSplash>
    with SingleTickerProviderStateMixin {
  static const _maroon = Color(0xFF6E1423);
  static const _deep = Color(0xFF1E0509);
  static const _gold = Color(0xFFD9B45A);

  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );

  @override
  void initState() {
    super.initState();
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
    return Scaffold(
      backgroundColor: _deep,
      body: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final turn = _part(t, 0.0, 0.4, Curves.easeOutBack);
          final grow = _part(t, 0.0, 0.45, Curves.elasticOut);
          final ring = _part(t, 0.3, 0.75, Curves.easeOut);
          final shine = _part(t, 0.45, 0.7, Curves.easeInOut);
          final name = _part(t, 0.55, 0.85, Curves.easeOutCubic);
          final line = _part(t, 0.7, 0.92, Curves.easeOutCubic);
          return Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(radius: 1.1, colors: [_maroon, _deep]),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 280,
                  height: 280,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Gold ring that spreads and fades.
                      Container(
                        width: 170 + 110 * ring,
                        height: 170 + 110 * ring,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _gold.withValues(alpha: (1 - ring) * 0.8),
                            width: 3,
                          ),
                        ),
                      ),
                      Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0015)
                          ..rotateY((1 - turn) * math.pi / 2)
                          ..scaleByDouble(
                            0.4 + 0.6 * grow,
                            0.4 + 0.6 * grow,
                            1,
                            1,
                          ),
                        child: Container(
                          width: 180,
                          height: 180,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(40),
                            border: Border.all(color: _gold, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: _gold.withValues(alpha: 0.35),
                                blurRadius: 40,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(37),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Image.asset('assets/splash_shop.png'),
                                ),
                                // Light sweeping across the tile.
                                if (shine > 0 && shine < 1)
                                  FractionalTranslation(
                                    translation: Offset(shine * 2.4 - 1.2, 0),
                                    child: Transform.rotate(
                                      angle: 0.4,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              Colors.white.withValues(alpha: 0),
                                              Colors.white.withValues(
                                                alpha: 0.75,
                                              ),
                                              Colors.white.withValues(alpha: 0),
                                            ],
                                            stops: const [0.35, 0.5, 0.65],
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
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Opacity(
                  opacity: name,
                  child: Transform.translate(
                    offset: Offset(0, 20 * (1 - name)),
                    child: Text(
                      'QWK',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: 64,
                        fontWeight: FontWeight.w800,
                        color: _gold,
                        height: 1,
                        letterSpacing: 4 + 18 * (1 - name),
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 12),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: 160 * line,
                  height: 2,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        _gold.withValues(alpha: 0),
                        _gold,
                        _gold.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
