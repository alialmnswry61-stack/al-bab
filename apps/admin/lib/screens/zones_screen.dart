import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Delivery areas. The fee for an area is set by its distance from the
/// merchant (see fee bands in Settings).
class ZonesScreen extends StatelessWidget {
  const ZonesScreen({super.key});

  Future<void> _edit(BuildContext context, [Zone? zone]) async {
    final name = TextEditingController(text: zone?.name);
    LatLngPoint? center = zone?.center;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: Text(zone == null ? 'منطقة جديدة' : 'تعديل المنطقة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'اسم المنطقة (مثل: المنصور)',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await Navigator.push<LatLngPoint>(
                    c,
                    MaterialPageRoute(
                      builder: (_) => LocationPickerScreen(
                        initial: center,
                        title: 'مركز المنطقة',
                      ),
                    ),
                  );
                  if (p != null) setState(() => center = p);
                },
                icon: const Icon(Icons.map),
                label: Text(
                  center == null
                      ? 'حدد مركز المنطقة'
                      : 'تم تحديد المركز (تعديل)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (ok != true ||
        name.text.trim().isEmpty ||
        center == null ||
        !context.mounted) {
      return;
    }
    final table = AlBabApi.instance.db.from('zones');
    await runWithFeedback(context, () async {
      final data = {
        'name': name.text.trim(),
        'lat': center!.lat,
        'lng': center!.lng,
        'active': true,
      };
      zone == null
          ? await table.insert(data)
          : await table.update(data).eq('id', zone.id);
    }, success: 'تم الحفظ');
  }

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('مناطق التوصيل')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add),
        label: const Text('إضافة منطقة'),
      ),
      body: StreamBuilder<List<Zone>>(
        stream: api.zones(activeOnly: false),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final zones = snap.data!;
          if (zones.isEmpty) {
            return const Center(
              child: Text('أضف مناطق التوصيل حتى تستطيع المحلات إنشاء طلبات'),
            );
          }
          return ListView(
            children: [
              for (final z in zones)
                ListTile(
                  title: Text(z.name),
                  subtitle: Text(z.active ? 'مفعّلة' : 'معطّلة'),
                  onTap: () => _edit(context, z),
                  trailing: Switch(
                    value: z.active,
                    onChanged: (v) => api.db
                        .from('zones')
                        .update({'active': v})
                        .eq('id', z.id),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
