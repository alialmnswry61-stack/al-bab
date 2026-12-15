import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'merchant_detail_screen.dart';

class MerchantsScreen extends StatelessWidget {
  const MerchantsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('المحلات والمطاعم')),
      body: StreamBuilder<List<Merchant>>(
        stream: api.merchants(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = [...snap.data!]
            ..sort((a, b) => a.status.index.compareTo(b.status.index));
          if (list.isEmpty) return const Center(child: Text('لا يوجد'));
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final m = list[i];
              Future<void> set(String status) => runWithFeedback(
                context,
                () => api.rpc('set_account_status', {
                  'p_kind': 'merchant',
                  'p_id': m.id,
                  'p_status': status,
                }),
                success: 'تم',
              );
              return ListTile(
                leading: SizedBox(
                  width: 56,
                  child: StorageImage(m.photoPath, height: 56),
                ),
                title: Text('${m.name} (${m.categoryLabel})'),
                subtitle: Text(
                  '${m.phone} • ${m.address}\n${accountStatusLabel(m.status)}',
                ),
                isThreeLine: true,
                onTap: () => MerchantDetailScreen.open(context, m.id),
                trailing: Wrap(
                  spacing: 8,
                  children: [
                    if (m.status != AccountStatus.active)
                      FilledButton(
                        onPressed: () => set('active'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(90, 40),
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
                    if (m.location != null)
                      IconButton(
                        tooltip: 'الموقع',
                        onPressed: () => openDirections(m.location!),
                        icon: const Icon(Icons.location_on),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
