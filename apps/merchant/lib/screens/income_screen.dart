import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// The shop's account for one day (today by default): number of deliveries
/// and totals.
class IncomeScreen extends StatefulWidget {
  const IncomeScreen({super.key, required this.merchantId});
  final String merchantId;

  @override
  State<IncomeScreen> createState() => _IncomeScreenState();
}

class _IncomeScreenState extends State<IncomeScreen> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2026),
      lastDate: DateTime.now(),
    );
    if (d != null) setState(() => _day = DateUtils.dateOnly(d));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isToday = DateUtils.isSameDay(_day, DateTime.now());
    return Scaffold(
      appBar: AppBar(title: Text(isToday ? 'دخل اليوم' : 'الحسابات')),
      body: StreamBuilder<List<DeliveryOrder>>(
        stream: AlBabApi.instance.merchantOrders(
          widget.merchantId,
          limit: 1000,
        ),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final ofDay =
              snap.data!
                  .where(
                    (o) =>
                        o.createdAt != null &&
                        DateUtils.isSameDay(o.createdAt, _day),
                  )
                  .toList()
                ..sort(
                  (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                    a.createdAt ?? DateTime(0),
                  ),
                );
          final delivered = ofDay
              .where((o) => o.status == OrderStatus.delivered)
              .toList();
          final returned = ofDay
              .where(
                (o) =>
                    o.status == OrderStatus.refused ||
                    o.status == OrderStatus.returned,
              )
              .length;
          int sum(int Function(DeliveryOrder) f) =>
              delivered.fold(0, (s, o) => s + f(o));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              OutlinedButton.icon(
                onPressed: _pickDay,
                icon: const Icon(Icons.calendar_month),
                label: Text(
                  '${_day.year}/${_day.month}/${_day.day}${isToday ? ' (اليوم)' : ''}',
                ),
              ),
              const SizedBox(height: 12),
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Text('مجموع ما استلمته من المناديب'),
                      Text(
                        formatIqd(sum((o) => o.itemsPrice)),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _box(context, 'عدد الرحلات', '${delivered.length}'),
                  _box(context, 'كل الطلبات', '${ofDay.length}'),
                  _box(context, 'مرفوضة / مرتجعة', '$returned'),
                  _box(
                    context,
                    'المجموع الكلي (مع التوصيل)',
                    formatIqd(sum((o) => o.totalForCustomer)),
                  ),
                  _box(
                    context,
                    'أجور التوصيل',
                    formatIqd(sum((o) => o.deliveryFee)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('الطلبات', style: theme.textTheme.titleMedium),
              if (ofDay.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('لا توجد طلبات في هذا اليوم'),
                ),
              for (final o in ofDay)
                ListTile(
                  title: Text('${o.zoneName} • ${o.customerPhone}'),
                  subtitle: Text(
                    '${orderStatusLabel(o.status)} • ${formatDateTime(o.createdAt)}'
                    '${o.courierName == null ? '' : ' • ${o.courierName}'}',
                  ),
                  trailing: Text(formatIqd(o.totalForCustomer)),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _box(BuildContext context, String label, String value) => SizedBox(
    width: (MediaQuery.sizeOf(context).width - 48) / 2,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    ),
  );
}
