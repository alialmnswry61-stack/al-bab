import 'package:material_ui/material_ui.dart';

/// The QWK logo of the running app (each app ships its own
/// `assets/logo.png`). [size] is the logo's height. Falls back to a drawn
/// logo if the asset is missing.
class AlBabLogo extends StatelessWidget {
  const AlBabLogo({super.key, this.size = 120, this.showName = true});
  final double size;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/logo.png',
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (context, _, _) => _drawn(context),
    );
  }

  Widget _drawn(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size * 1.1,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ClipPath(
                clipper: _ArchClipper(),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [scheme.primary, scheme.tertiary],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: size * 0.18,
                child: Icon(
                  Icons.delivery_dining,
                  size: size * 0.62,
                  color: scheme.onPrimary,
                ),
              ),
              Positioned(
                bottom: size * 0.1,
                child: Container(
                  width: size * 0.5,
                  height: size * 0.04,
                  decoration: BoxDecoration(
                    color: scheme.onPrimary.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (showName) ...[
          SizedBox(height: size * 0.08),
          Text(
            'QWK',
            style: TextStyle(
              fontSize: size * 0.3,
              fontWeight: FontWeight.w900,
              color: scheme.primary,
              height: 1,
            ),
          ),
        ],
      ],
    );
  }
}

class _ArchClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) {
    final r = s.width / 2;
    return Path()
      ..moveTo(0, s.height)
      ..lineTo(0, r)
      ..arcToPoint(Offset(s.width, r), radius: Radius.circular(r))
      ..lineTo(s.width, s.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
