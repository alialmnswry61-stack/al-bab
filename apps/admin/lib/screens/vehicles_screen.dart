import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Vehicle types: commission per trip, smallest top-up, trip prices by
/// distance (street rates), shop orders, and the hidden passenger switch.
class VehiclesScreen extends StatelessWidget {
  const VehiclesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('العجلات والأسعار')),
      body: StreamBuilder<List<VehicleType>>(
        stream: api.vehicleTypes(activeOnly: false),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              StreamBuilder<AppSettings>(
                stream: api.settings(),
                builder: (context, s) => Card(
                  child: SwitchListTile(
                    secondary: const Icon(Icons.groups),
                    title: const Text('نقل الركاب'),
                    subtitle: const Text(
                      'مخفي حالياً. عند تشغيله يظهر للزبون خيار "ركاب" مع '
                      'العجلات التي تنقل ركاباً (السيارة).',
                    ),
                    value: s.data?.passengersEnabled ?? false,
                    onChanged: s.data == null
                        ? null
                        : (v) => runWithFeedback(
                            context,
                            () => api.rpc('update_settings', {
                              'p': {'passengers_enabled': v},
                            }),
                            success: v
                                ? 'تم تشغيل نقل الركاب'
                                : 'تم إيقاف نقل الركاب',
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              for (final v in snap.data!)
                _VehicleForm(
                  key: ValueKey(
                    Object.hashAll([
                      v.code,
                      v.commission,
                      v.minTopUp,
                      v.dispatchKm,
                      v.active,
                      v.takesShopOrders,
                      v.carriesPassengers,
                      for (final b in v.feeBands) ...[b.maxKm, b.fee],
                    ]),
                  ),
                  vehicle: v,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _VehicleForm extends StatefulWidget {
  const _VehicleForm({super.key, required this.vehicle});
  final VehicleType vehicle;

  @override
  State<_VehicleForm> createState() => _VehicleFormState();
}

class _VehicleFormState extends State<_VehicleForm> {
  late final v = widget.vehicle;
  late final _commission = _c(v.commission);
  late final _minTopUp = _c(v.minTopUp);
  late final _searchKm = TextEditingController(
    text: v.dispatchKm == null ? '' : _c(v.dispatchKm!).text,
  );
  late bool _active = v.active;
  late bool _shop = v.takesShopOrders;
  late bool _passengers = v.carriesPassengers;
  late final _bands = [for (final b in v.feeBands) (_c(b.maxKm), _c(b.fee))];

  static TextEditingController _c(num x) =>
      TextEditingController(text: x == x.toInt() ? '${x.toInt()}' : '$x');

  Future<void> _save() => runWithFeedback(
    context,
    () => AlBabApi.instance.rpc('update_vehicle_type', {
      'p_code': v.code,
      'p': {
        'commission': int.tryParse(_commission.text.trim()) ?? -1,
        'min_top_up': int.tryParse(_minTopUp.text.trim()) ?? -1,
        'dispatch_km': double.tryParse(_searchKm.text.trim()) ?? 0,
        'active': _active,
        'takes_shop_orders': _shop,
        'carries_passengers': _passengers,
        'fee_bands': [
          for (final b in _bands)
            if (b.$1.text.trim().isNotEmpty && b.$2.text.trim().isNotEmpty)
              {
                'max_km': double.tryParse(b.$1.text.trim()) ?? 0,
                'fee': int.tryParse(b.$2.text.trim()) ?? 0,
              },
        ],
      },
    }),
    success: 'تم حفظ ${v.name}',
  );

  Widget _num(TextEditingController c, String label) => Expanded(
    child: TextField(
      controller: c,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label, isDense: true),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: ExpansionTile(
        leading: Text(
          vehicleEmoji[v.code] ?? '🚘',
          style: const TextStyle(fontSize: 30),
        ),
        title: Text(
          v.name,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        subtitle: Text(
          'العمولة ${formatIqd(v.commission)} • أقل تعبئة ${formatIqd(v.minTopUp)}'
          '${v.active ? '' : ' • مخفية'}',
        ),
        childrenPadding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              _num(_commission, 'العمولة لكل رحلة (دينار)'),
              const SizedBox(width: 12),
              _num(_minTopUp, 'أقل تعبئة (دينار)'),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _num(
                _searchKm,
                'مسافة البحث عن مندوب للطلب الشخصي (كم، فارغ = العام)',
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('ظاهرة للمناديب والزبائن'),
            value: _active,
            onChanged: (x) => setState(() => _active = x),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('تستلم طلبات المحلات أيضاً'),
            value: _shop,
            onChanged: (x) => setState(() => _shop = x),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('تنقل ركاباً (عند تشغيل نقل الركاب)'),
            value: _passengers,
            onChanged: (x) => setState(() => _passengers = x),
          ),
          const SizedBox(height: 8),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'أسعار الرحلة الشخصية حسب المسافة بين الاستلام والتوصيل:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          for (final b in _bands)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  _num(b.$1, 'حتى (كم)'),
                  const SizedBox(width: 12),
                  _num(b.$2, 'السعر (دينار)'),
                  IconButton(
                    onPressed: () => setState(() => _bands.remove(b)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(
                () => _bands.add((
                  TextEditingController(),
                  TextEditingController(),
                )),
              ),
              icon: const Icon(Icons.add),
              label: const Text('إضافة مسافة'),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _save, child: Text('حفظ ${v.name}')),
        ],
      ),
    );
  }
}
