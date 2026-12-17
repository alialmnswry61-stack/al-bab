import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

class OrderScreen extends StatelessWidget {
  const OrderScreen({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('تفاصيل الطلب')),
      body: StreamBuilder<DeliveryOrder?>(
        stream: api.order(orderId),
        builder: (context, snap) {
          if (snap.data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final o = snap.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      if (o.status == OrderStatus.searching)
                        const Padding(
                          padding: EdgeInsetsDirectional.only(end: 12),
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                        ),
                      Expanded(
                        child: Text(
                          orderStatusLabel(o.status),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (o.courierName != null)
                ListTile(
                  leading: const Icon(Icons.delivery_dining),
                  title: Text('المندوب: ${o.courierName}'),
                  subtitle: Text(
                    o.courierPhone ?? '',
                    textDirection: TextDirection.ltr,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.call),
                    onPressed: () => callPhone(o.courierPhone!),
                  ),
                ),
              if (o.isPersonal) ...[
                ListTile(
                  leading: Text(
                    vehicleEmoji[o.vehicleType] ?? '🚘',
                    style: const TextStyle(fontSize: 26),
                  ),
                  title: Text(
                    vehicleLabel(o.vehicleType) +
                        (o.service == 'passengers'
                            ? ' • ركاب (${o.passengers ?? 1})'
                            : ''),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.trip_origin, color: Colors.green),
                  title: Text('من: ${o.pickupName}'),
                  subtitle: o.pickupAddress.isEmpty
                      ? null
                      : Text(o.pickupAddress),
                ),
                ListTile(
                  leading: const Icon(Icons.place, color: Colors.red),
                  title: Text('إلى: ${o.zoneName}'),
                  subtitle: o.customerAddress.isEmpty
                      ? null
                      : Text(o.customerAddress),
                ),
                ListTile(
                  title: const Text('الأجرة (نقداً للمندوب عند التحميل)'),
                  trailing: Text(
                    formatIqd(o.deliveryFee),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ] else ...[
                ListTile(
                  title: const Text('منطقة الزبون'),
                  trailing: Text(o.zoneName),
                ),
                ListTile(
                  title: const Text('رقم الزبون'),
                  trailing: Text(
                    o.customerPhone,
                    textDirection: TextDirection.ltr,
                  ),
                ),
                ListTile(
                  title: const Text('السعر الكامل (يدفعه الزبون)'),
                  trailing: Text(
                    formatIqd(o.totalForCustomer),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                ListTile(
                  title: const Text('منها أجرة التوصيل'),
                  trailing: Text(formatIqd(o.deliveryFee)),
                ),
                ListTile(
                  title: const Text('يدفع لك المندوب'),
                  trailing: Text(formatIqd(o.itemsPrice)),
                ),
              ],
              if (o.notes.isNotEmpty)
                ListTile(title: const Text('ملاحظات'), subtitle: Text(o.notes)),
              if (o.refusalReason != null)
                ListTile(
                  title: const Text('سبب رفض الزبون'),
                  subtitle: Text(o.refusalReason!),
                ),
              if (o.receiptPhotoPath != null)
                StorageImage(o.receiptPhotoPath, height: 220),
              const SizedBox(height: 16),
              if (o.status == OrderStatus.no_courier)
                FilledButton(
                  onPressed: () => runWithFeedback(
                    context,
                    () => api.rpc('retry_dispatch', {'p_order': o.id}),
                  ),
                  child: const Text('إعادة طلب مندوب'),
                ),
              if (o.status == OrderStatus.refused) ...[
                const Text(
                  'بعد أن يعيد المندوب الطلب، أعد له المبلغ الذي دفعه ثم اضغط التأكيد.',
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => runWithFeedback(
                    context,
                    () => api.rpc('confirm_return', {'p_order': o.id}),
                    success: 'تم تأكيد الإرجاع',
                  ),
                  child: const Text('استلمت الطلب المرتجع'),
                ),
              ],
              if (const [
                OrderStatus.searching,
                OrderStatus.no_courier,
                OrderStatus.accepted,
              ].contains(o.status))
                TextButton(
                  onPressed: () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('إلغاء الطلب؟'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('لا'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('نعم، إلغاء'),
                          ),
                        ],
                      ),
                    );
                    if (yes == true && context.mounted) {
                      await runWithFeedback(
                        context,
                        () => api.rpc('cancel_order', {'p_order': o.id}),
                      );
                    }
                  },
                  child: const Text('إلغاء الطلب'),
                ),
            ],
          );
        },
      ),
    );
  }
}
