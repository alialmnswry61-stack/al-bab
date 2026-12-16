import 'package:material_ui/material_ui.dart';

/// Shows the app's opening animation, then fades into [child]. [splash]
/// builds the animation and calls the given callback when it has finished.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.splash, required this.child});
  final Widget Function(VoidCallback onDone) splash;
  final Widget child;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 500),
      child: _done
          ? KeyedSubtree(key: const ValueKey('app'), child: widget.child)
          : KeyedSubtree(
              key: const ValueKey('splash'),
              child: widget.splash(() {
                if (mounted) setState(() => _done = true);
              }),
            ),
    );
  }
}
