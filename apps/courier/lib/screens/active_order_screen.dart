import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'navigate_sheet.dart';

/// Steps of an accepted order: go to merchant -> pay & pick up -> deliver
/// (or customer refused -> bring it back). A trip with several orders is
/// delivered one customer at a time: at each customer the courier saves
/// where they are (GPS or an area), which sets that customer's fee.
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
              : o.isTrip
              ? 'تأكد أنك استلمت ${o.orderCount} طلبات من ${o.merchantName} ودفعت ${formatIqd(o.itemsPrice)}.'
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
        final trip = o.isTrip && toCustomer;
        final target = trip
            ? null
            : toCustomer
            ? o.zoneCenter
            : o.merchantLocation;
        final p = o.isPersonal;
        final (title, stepLabel) = switch (o.status) {
          OrderStatus.accepted => (
            p ? 'اذهب إلى مكان الاستلام' : 'اذهب إلى المحل',
            'الخطوة 1 من 2',
          ),
          OrderStatus.picked_up when o.isTrip => (
            'أوصل الطلبات إلى الزبائن',
            'الطلب ${o.stops.length + 1} من ${o.orderCount}',
          ),
          OrderStatus.picked_up => (
            p ? 'أوصل الأغراض إلى ${o.zoneName}' : 'أوصل الطلب إلى الزبون',
            'الخطوة 2 من 2',
          ),
          OrderStatus.refused when o.isTrip => (
            'أعد الطلبات المرفوضة إلى المحل',
            'إرجاع',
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
                    if (!p && toCustomer && !o.isTrip)
                      ..._customerInfo(context, o),
                    if (o.isTrip) ..._tripStops(o),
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
                    if (trip)
                      FilledButton.icon(
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => _StopSheet(order: o),
                        ),
                        icon: const Icon(Icons.person_pin_circle),
                        label: const Text('وصلت إلى زبون'),
                      ),
                    if (toCustomer && !o.isTrip) ...[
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

  /// Customers of the trip handled so far.
  List<Widget> _tripStops(DeliveryOrder o) => [
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.inventory_2),
      title: Text('${o.orderCount} طلبات'),
      subtitle: Text(
        'سُلّم ${o.deliveredCount}، باقي ${o.stopsLeft} • أجورك حتى الآن ${formatIqd(o.deliveryFee)}',
      ),
    ),
    for (final st in o.stops)
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(radius: 14, child: Text('${st.n}')),
        title: Text(
          [st.statusLabel, if (st.zoneName.isNotEmpty) st.zoneName].join(' • '),
        ),
        subtitle: st.reason != null ? Text(st.reason!) : null,
        trailing: st.delivered ? Text(formatIqd(st.fee)) : null,
      ),
  ];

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
    if (o.isTrip)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.inventory_2),
        title: Text('تستلم ${o.orderCount} طلبات وتوصلها بالتدريج'),
        subtitle: const Text(
          'عند كل زبون اضغط "وصلت إلى زبون" فيُحفظ موقعه وتظهر أجرتك منه.',
        ),
      )
    else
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

/// At one customer of a trip: the place is the courier's GPS position (or
/// an area picked from the list); the fee follows from its distance to the
/// shop. Then delivered or refused.
class _StopSheet extends StatefulWidget {
  const _StopSheet({required this.order});
  final DeliveryOrder order;

  @override
  State<_StopSheet> createState() => _StopSheetState();
}

class _StopSheetState extends State<_StopSheet> {
  final _phone = TextEditingController();
  LatLngPoint? _here;
  Zone? _zone;
  bool _locating = true;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await currentPosition();
    if (mounted) {
      setState(() {
        _here = p;
        _locating = false;
      });
    }
  }

  Future<void> _pickZone() async {
    final zones = await AlBabApi.instance.zones().first;
    if (!mounted) return;
    final shop = widget.order.merchantLocation;
    final sorted = [...zones];
    final from = _here ?? shop;
    if (from != null) {
      double d(Zone z) =>
          z.center == null ? double.infinity : distanceKm(from, z.center!);
      sorted.sort((a, b) => d(a).compareTo(d(b)));
    }
    var query = '';
    final z = await showModalBottomSheet<Zone>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final shown = sorted
              .where((z) => query.isEmpty || z.name.contains(query))
              .toList();
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.8,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'ابحث عن منطقة الزبون',
                    ),
                    onChanged: (v) => setSheet(() => query = v.trim()),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, i) => ListTile(
                      leading: const Icon(Icons.place_outlined),
                      title: Text(shown[i].name),
                      onTap: () => Navigator.pop(context, shown[i]),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (z != null && mounted) setState(() => _zone = z);
  }

  Future<void> _delivered() async {
    final o = widget.order;
    final nav = Navigator.of(context);
    final ok = await runWithFeedback(
      context,
      () => AlBabApi.instance.rpc('deliver_stop', {
        'p_order': o.id,
        'p_lat': _zone == null ? _here?.lat : null,
        'p_lng': _zone == null ? _here?.lng : null,
        'p_zone_id': _zone?.id,
        'p_customer_phone': _phone.text.trim().isEmpty
            ? null
            : normalizeIraqiPhone(_phone.text) ?? _phone.text.trim(),
      }),
      success: o.stopsLeft <= 1 ? 'أحسنت! وصّلت كل الطلبات' : 'تم التسليم',
    );
    if (ok) nav.pop();
  }

  Future<void> _refused() async {
    final reason = TextEditingController();
    final yes = await showDialog<bool>(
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
    if (yes != true || reason.text.trim().isEmpty || !mounted) return;
    final nav = Navigator.of(context);
    final ok = await runWithFeedback(
      context,
      () => AlBabApi.instance.rpc('refuse_stop', {
        'p_order': widget.order.id,
        'p_reason': reason.text.trim(),
        'p_lat': _here?.lat,
        'p_lng': _here?.lng,
      }),
      success: 'احتفظ بالطلب وأرجعه للمحل بعد انتهاء الرحلة',
    );
    if (ok) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final theme = Theme.of(context);
    final place = _zone?.center ?? _here;
    return StreamBuilder<AppSettings>(
      stream: AlBabApi.instance.settings(),
      builder: (context, snap) {
        final settings = snap.data ?? AppSettings.fromRow(null);
        final fee = (place != null && o.merchantLocation != null)
            ? settings.feeForVehicle(
                distanceKm(o.merchantLocation!, place),
                o.vehicleType,
              )
            : null;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'الزبون ${o.stops.length + 1} من ${o.orderCount}',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _zone != null ? Icons.place : Icons.my_location,
                  ),
                  title: Text(
                    _zone != null
                        ? 'موقع الزبون: ${_zone!.name}'
                        : _locating
                        ? 'جاري تحديد موقعك...'
                        : _here == null
                        ? 'تعذر تحديد موقعك، اختر منطقة الزبون'
                        : 'موقع الزبون: مكانك الحالي',
                  ),
                  trailing: _locating
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                ),
                TextButton.icon(
                  onPressed: _pickZone,
                  icon: const Icon(Icons.search),
                  label: Text(
                    _zone == null
                        ? 'اختر منطقة الزبون بدل موقعي'
                        : 'تغيير المنطقة',
                  ),
                ),
                if (_zone != null && _here != null)
                  TextButton(
                    onPressed: () => setState(() => _zone = null),
                    child: const Text('استخدم مكاني الحالي'),
                  ),
                if (fee != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'أجرة التوصيل لهذا الزبون: ${formatIqd(fee)}\n'
                        'تستلم منه سعر طلبه المكتوب على الوصل + ${formatIqd(fee)}',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                if (place != null && fee == null)
                  const Text(
                    'هذا الموقع خارج نطاق التوصيل، اختر منطقة الزبون من القائمة',
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رقم الزبون (اختياري)',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: fee == null ? null : _delivered,
                  icon: const Icon(Icons.check_circle),
                  label: const Text('سلّمت الطلب لهذا الزبون'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _refused,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: const Text('الزبون رفض الطلب'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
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
                        : o.isTrip
                        ? '${o.merchantName} • ${o.orderCount} طلبات'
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
