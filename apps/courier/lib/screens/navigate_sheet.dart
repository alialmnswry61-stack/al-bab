import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import '../device.dart';

/// Asks which app to drive with (Waze, Darbuna or Google Maps), then opens
/// directions to [target] in it.
Future<void> chooseNavigation(
  BuildContext context,
  LatLngPoint target,
  String label,
) async {
  final app = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'الطريق إلى $label',
              style: Theme.of(c).textTheme.titleMedium,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.navigation, color: Color(0xFF33CCFF)),
            title: const Text('Waze ويز'),
            onTap: () => Navigator.pop(c, 'waze'),
          ),
          ListTile(
            leading: const Icon(Icons.alt_route, color: Colors.deepOrange),
            title: const Text('دربونة'),
            onTap: () => Navigator.pop(c, 'darbuna'),
          ),
          ListTile(
            leading: const Icon(Icons.map, color: Colors.green),
            title: const Text('خرائط Google'),
            onTap: () => Navigator.pop(c, 'google'),
          ),
        ],
      ),
    ),
  );
  if (app == null) return;
  final ok = await Device.navigate(app, target.lat, target.lng);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          app == 'darbuna'
              ? 'فُتح تطبيق دربونة. ابحث عن $label فيه، أو ثبّته من المتجر إن لم يكن مثبتاً.'
              : 'التطبيق غير مثبت. ثبّته من المتجر ثم حاول مرة أخرى.',
        ),
      ),
    );
  }
}
