import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'topup_screen.dart';

class WalletScreen extends StatelessWidget {
  const WalletScreen({
    super.key,
    required this.courier,
    required this.settings,
  });
  final Courier courier;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المحفظة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Text('رصيدك'),
                  Text(
                    formatIqd(courier.balance),
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                  Text(
                    'يكفي لـ ${courier.balance ~/ settings.commissionPerOrder} طلب '
                    '(${formatIqd(settings.commissionPerOrder)} لكل طلب)',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          TopUpInstructions(
            settings: settings,
            courierId: courier.id,
            vehicleType: courier.vehicleType,
          ),
          const SizedBox(height: 16),
          Text('سجل الحركات', style: Theme.of(context).textTheme.titleMedium),
          StreamBuilder<List<WalletTx>>(
            stream: AlBabApi.instance.walletTransactions(courier.id),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.data!.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('لا توجد حركات'),
                );
              }
              return Column(
                children: [
                  for (final t in snap.data!)
                    ListTile(
                      dense: true,
                      title: Text(walletTypeLabel(t.type)),
                      subtitle: Text(
                        [
                          formatDateTime(t.createdAt),
                          t.note,
                        ].where((s) => s.isNotEmpty).join(' • '),
                      ),
                      trailing: Text(
                        '${t.amount > 0 ? '+' : ''}${formatIqd(t.amount)}',
                        style: TextStyle(
                          color: t.amount >= 0
                              ? Colors.green.shade700
                              : Colors.red.shade700,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Big "top up" button leading to the Zain Cash / Qi Card form.
class TopUpInstructions extends StatelessWidget {
  const TopUpInstructions({
    super.key,
    required this.settings,
    required this.courierId,
    this.vehicleType = 'bike',
  });
  final AppSettings settings;
  final String courierId, vehicleType;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'اشحن محفظتك عبر زين كاش أو كي كارد ثم ارفع وصل الإرسال. '
              'أقل مبلغ للشحن ${formatIqd(settings.minTopUp)}.',
              style: const TextStyle(height: 1.6),
            ),
            const SizedBox(height: 8),
            ListTile(
              dense: true,
              leading: const Icon(Icons.phone_android),
              title: const Text('زين كاش'),
              trailing: Text(
                settings.zainCashNumber,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.credit_card),
              title: const Text('كي كارد'),
              trailing: Text(
                settings.qiCardNumber,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'بعد ما ترسل المبلغ، اضغط الزر وارفق صورة الوصل:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TopUpScreen(
                    courierId: courierId,
                    vehicleType: vehicleType,
                  ),
                ),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 54),
                textStyle: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              icon: const Icon(Icons.attach_file),
              label: const Text('إرفاق وصل التحويل'),
            ),
          ],
        ),
      ),
    );
  }
}
