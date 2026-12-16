import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'income_screen.dart';
import 'new_order_screen.dart';
import 'order_screen.dart';
import 'shop_settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.merchant});
  final Merchant merchant;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  void _newOrder() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => NewOrderScreen(merchant: widget.merchant),
    ),
  );

  void _go(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  void _messages() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ChatScreen(
        userId: widget.merchant.id,
        title: 'المساعدة والرسائل',
        intro: 'اكتب للإدارة أي مشكلة أو سؤال وسيصلك الرد هنا.',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              Flexible(child: Text(widget.merchant.name)),
              if (widget.merchant.featured) ...[
                const SizedBox(width: 8),
                const FeaturedBadge(label: 'محل مميز', small: true),
              ],
            ],
          ),
          actions: [
            IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
          ],
        ),
        bottomNavigationBar: _RequestCourierButton(onTap: _newOrder),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    theme.colorScheme.primaryContainer,
                    theme.colorScheme.surface,
                  ],
                ),
              ),
              child: Column(
                children: [
                  const AlBabLogo(size: 90),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        _Action(
                          icon: Icons.payments,
                          label: 'دخل اليوم',
                          onTap: () =>
                              _go(IncomeScreen(merchantId: widget.merchant.id)),
                        ),
                        StreamBuilder<List<ChatMessage>>(
                          stream: AlBabApi.instance.messages(
                            widget.merchant.id,
                          ),
                          builder: (context, snap) => _Action(
                            icon: Icons.support_agent,
                            label: 'الدعم والرسائل',
                            badge: (snap.data ?? const <ChatMessage>[])
                                .where((m) => !m.fromUser && !m.readByUser)
                                .length,
                            onTap: _messages,
                          ),
                        ),
                        _Action(
                          icon: Icons.settings,
                          label: 'الإعدادات',
                          onTap: () => _go(
                            ShopSettingsScreen(merchantId: widget.merchant.id),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const TabBar(
              tabs: [
                Tab(text: 'الطلبات الحالية'),
                Tab(text: 'السجل'),
              ],
            ),
            Expanded(
              child: StreamBuilder<List<DeliveryOrder>>(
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
                  return TabBarView(
                    children: [_OrderList(open), _OrderList(done)],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Big "request a courier" button at the bottom, with a rider on a scooter.
class _RequestCourierButton extends StatelessWidget {
  const _RequestCourierButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Material(
          borderRadius: BorderRadius.circular(22),
          elevation: 6,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Ink(
              height: 84,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [scheme.primary, scheme.tertiary],
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  Container(
                    width: 62,
                    height: 62,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.delivery_dining,
                      size: 46,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'طلب مندوب',
                          style: TextStyle(
                            color: scheme.onPrimary,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'يصل أقرب مندوب إليك خلال دقائق',
                          style: TextStyle(color: scheme.onPrimary),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.arrow_back_ios_new, color: scheme.onPrimary),
                  const SizedBox(width: 14),
                ],
              ),
            ),
          ),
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
      padding: const EdgeInsets.only(bottom: 16),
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
          trailing: Text(formatIqd(o.totalForCustomer)),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => OrderScreen(orderId: o.id)),
          ),
        );
      },
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = 0,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Column(
              children: [
                Badge(
                  isLabelVisible: badge > 0,
                  label: Text('$badge'),
                  child: Icon(
                    icon,
                    size: 30,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(label, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
