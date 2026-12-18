import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'merchant_detail_screen.dart';

/// Shops, or (personal: true) the personal accounts that ask for couriers.
class MerchantsScreen extends StatelessWidget {
  const MerchantsScreen({super.key, this.personal = false});
  final bool personal;

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text(personal ? 'الحسابات الشخصية' : 'المحلات والمطاعم'),
      ),
      body: StreamBuilder<List<Merchant>>(
        stream: api.merchants(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = [...snap.data!.where((m) => m.isPersonal == personal)]
            ..sort((a, b) {
              // New (not yet reviewed) shops first.
              if (a.reviewed != b.reviewed) return a.reviewed ? 1 : -1;
              return a.status.index.compareTo(b.status.index);
            });
          if (list.isEmpty) return const Center(child: Text('لا يوجد'));
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final m = list[i];
              return ListTile(
                leading: AlBabAvatar(m.photoPath, size: 52, icon: Icons.store),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        m.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (m.featured) ...[
                      const SizedBox(width: 6),
                      const FeaturedBadge(small: true),
                    ],
                  ],
                ),
                trailing: !m.reviewed
                    ? const Chip(label: Text('جديد'))
                    : m.status == AccountStatus.active
                    ? const Icon(Icons.chevron_left)
                    : Chip(label: Text(accountStatusLabel(m.status))),
                onTap: () => MerchantDetailScreen.open(context, m.id),
              );
            },
          );
        },
      ),
    );
  }
}
