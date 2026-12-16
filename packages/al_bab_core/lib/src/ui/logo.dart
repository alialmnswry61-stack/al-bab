import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The official QWK wordmark: heavy italic letters with a purple-to-silver
/// gradient and lime speed stripes. [height] is the height of the letters.
/// Use [onDark] on purple or dark backgrounds.
class QwkWordmark extends StatelessWidget {
  const QwkWordmark({super.key, this.height = 64, this.onDark = false});
  final double height;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final colors = onDark
        ? const [Colors.white, qwkSilver, Color(0xFFB8A6D9)]
        : const [qwkPurple, qwkPurpleLight, Color(0xFF9C9CAA)];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Lime speed stripes in front of the Q.
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final w in [0.55, 0.8, 0.4])
                Container(
                  width: height * w,
                  height: height * 0.075,
                  margin: EdgeInsets.symmetric(vertical: height * 0.045),
                  transform: Matrix4.skewX(-0.35),
                  decoration: BoxDecoration(
                    color: qwkLime,
                    borderRadius: BorderRadius.circular(height),
                  ),
                ),
            ],
          ),
          SizedBox(width: height * 0.08),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ).createShader(r),
            child: Text(
              'QWK',
              style: TextStyle(
                fontSize: height * 1.25,
                height: 1,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                letterSpacing: -height * 0.04,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The QWK logo used inside the apps (login, home, settings). Only the
/// wordmark: the app type is told by the launcher icon, never by text.
class AlBabLogo extends StatelessWidget {
  const AlBabLogo({super.key, this.size = 120, this.showName = true});

  /// Overall height of the logo.
  final double size;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: size,
      child: FittedBox(
        fit: BoxFit.contain,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const QwkWordmark(height: 64),
            const SizedBox(height: 6),
            // Thin lime underline, as on the brand board.
            Container(
              width: 150,
              height: 4,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0x00A3E635), qwkLime, Color(0x00A3E635)],
                ),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
