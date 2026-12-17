import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'navigate_sheet.dart';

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

  Future<void> _pickedUp(BuildContext context, DeliveryOrder o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          o.isPersonal ? 'حمّلت واستلمت الأجرة؟' : 'استلمت الطلب من المحل؟',
        ),
        content: Text(
          o.isPersonal
              ? 'تأكد أنك حمّلت الأغراض واستلمت الأجرة ${formatIqd(o.deliveryFee)} نقداً من ${o.merchantName}.'
              : 'تأكد أنك استلمت الطلب من ${o.merchantName} ودفعت ${formatIqd(o.itemsPrice)}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('ليس بعد'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            child: const Text('نعم استلمت'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await runWithFeedback(
        context,
        () => AlBabApi.instance.rpc('mark_picked_up', {'p_order': o.id}),
        success: o.isPersonal
            ? 'توجّه الآن إلى مكان التوصيل'
            : 'توجّه الآن إلى الزبون',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return StreamBuilder<DeliveryOrder?>(
      stream: api.order(orderId),
      builder: (context, snap) {
        if (snap.data == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('الطلب الحالي')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final o = snap.data!;
        final theme = Theme.of(context);
        // Where the courier is heading now: the shop until pickup (and when
        // bringing a refused order back), then the customer.
        final toCustomer = o.status == OrderStatus.picked_up;
        final target = toCustomer ? o.zoneCenter : o.merchantLocation;
        final p = o.isPersonal;
        final (title, stepLabel) = switch (o.status) {
          OrderStatus.accepted => (
            p ? 'اذهب إلى مكان الاستلام' : 'اذهب إلى المحل',
            'الخطوة 1 من 2',
          ),
          OrderStatus.picked_up => (
            p ? 'أوصل الأغراض إلى ${o.zoneName}' : 'أوصل الطلب إلى الزبون',
            'الخطوة 2 من 2',
          ),
          OrderStatus.refused => ('أعد الطلب إلى المحل', 'إرجاع'),
          _ => (orderStatusLabel(o.status), ''),
        };
        final done = switch (o.status) {
          OrderStatus.accepted ||
          OrderStatus.picked_up ||
          OrderStatus.refused => false,
          _ => true,
        };

        return Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ListView(
            padding: EdgeInsets.zero,
            children: [
              if (target != null && !done)
                SizedBox(
                  height: 260,
                  child: _TargetMap(
                    key: ValueKey('${o.status}'),
                    target: target,
                    isShop: !toCustomer,
                    label: toCustomer
                        ? o.zoneName
                        : (p ? o.pickupName : o.merchantName),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (stepLabel.isNotEmpty)
                      Text(stepLabel, style: theme.textTheme.labelLarge),
                    Text(title, style: theme.textTheme.headlineSmall),
                    const SizedBox(height: 12),
                    if (target != null && !done)
                      FilledButton.icon(
                        onPressed: () => chooseNavigation(
                          context,
                          target,
                          toCustomer
                              ? 'منطقة الزبون'
                              : (p ? o.pickupName : o.merchantName),
                        ),
                        icon: const Icon(Icons.navigation),
                        label: Text(
                          toCustomer
                              ? 'الطريق إلى منطقة التوصيل'
                              : (p
                                    ? 'الطريق إلى مكان الاستلام'
                                    : 'الطريق إلى المحل'),
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (p) ..._personalInfo(context, o, toCustomer),
                    if (!p && !toCustomer) ..._shopInfo(o),
                    if (!p && toCustomer) ..._customerInfo(context, o),
                    if (o.notes.isNotEmpty)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.notes),
                        title: const Text('ملاحظات'),
                        subtitle: Text(o.notes),
                      ),
                    if (o.receiptPhotoPath != null && !toCustomer) ...[
                      const SizedBox(height: 8),
                      StorageImage(o.receiptPhotoPath, height: 200),
                    ],
                    const SizedBox(height: 16),
                    if (o.status == OrderStatus.accepted)
                      FilledButton.icon(
                        onPressed: () => _pickedUp(context, o),
                        icon: const Icon(Icons.shopping_bag),
                        label: Text(
                          p ? 'حمّلت واستلمت الأجرة' : 'استلمت الطلب من المحل',
                        ),
                      ),
                    if (toCustomer) ...[
                      FilledButton.icon(
                        onPressed: () => runWithFeedback(
                          context,
                          () => api.rpc('mark_delivered', {'p_order': o.id}),
                          success: 'أحسنت! تم التوصيل',
                        ),
                        icon: const Icon(Icons.check_circle),
                        label: const Text('تم التوصيل'),
                      ),
                      const SizedBox(height: 8),
                      if (!p)
                        OutlinedButton(
                          onPressed: () => _refuse(context, o),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          child: const Text('الزبون رفض الطلب'),
                        ),
                    ],
                    if (o.status == OrderStatus.refused)
                      const Text(
                        'أعد الطلب إلى المحل واستلم المبلغ الذي دفعته. سيُغلق الطلب عندما يؤكد صاحب المحل الاستلام.',
                        textAlign: TextAlign.center,
                      ),
                    if (done)
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('رجوع للخريطة'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Personal request: the person who asked (pays at loading), where to
  /// load and where to unload.
  List<Widget> _personalInfo(
    BuildContext context,
    DeliveryOrder o,
    bool toDropOff,
  ) => [
    Card(
      child: ListTile(
        leading: const Icon(Icons.person, size: 36),
        title: Text(o.merchantName),
        subtitle: Text(o.merchantPhone, textDirection: TextDirection.ltr),
        trailing: IconButton.filled(
          icon: const Icon(Icons.call),
          onPressed: () => callPhone(o.merchantPhone),
        ),
      ),
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.trip_origin, color: Colors.green),
      title: Text('الاستلام: ${o.pickupName}'),
      subtitle: o.pickupAddress.isEmpty ? null : Text(o.pickupAddress),
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.place, color: Colors.red),
      title: Text('التوصيل: ${o.zoneName}'),
      subtitle: o.customerAddress.isEmpty ? null : Text(o.customerAddress),
    ),
    if (o.customerPhone != o.merchantPhone)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.person_pin_circle),
        title: const Text('رقم المستلم'),
        subtitle: Text(o.customerPhone, textDirection: TextDirection.ltr),
        trailing: IconButton(
          icon: const Icon(Icons.call),
          onPressed: () => callPhone(o.customerPhone),
        ),
      ),
    if (o.service == 'passengers')
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.groups),
        title: Text('عدد الركاب: ${o.passengers ?? 1}'),
      ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.payments),
      title: Text(
        toDropOff
            ? 'الأجرة (استلمتها عند التحميل)'
            : 'تستلم الأجرة نقداً عند التحميل',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      trailing: Text(
        formatIqd(o.deliveryFee),
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
      ),
    ),
  ];

  List<Widget> _shopInfo(DeliveryOrder o) => [
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.store),
      title: Text(o.merchantName),
      subtitle: Text(o.merchantPhone, textDirection: TextDirection.ltr),
      trailing: IconButton(
        icon: const Icon(Icons.call),
        onPressed: () => callPhone(o.merchantPhone),
      ),
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.payments),
      title: const Text('تدفع للمحل عند الاستلام'),
      trailing: Text(
        formatIqd(o.itemsPrice),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.place),
      title: Text('التوصيل بعدها إلى ${o.zoneName}'),
      trailing: Text(formatIqd(o.deliveryFee)),
    ),
  ];

  List<Widget> _customerInfo(BuildContext context, DeliveryOrder o) => [
    Card(
      child: ListTile(
        leading: const Icon(Icons.person_pin_circle, size: 36),
        title: Text(
          o.customerPhone,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        subtitle: Text(
          [
            'المنطقة: ${o.zoneName}',
            if (o.customerAddress.isNotEmpty) 'العنوان: ${o.customerAddress}',
          ].join('\n'),
        ),
        trailing: IconButton.filled(
          icon: const Icon(Icons.call),
          onPressed: () => callPhone(o.customerPhone),
        ),
      ),
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.payments),
      title: const Text(
        'تستلم من الزبون',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        'سعر الطلب ${formatIqd(o.itemsPrice)} + التوصيل ${formatIqd(o.deliveryFee)}',
      ),
      trailing: Text(
        formatIqd(o.totalForCustomer),
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
      ),
    ),
  ];
}

/// Map of where to go now, with the courier's own position when available.
class _TargetMap extends StatefulWidget {
  const _TargetMap({
    super.key,
    required this.target,
    required this.isShop,
    required this.label,
  });
  final LatLngPoint target;
  final bool isShop;
  final String label;

  @override
  State<_TargetMap> createState() => _TargetMapState();
}

class _TargetMapState extends State<_TargetMap> {
  LatLngPoint? _me;

  @override
  void initState() {
    super.initState();
    currentPosition().then((p) {
      if (mounted && p != null) setState(() => _me = p);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlBabMap(
      key: ValueKey(_me == null),
      center: widget.target,
      zoom: 14,
      pins: [
        MapPin(
          widget.target,
          color: widget.isShop ? Colors.orange.shade800 : Colors.red,
          icon: widget.isShop ? Icons.storefront : Icons.person_pin_circle,
          label: widget.label,
        ),
        if (_me != null)
          MapPin(
            _me!,
            color: Colors.blue,
            icon: Icons.delivery_dining,
            label: 'أنا',
          ),
      ],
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
                  title: Text(
                    o.isPersonal
                        ? '${o.pickupName} ← ${o.zoneName} (شخصي)'
                        : '${o.merchantName} ← ${o.zoneName}',
                  ),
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
