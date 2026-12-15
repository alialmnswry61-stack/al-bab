import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Everything about one shop: details, location, status and its orders.
class MerchantDetailScreen extends StatelessWidget {
  const MerchantDetailScreen({super.key, required this.id});
  final String id;

  static void open(BuildContext context, String id) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => MerchantDetailScreen(id: id)),
  );

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return StreamBuilder<Merchant?>(
      stream: api.merchant(id),
      builder: (context, snap) {
        final m = snap.data;
        if (m == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        Future<void> set(String status) => runWithFeedback(
          context,
          () => api.rpc('set_account_status', {
            'p_kind': 'merchant',
            'p_id': m.id,
            'p_status': status,
          }),
          success: 'تم',
        );
        return Scaffold(
          appBar: AppBar(title: Text(m.name)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (m.photoPath != null) StorageImage(m.photoPath, height: 180),
              ListTile(
                leading: const Icon(Icons.store),
                title: Text('${m.name} (${m.categoryLabel})'),
                subtitle: Text(accountStatusLabel(m.status)),
              ),
              ListTile(
                leading: const Icon(Icons.phone),
                title: Text(m.phone, textDirection: TextDirection.ltr),
                trailing: IconButton(
                  icon: const Icon(Icons.call),
                  onPressed: () => callPhone(m.phone),
                ),
              ),
              if (m.address.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.place),
                  title: Text(m.address),
                ),
              ListTile(
                leading: const Icon(Icons.event),
                title: Text('سجّل في ${formatDateTime(m.createdAt)}'),
              ),
              if (m.location != null) ...[
                SizedBox(
                  height: 220,
                  child: AlBabMap(
                    center: m.location!,
                    zoom: 15,
                    pins: [
                      MapPin(
                        m.location!,
                        color: Colors.orange.shade800,
                        icon: Icons.storefront,
                        label: m.name,
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => openDirections(m.location!),
                  icon: const Icon(Icons.directions),
                  label: const Text('فتح في خرائط Google'),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (m.status != AccountStatus.active)
                    FilledButton(
                      onPressed: () => set('active'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(120, 44),
                      ),
                      child: const Text('تفعيل'),
                    ),
                  if (m.status == AccountStatus.pending)
                    OutlinedButton(
                      onPressed: () => set('rejected'),
                      child: const Text('رفض'),
                    ),
                  if (m.status == AccountStatus.active)
                    OutlinedButton(
                      onPressed: () => set('suspended'),
                      child: const Text('إيقاف'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatScreen(
                          userId: m.id,
                          title: m.name,
                          asAdmin: true,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.mail),
                    label: const Text('مراسلة'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('الطلبات', style: Theme.of(context).textTheme.titleMedium),
              StreamBuilder<List<DeliveryOrder>>(
                stream: api.merchantOrders(m.id),
                builder: (context, oSnap) {
                  final orders = oSnap.data ?? const <DeliveryOrder>[];
                  if (orders.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('لا توجد طلبات'),
                    );
                  }
                  final delivered = orders
                      .where((o) => o.status == OrderStatus.delivered)
                      .length;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${orders.length} طلب، منها $delivered تم توصيلها'),
                      for (final o in orders.take(30))
                        ListTile(
                          dense: true,
                          title: Text(
                            '${o.zoneName} • ${formatIqd(o.totalForCustomer)}',
                          ),
                          subtitle: Text(
                            '${orderStatusLabel(o.status)} • ${formatDateTime(o.createdAt)}'
                            '${o.courierName == null ? '' : ' • ${o.courierName}'}',
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
