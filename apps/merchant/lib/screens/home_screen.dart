import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'new_order_screen.dart';
import 'order_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.merchant});
  final Merchant merchant;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.merchant.name),
          actions: [
            IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'الطلبات الحالية'),
              Tab(text: 'السجل'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => NewOrderScreen(merchant: widget.merchant),
            ),
          ),
          icon: const Icon(Icons.delivery_dining),
          label: const Text('طلب مندوب'),
        ),
        body: StreamBuilder<List<DeliveryOrder>>(
          stream: AlBabApi.instance.merchantOrders(
            widget.merchant.id,
            limit: 100,
          ),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final orders = snap.data!
              ..sort(
                (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                  a.createdAt ?? DateTime(0),
                ),
              );
            final open = orders.where((o) => o.isOpen).toList();
            final done = orders.where((o) => !o.isOpen).toList();
            return TabBarView(children: [_OrderList(open), _OrderList(done)]);
          },
        ),
      ),
    );
  }
}

class _OrderList extends StatelessWidget {
  const _OrderList(this.orders);
  final List<DeliveryOrder> orders;

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) return const Center(child: Text('لا توجد طلبات'));
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: orders.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final o = orders[i];
        return ListTile(
          title: Text('${o.zoneName} • ${o.customerPhone}'),
          subtitle: Text(
            '${orderStatusLabel(o.status)}\n${formatDateTime(o.createdAt)}',
          ),
          isThreeLine: true,
          trailing: Text(formatIqd(o.itemsPrice)),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => OrderScreen(orderId: o.id)),
          ),
        );
      },
    );
  }
}
