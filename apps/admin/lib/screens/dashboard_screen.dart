import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'couriers_screen.dart';
import 'order_list_screen.dart';
import 'topups_screen.dart';

const _ink = Color(0xFF1E1530);
const _muted = Color(0xFF5E5470);
const _line = Color(0xFFECE6F4);

/// Home of the admin: today's four numbers, the live orders, and the
/// services switches (personal accounts, stuta, Kia, passengers), which
/// stay off until the admin turns them on.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    bool today(DeliveryOrder o) =>
        o.createdAt != null && o.createdAt!.isAfter(startOfDay);
    final hour = now.hour;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3F9),
      body: SafeArea(
        child: StreamBuilder<List<Courier>>(
          stream: api.couriers(),
          builder: (context, cSnap) {
            final couriers = cSnap.data ?? const <Courier>[];
            return StreamBuilder<List<DeliveryOrder>>(
              stream: api.allOrders(limit: 500),
              builder: (context, oSnap) {
                final all = oSnap.data ?? const <DeliveryOrder>[];
                final orders = all.where(today).toList();
                final delivered = orders
                    .where((o) => o.status == OrderStatus.delivered)
                    .length;
                final open = orders.where((o) => o.isOpen).length;
                final refused = orders
                    .where(
                      (o) =>
                          o.status == OrderStatus.refused ||
                          o.status == OrderStatus.returned,
                    )
                    .length;
                final online = couriers.where((c) => c.online).toList();
                final commissions = orders.fold<int>(
                  0,
                  (s, o) =>
                      s +
                      (o.status == OrderStatus.delivered ||
                              o.stops.any((x) => x.delivered)
                          ? (o.commission ?? 0)
                          : 0),
                );
                final toReview = couriers.where(needsReview).length;
                return StreamBuilder<List<TopUpRequest>>(
                  stream: api.topUpRequests(),
                  builder: (context, tSnap) {
                    final topups = (tSnap.data ?? const <TopUpRequest>[])
                        .where((t) => t.pending)
                        .length;
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                      children: [
                        Text(
                          hour < 12 ? 'صباح الخير' : 'مساء الخير',
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            color: qwkPurple,
                          ),
                        ),
                        const Text(
                          'هذا ما يحدث في QWK اليوم',
                          style: TextStyle(color: _muted, fontSize: 15),
                        ),
                        const SizedBox(height: 20),
                        LayoutBuilder(
                          builder: (context, box) {
                            final cols = box.maxWidth >= 1000 ? 4 : 2;
                            final w = (box.maxWidth - 12 * (cols - 1)) / cols;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _Kpi(
                                  width: w,
                                  dark: true,
                                  label: 'طلبات اليوم',
                                  value: '${orders.length}',
                                  note:
                                      '$delivered سُلّم • $open قيد التنفيذ • $refused مرفوض',
                                  open: OrderListScreen(
                                    title: 'طلبات اليوم',
                                    filter: today,
                                  ),
                                ),
                                _Kpi(
                                  width: w,
                                  label: 'مناديب متصلون الآن',
                                  value: '${online.length}',
                                  note: _vehicleSplit(online),
                                  open: CourierListScreen(
                                    title: 'المناديب المتصلون',
                                    filter: (c) => c.online,
                                  ),
                                ),
                                _Kpi(
                                  width: w,
                                  label: 'عمولات اليوم',
                                  value: formatNumber(commissions),
                                  note: 'دينار من الطلبات المسلّمة',
                                ),
                                _Kpi(
                                  width: w,
                                  label: 'بانتظارك',
                                  value: '${toReview + topups}',
                                  note:
                                      '$toReview مراجعة مناديب • $topups شحن محفظة',
                                  open: topups > 0 && toReview == 0
                                      ? const TopUpsScreen()
                                      : const CourierListScreen(
                                          title: 'مناديب للمراجعة',
                                          filter: needsReview,
                                        ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 20),
                        LayoutBuilder(
                          builder: (context, box) {
                            final live = _LiveOrders(
                              orders:
                                  [
                                    ...all.where((o) => o.isOpen || today(o)),
                                  ]..sort(
                                    (a, b) => (b.createdAt ?? DateTime(0))
                                        .compareTo(a.createdAt ?? DateTime(0)),
                                  ),
                            );
                            const services = _Services();
                            if (box.maxWidth < 900) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  live,
                                  const SizedBox(height: 20),
                                  services,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 2, child: live),
                                const SizedBox(width: 20),
                                const Expanded(child: services),
                              ],
                            );
                          },
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  static String _vehicleSplit(List<Courier> online) {
    final parts = <String>[
      for (final v in const ['bike', 'car', 'stuta', 'kia'])
        if (online.any((c) => c.vehicleType == v) || v == 'bike' || v == 'car')
          '${online.where((c) => c.vehicleType == v).length} ${vehicleLabelOf(v)}',
    ];
    return parts.join(' • ');
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.width,
    required this.label,
    required this.value,
    required this.note,
    this.dark = false,
    this.open,
  });
  final double width;
  final String label, value, note;
  final bool dark;
  final Widget? open;

  @override
  Widget build(BuildContext context) {
    final fg = dark ? const Color(0xFFD8C8EE) : _muted;
    return SizedBox(
      width: width,
      child: Material(
        color: dark ? qwkPurple : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: dark ? BorderSide.none : const BorderSide(color: _line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open == null
              ? null
              : () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => open!),
                ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: fg, fontSize: 14)),
                Text(
                  value,
                  style: TextStyle(
                    color: dark ? qwkLime : qwkPurple,
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  note,
                  style: TextStyle(color: fg, fontSize: 13),
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.action});
  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: _ink,
                ),
              ),
            ),
            ?action,
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

class _LiveOrders extends StatelessWidget {
  const _LiveOrders({required this.orders});
  final List<DeliveryOrder> orders;

  static (Color, Color) _colors(OrderStatus s) => switch (s) {
    OrderStatus.delivered => (const Color(0xFFECFCCB), const Color(0xFF365314)),
    OrderStatus.searching || OrderStatus.no_courier => (
      const Color(0xFFFEF3C7),
      const Color(0xFF78350F),
    ),
    OrderStatus.refused ||
    OrderStatus.returned ||
    OrderStatus.cancelled => (const Color(0xFFFEE2E2), const Color(0xFF7F1D1D)),
    _ => (const Color(0xFFEDE6F6), qwkPurple),
  };

  static String _short(OrderStatus s) => switch (s) {
    OrderStatus.searching => 'يبحث عن مندوب',
    OrderStatus.no_courier => 'لا يوجد مندوب',
    OrderStatus.accepted || OrderStatus.picked_up => 'في الطريق',
    OrderStatus.delivered => 'تم التسليم',
    OrderStatus.refused => 'رفضه الزبون',
    OrderStatus.returned => 'أُرجع',
    OrderStatus.cancelled => 'ملغي',
  };

  @override
  Widget build(BuildContext context) {
    final shown = orders.take(8).toList();
    return _Panel(
      title: 'الطلبات المباشرة',
      action: TextButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OrderListScreen(
              title: 'طلبات اليوم والمفتوحة',
              filter: (o) => orders.contains(o),
            ),
          ),
        ),
        child: const Text('كل الطلبات'),
      ),
      child: shown.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'لا توجد طلبات اليوم بعد',
                  style: TextStyle(color: _muted),
                ),
              ),
            )
          : Column(
              children: [
                for (final o in shown)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: Color(0xFFF0EBF6))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                o.isPersonal ? o.pickupName : o.merchantName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                [
                                  o.vehicleLabel,
                                  if (o.isTrip) '${o.orderCount} طلبات',
                                  if (o.isPersonal) 'شخصي',
                                  o.courierName ?? 'بلا مندوب',
                                ].join(' • '),
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 13,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _colors(o.status).$1,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _short(o.status),
                            style: TextStyle(
                              color: _colors(o.status).$2,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 64,
                          child: Text(
                            formatNumber(o.deliveryFee),
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// On/off for what the apps show: personal accounts, stuta, Kia and
/// passenger trips. Bike and car always work.
class _Services extends StatelessWidget {
  const _Services();

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return StreamBuilder<AppSettings>(
      stream: api.settings(),
      builder: (context, sSnap) => StreamBuilder<List<VehicleType>>(
        stream: api.vehicleTypes(activeOnly: false),
        builder: (context, vSnap) {
          final s = sSnap.data;
          final v = {
            for (final t in vSnap.data ?? const <VehicleType>[]) t.code: t,
          };
          Future<void> setting(String key, bool on, String name) =>
              runWithFeedback(
                context,
                () => api.rpc('update_settings', {
                  'p': {key: on},
                }),
                success: on ? 'تم تشغيل $name' : 'تم إيقاف $name',
              );
          Future<void> vehicle(String code, bool on, String name) =>
              runWithFeedback(
                context,
                () => api.rpc('update_vehicle_type', {
                  'p_code': code,
                  'p': {'active': on},
                }),
                success: on ? 'تم تشغيل $name' : 'تم إيقاف $name',
              );
          return _Panel(
            title: 'الخدمات',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'المغلقة لا تظهر في تطبيق المحلات ولا تطبيق المندوب. شغّلها وقت ما تريد.',
                  style: TextStyle(color: _muted, fontSize: 13),
                ),
                const _Row(
                  name: 'دراجة',
                  hint: 'طلبات المحلات والحسابات الشخصية',
                  value: true,
                ),
                const _Row(
                  name: 'سيارة',
                  hint: 'أجرتها أعلى من الدراجة',
                  value: true,
                ),
                _Row(
                  name: 'الحسابات الشخصية',
                  hint: 'شخص يطلب مندوب لنقل أغراضه',
                  value: s?.personalEnabled ?? false,
                  onChanged: s == null
                      ? null
                      : (on) =>
                            setting('personal_enabled', on, 'الحسابات الشخصية'),
                ),
                _Row(
                  name: 'ستوتة',
                  hint: 'للحسابات الشخصية فقط',
                  value: v['stuta']?.active ?? false,
                  onChanged: v['stuta'] == null
                      ? null
                      : (on) => vehicle('stuta', on, 'الستوتة'),
                ),
                _Row(
                  name: 'كيا حمل',
                  hint: 'للحسابات الشخصية فقط',
                  value: v['kia']?.active ?? false,
                  onChanged: v['kia'] == null
                      ? null
                      : (on) => vehicle('kia', on, 'الكيا'),
                ),
                _Row(
                  name: 'نقل الركاب',
                  hint: 'بالسيارة، للحسابات الشخصية',
                  value: s?.passengersEnabled ?? false,
                  onChanged: s == null
                      ? null
                      : (on) => setting('passengers_enabled', on, 'نقل الركاب'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.name,
    required this.hint,
    required this.value,
    this.onChanged,
  });
  final String name, hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Color(0xFFF0EBF6))),
    ),
    child: SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(hint, style: const TextStyle(fontSize: 12)),
      value: value,
      activeThumbColor: qwkLime,
      activeTrackColor: qwkPurple,
      // Bike and car are always on.
      onChanged: onChanged,
    ),
  );
}
