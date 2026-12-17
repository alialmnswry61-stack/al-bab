import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'couriers_screen.dart';
import 'merchant_detail_screen.dart';

/// Orders matching [filter], with full details on tap. Opened from the
/// numbers on the home page.
class OrderListScreen extends StatelessWidget {
  const OrderListScreen({super.key, required this.title, required this.filter});
  final String title;
  final bool Function(DeliveryOrder) filter;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: StreamBuilder<List<DeliveryOrder>>(
        stream: AlBabApi.instance.allOrders(limit: 500),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final orders = snap.data!.where(filter).toList()
            ..sort(
              (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                a.createdAt ?? DateTime(0),
              ),
            );
          if (orders.isEmpty) return const Center(child: Text('لا يوجد'));
          final total = orders.fold<int>(0, (s, o) => s + o.totalForCustomer);
          final fees = orders.fold<int>(0, (s, o) => s + o.deliveryFee);
          return ListView(
            children: [
              ListTile(
                tileColor: Theme.of(context).colorScheme.primaryContainer,
                title: Text('${orders.length} طلب'),
                subtitle: Text(
                  'المجموع ${formatIqd(total)} • أجور التوصيل ${formatIqd(fees)}',
                ),
              ),
              for (final o in orders)
                ExpansionTile(
                  title: Text('${o.merchantName} ← ${o.customerLabel}'),
                  subtitle: Text(
                    '${orderStatusLabel(o.status)} • ${formatDateTime(o.createdAt)}',
                  ),
                  trailing: Text(formatIqd(o.totalForCustomer)),
                  childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _row('نوع المندوب', o.vehicleLabel),
                    if (o.isTrip) ...[
                      _row('عدد الطلبات', '${o.orderCount}'),
                      for (final st in o.stops)
                        _row(
                          'الزبون ${st.n}',
                          [
                            st.statusLabel,
                            if (st.zoneName.isNotEmpty) st.zoneName,
                            if (st.phone != null) st.phone!,
                            if (st.delivered) formatIqd(st.fee),
                            if (st.reason != null) st.reason!,
                          ].join(' • '),
                        ),
                    ] else
                      _row('رقم الزبون', o.customerPhone),
                    if (o.customerAddress.isNotEmpty)
                      _row('العنوان', o.customerAddress),
                    _row('السعر الكامل', formatIqd(o.totalForCustomer)),
                    _row('أجرة التوصيل', formatIqd(o.deliveryFee)),
                    _row('للمحل', formatIqd(o.itemsPrice)),
                    _row('المسافة', '${o.distanceKm} كم'),
                    _row('المندوب', o.courierName ?? '-'),
                    if (o.notes.isNotEmpty) _row('ملاحظات', o.notes),
                    if (o.refusalReason != null)
                      _row('سبب الرفض', o.refusalReason!),
                    if (o.receiptPhotoPath != null)
                      StorageImage(o.receiptPhotoPath, height: 160),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () =>
                              MerchantDetailScreen.open(context, o.merchantId),
                          icon: const Icon(Icons.store),
                          label: const Text('المحل'),
                        ),
                        if (o.courierId != null)
                          TextButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    CourierDetailScreen(id: o.courierId!),
                              ),
                            ),
                            icon: const Icon(Icons.delivery_dining),
                            label: const Text('المندوب'),
                          ),
                      ],
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 110, child: Text(label)),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

/// Couriers matching [filter] (for example the ones online now).
class CourierListScreen extends StatelessWidget {
  const CourierListScreen({
    super.key,
    required this.title,
    required this.filter,
  });
  final String title;
  final bool Function(Courier) filter;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: StreamBuilder<List<Courier>>(
        stream: AlBabApi.instance.couriers(),
        builder: (context, snap) {
          final list = (snap.data ?? const <Courier>[]).where(filter).toList();
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (list.isEmpty) return const Center(child: Text('لا يوجد'));
          return ListView(
            children: [
              for (final c in list)
                ListTile(
                  leading: AlBabAvatar(c.avatarPath),
                  title: Text(c.name),
                  subtitle: Text(
                    c.activeOrderId != null ? 'في توصيل الآن' : c.phone,
                  ),
                  trailing: Text(formatIqd(c.balance)),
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
    );
  }
}
