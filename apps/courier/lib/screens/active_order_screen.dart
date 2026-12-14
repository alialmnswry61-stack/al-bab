import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Steps of an accepted order: go to merchant -> pay & pick up -> deliver
/// (or customer refused -> bring it back).
class ActiveOrderScreen extends StatelessWidget {
  const ActiveOrderScreen({super.key, required this.orderId});
  final String orderId;

  Future<void> _refuse(BuildContext context, DeliveryOrder o) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('الزبون رفض الطلب'),
        content: TextField(
          controller: reason,
          decoration: const InputDecoration(labelText: 'سبب الرفض'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (ok == true && reason.text.trim().isNotEmpty && context.mounted) {
      await runWithFeedback(
        context,
        () => AlBabApi.instance.rpc('mark_refused', {
          'p_order': o.id,
          'p_reason': reason.text.trim(),
        }),
        success: 'أعد الطلب إلى ${o.merchantName} واستلم مبلغك',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('الطلب الحالي')),
      body: StreamBuilder<DeliveryOrder?>(
        stream: api.order(orderId),
        builder: (context, snap) {
          if (snap.data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final o = snap.data!;
          final step = switch (o.status) {
            OrderStatus.accepted => 0,
            OrderStatus.picked_up => 1,
            OrderStatus.refused => 2,
            _ => 3,
          };
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: ListTile(
                  title: Text(
                    orderStatusLabel(o.status),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.store),
                title: Text(o.merchantName),
                subtitle: Text(
                  o.merchantPhone,
                  textDirection: TextDirection.ltr,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.call),
                      onPressed: () => callPhone(o.merchantPhone),
                    ),
                    if (o.merchantLocation != null)
                      IconButton(
                        icon: const Icon(Icons.directions),
                        onPressed: () => openDirections(o.merchantLocation!),
                      ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.person_pin_circle),
                title: Text('الزبون - ${o.zoneName}'),
                subtitle: Text(
                  [
                    o.customerPhone,
                    o.customerAddress,
                  ].where((s) => s.isNotEmpty).join('\n'),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.call),
                      onPressed: () => callPhone(o.customerPhone),
                    ),
                    if (o.zoneCenter != null)
                      IconButton(
                        icon: const Icon(Icons.directions),
                        onPressed: () => openDirections(o.zoneCenter!),
                      ),
                  ],
                ),
              ),
              const Divider(),
              ListTile(
                title: const Text('تدفع للمحل عند الاستلام'),
                trailing: Text(formatIqd(o.itemsPrice)),
              ),
              ListTile(
                title: const Text('أجرة التوصيل'),
                trailing: Text(formatIqd(o.deliveryFee)),
              ),
              ListTile(
                title: const Text(
                  'تستلم من الزبون',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                trailing: Text(
                  formatIqd(o.totalForCustomer),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (o.notes.isNotEmpty)
                ListTile(title: const Text('ملاحظات'), subtitle: Text(o.notes)),
              if (o.receiptPhotoPath != null)
                StorageImage(o.receiptPhotoPath, height: 220),
              const SizedBox(height: 16),
              if (step == 0)
                FilledButton(
                  onPressed: () => runWithFeedback(
                    context,
                    () => api.rpc('mark_picked_up', {'p_order': o.id}),
                  ),
                  child: Text('استلمت الطلب ودفعت ${formatIqd(o.itemsPrice)}'),
                ),
              if (step == 1) ...[
                FilledButton(
                  onPressed: () => runWithFeedback(
                    context,
                    () => api.rpc('mark_delivered', {'p_order': o.id}),
                    success: 'أحسنت! تم التوصيل',
                  ),
                  child: const Text('تم التوصيل للزبون'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => _refuse(context, o),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: const Text('الزبون رفض الطلب'),
                ),
              ],
              if (step == 2)
                const Text(
                  'أعد الطلب إلى المحل واستلم المبلغ الذي دفعته. سيُغلق الطلب عندما يؤكد صاحب المحل الاستلام.',
                  textAlign: TextAlign.center,
                ),
              if (step == 3)
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('رجوع للخريطة'),
                ),
            ],
          );
        },
      ),
    );
  }
}

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.courierId});
  final String courierId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('طلباتي السابقة')),
      body: StreamBuilder<List<DeliveryOrder>>(
        stream: AlBabApi.instance.courierOrders(courierId),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.data!.isEmpty) {
            return const Center(child: Text('لا توجد طلبات'));
          }
          final orders = snap.data!
            ..sort(
              (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                a.createdAt ?? DateTime(0),
              ),
            );
          return ListView(
            children: [
              for (final o in orders)
                ListTile(
                  title: Text('${o.merchantName} ← ${o.zoneName}'),
                  subtitle: Text(
                    '${orderStatusLabel(o.status)} • ${formatDateTime(o.createdAt)}',
                  ),
                  trailing: Text(formatIqd(o.deliveryFee)),
                ),
            ],
          );
        },
      ),
    );
  }
}
