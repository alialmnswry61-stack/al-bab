import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  OrderStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    var query = api.db.collection('orders').orderBy('createdAt', descending: true).limit(200);
    if (_filter != null) {
      query = api.db
          .collection('orders')
          .where('status', isEqualTo: _filter!.name)
          .orderBy('createdAt', descending: true)
          .limit(200);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('الطلبات'),
        actions: [
          DropdownButton<OrderStatus?>(
            value: _filter,
            hint: const Text('كل الحالات'),
            items: [
              const DropdownMenuItem(value: null, child: Text('كل الحالات')),
              for (final s in OrderStatus.values) DropdownMenuItem(value: s, child: Text(orderStatusLabel(s))),
            ],
            onChanged: (v) => setState(() => _filter = v),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: StreamBuilder(
        stream: query.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final orders = snap.data!.docs.map(DeliveryOrder.fromDoc).toList();
          return SingleChildScrollView(
            child: DataTable(
              columns: const [
                DataColumn(label: Text('الوقت')),
                DataColumn(label: Text('المحل')),
                DataColumn(label: Text('المنطقة')),
                DataColumn(label: Text('الزبون')),
                DataColumn(label: Text('السعر')),
                DataColumn(label: Text('التوصيل')),
                DataColumn(label: Text('المندوب')),
                DataColumn(label: Text('الحالة')),
                DataColumn(label: Text('')),
              ],
              rows: [
                for (final o in orders)
                  DataRow(cells: [
                    DataCell(Text(formatDateTime(o.createdAt))),
                    DataCell(Text(o.merchantName)),
                    DataCell(Text(o.zoneName)),
                    DataCell(Text(o.customerPhone, textDirection: TextDirection.ltr)),
                    DataCell(Text(formatIqd(o.itemsPrice))),
                    DataCell(Text(formatIqd(o.deliveryFee))),
                    DataCell(Text(o.courierName ?? '-')),
                    DataCell(Text(orderStatusLabel(o.status))),
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (o.status == OrderStatus.refused)
                          TextButton(
                            onPressed: () => runWithFeedback(
                                context, () => api.call('confirmReturn', {'orderId': o.id}),
                                success: 'تم تأكيد الإرجاع'),
                            child: const Text('تأكيد الإرجاع'),
                          ),
                        if (const [OrderStatus.searching, OrderStatus.no_courier, OrderStatus.accepted]
                            .contains(o.status))
                          TextButton(
                            onPressed: () => runWithFeedback(
                                context, () => api.call('cancelOrder', {'orderId': o.id}),
                                success: 'تم الإلغاء'),
                            child: const Text('إلغاء'),
                          ),
                      ],
                    )),
                  ]),
              ],
            ),
          );
        },
      ),
    );
  }
}
