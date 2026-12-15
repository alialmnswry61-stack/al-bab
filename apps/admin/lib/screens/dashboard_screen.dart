import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'couriers_screen.dart';
import 'merchant_detail_screen.dart';

/// Today's numbers and a live map of online couriers and merchants.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    return StreamBuilder<List<Courier>>(
      stream: api.couriers(),
      builder: (context, cSnap) {
        final couriers = cSnap.data ?? const <Courier>[];
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: StreamBuilder<List<DeliveryOrder>>(
                stream: api.allOrders(limit: 500),
                builder: (context, snap) {
                  final orders = (snap.data ?? const <DeliveryOrder>[])
                      .where(
                        (o) =>
                            o.createdAt != null &&
                            o.createdAt!.isAfter(startOfDay),
                      )
                      .toList();
                  int count(OrderStatus s) =>
                      orders.where((o) => o.status == s).length;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _Stat('طلبات اليوم', '${orders.length}'),
                      _Stat(
                        'قيد التنفيذ',
                        '${orders.where((o) => o.isOpen).length}',
                      ),
                      _Stat('تم التوصيل', '${count(OrderStatus.delivered)}'),
                      _Stat(
                        'مرفوضة / مرتجعة',
                        '${count(OrderStatus.refused) + count(OrderStatus.returned)}',
                      ),
                      _Stat('بلا مندوب', '${count(OrderStatus.no_courier)}'),
                      _Stat(
                        'مناديب متصلون',
                        '${couriers.where((c) => c.online).length}',
                      ),
                      _Stat(
                        'بانتظار الموافقة',
                        '${couriers.where((c) => c.status == AccountStatus.pending).length}',
                      ),
                    ],
                  );
                },
              ),
            ),
            Expanded(
              child: StreamBuilder<List<Merchant>>(
                stream: api.merchants(),
                builder: (context, mSnap) {
                  final merchants = (mSnap.data ?? const <Merchant>[]).where(
                    (m) =>
                        m.status == AccountStatus.active && m.location != null,
                  );
                  final online = couriers.where(
                    (c) => c.online && c.location != null,
                  );
                  return AlBabMap(
                    center: defaultCenter,
                    zoom: 12,
                    pins: [
                      for (final m in merchants)
                        MapPin(
                          m.location!,
                          color: Colors.orange.shade800,
                          icon: Icons.storefront,
                          label: m.name,
                          onTap: () => MerchantDetailScreen.open(context, m.id),
                        ),
                      for (final c in online)
                        MapPin(
                          c.location!,
                          color: c.activeOrderId == null
                              ? Colors.green.shade700
                              : Colors.blue,
                          icon: Icons.delivery_dining,
                          label: c.name,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CourierDetailScreen(id: c.id),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              Text(value, style: Theme.of(context).textTheme.headlineMedium),
            ],
          ),
        ),
      ),
    );
  }
}
