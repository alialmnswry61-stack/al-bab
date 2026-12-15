import 'dart:async';

import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class CouriersScreen extends StatelessWidget {
  const CouriersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المناديب'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'بانتظار الموافقة'),
              Tab(text: 'المفعّلون'),
              Tab(text: 'الموقوفون والمرفوضون'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _CourierList(statuses: ['pending']),
            _CourierList(statuses: ['active']),
            _CourierList(statuses: ['suspended', 'rejected']),
          ],
        ),
      ),
    );
  }
}

class _CourierList extends StatelessWidget {
  const _CourierList({required this.statuses});
  final List<String> statuses;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Courier>>(
      stream: AlBabApi.instance.couriers(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list =
            snap.data!.where((c) => statuses.contains(c.status.name)).toList()
              ..sort((a, b) => a.name.compareTo(b.name));
        if (list.isEmpty) return const Center(child: Text('لا يوجد'));
        return ListView.separated(
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final c = list[i];
            return ListTile(
              leading: Badge(
                backgroundColor: c.online ? Colors.green : Colors.grey,
                smallSize: 14,
                child: AlBabAvatar(c.avatarPath),
              ),
              title: Text(c.name),
              subtitle: Text(
                '${c.phone} • إنذارات الأسبوع: ${c.weeklyWarnings}'
                '${c.referrerName == null ? '' : ' • مدعو من ${c.referrerName}'}',
                textDirection: TextDirection.rtl,
              ),
              trailing: Text(formatIqd(c.balance)),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CourierDetailScreen(id: c.id),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class CourierDetailScreen extends StatelessWidget {
  const CourierDetailScreen({super.key, required this.id});
  final String id;

  Future<void> _setStatus(BuildContext context, String status) =>
      runWithFeedback(
        context,
        () => AlBabApi.instance.rpc('set_account_status', {
          'p_kind': 'courier',
          'p_id': id,
          'p_status': status,
        }),
        success: 'تم',
      );

  Future<void> _topUp(BuildContext context, AppSettings settings) async {
    final amount = TextEditingController(text: '${settings.minTopUp}');
    final reference = TextEditingController();
    var method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('شحن المحفظة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'المبلغ (أقل شيء ${formatIqd(settings.minTopUp)})',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('نقداً')),
                  DropdownMenuItem(value: 'zain_cash', child: Text('زين كاش')),
                  DropdownMenuItem(value: 'qi_card', child: Text('كي كارد')),
                ],
                onChanged: (v) => setState(() => method = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reference,
                decoration: const InputDecoration(
                  labelText: 'رقم العملية (اختياري)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('شحن'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      await runWithFeedback(
        context,
        () => AlBabApi.instance.rpc('top_up_wallet', {
          'p_courier': id,
          'p_amount': int.tryParse(amount.text) ?? 0,
          'p_method': method,
          'p_reference': reference.text.trim(),
        }),
        success: 'تم الشحن',
      );
    }
  }

  Future<void> _adjust(BuildContext context) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تعديل الرصيد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amount,
              decoration: const InputDecoration(
                labelText: 'المبلغ (سالب للخصم، مثل -1000)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'السبب'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await runWithFeedback(
        context,
        () => AlBabApi.instance.rpc('adjust_wallet', {
          'p_courier': id,
          'p_amount': int.tryParse(amount.text.trim()) ?? 0,
          'p_note': note.text.trim(),
        }),
        success: 'تم التعديل',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return StreamBuilder<AppSettings>(
      stream: api.settings(),
      builder: (context, settingsSnap) {
        final settings = settingsSnap.data ?? AppSettings.fromRow(null);
        return StreamBuilder<Courier?>(
          stream: api.courier(id),
          builder: (context, snap) {
            if (snap.data == null) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            final c = snap.data!;
            return Scaffold(
              appBar: AppBar(title: Text(c.name)),
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      AlBabAvatar(c.avatarPath, size: 96),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.name,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            Text('سجّل في ${formatDateTime(c.createdAt)}'),
                            if (c.lastSeenAt != null)
                              Text('آخر ظهور: ${formatDateTime(c.lastSeenAt)}'),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'اتصال',
                        onPressed: () => callPhone(c.phone),
                        icon: const Icon(Icons.call),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(label: Text(accountStatusLabel(c.status))),
                      Chip(label: Text('الرصيد: ${formatIqd(c.balance)}')),
                      Chip(label: Text(c.online ? 'متصل' : 'غير متصل')),
                      Chip(label: Text('إنذارات الأسبوع: ${c.weeklyWarnings}')),
                      Chip(
                        label: Text(c.phone, textDirection: TextDirection.ltr),
                      ),
                      Chip(
                        avatar: const Icon(Icons.group_add, size: 18),
                        label: Text(
                          c.referrerName == null
                              ? 'مدعو من: لا أحد'
                              : 'مدعو من: ${c.referrerName} (${c.referrerPhone})',
                        ),
                      ),
                      Chip(label: Text('نقاط الدعوة: ${c.referralPoints}')),
                    ],
                  ),
                  _InvitedBy(courierId: c.id),
                  const SizedBox(height: 12),
                  _LiveRoute(courier: c),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatScreen(
                            userId: c.id,
                            title: c.name,
                            asAdmin: true,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.mail),
                      label: const Text('مراسلة المندوب'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (c.status != AccountStatus.active)
                        FilledButton(
                          onPressed: () => _setStatus(context, 'active'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(140, 44),
                          ),
                          child: const Text('تفعيل'),
                        ),
                      if (c.status == AccountStatus.pending)
                        OutlinedButton(
                          onPressed: () => _setStatus(context, 'rejected'),
                          child: const Text('رفض'),
                        ),
                      if (c.status == AccountStatus.active)
                        OutlinedButton(
                          onPressed: () => _setStatus(context, 'suspended'),
                          child: const Text('إيقاف'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => _topUp(context, settings),
                        icon: const Icon(Icons.add_card),
                        label: const Text('شحن المحفظة'),
                      ),
                      OutlinedButton(
                        onPressed: () => _adjust(context),
                        child: const Text('تعديل الرصيد'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'المستمسكات',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _Doc('البطاقة الوطنية (وجه)', c.nationalIdFrontPath),
                      _Doc('البطاقة الوطنية (ظهر)', c.nationalIdBackPath),
                      _Doc('بطاقة السكن', c.residenceCardPath),
                      if (c.photoPath != null)
                        _Doc('الصورة الشخصية الحالية', c.photoPath),
                      _Doc('سيلفي التسجيل (للهوية)', c.selfiePath),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'التعهد',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(c.pledgeText),
                  Text('وُقّع في: ${formatDateTime(c.pledgeSignedAt)}'),
                  const SizedBox(height: 8),
                  _Doc('التوقيع', c.signaturePath),
                  const SizedBox(height: 24),
                  Text(
                    'طلبات المندوب',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  StreamBuilder<List<DeliveryOrder>>(
                    stream: api.courierOrders(id),
                    builder: (context, os) {
                      final orders = os.data ?? const <DeliveryOrder>[];
                      if (orders.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('لا توجد طلبات'),
                        );
                      }
                      final delivered = orders
                          .where((o) => o.status == OrderStatus.delivered)
                          .length;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${orders.length} طلب، منها $delivered تم توصيلها',
                          ),
                          for (final o in orders.take(30))
                            ListTile(
                              dense: true,
                              title: Text('${o.merchantName} ← ${o.zoneName}'),
                              subtitle: Text(
                                '${orderStatusLabel(o.status)} • ${formatDateTime(o.createdAt)}',
                              ),
                              trailing: Text(formatIqd(o.deliveryFee)),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'حركات المحفظة',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  StreamBuilder<List<WalletTx>>(
                    stream: api.walletTransactions(id),
                    builder: (context, tx) => Column(
                      children: [
                        for (final t in tx.data ?? const <WalletTx>[])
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
                              '${formatIqd(t.amount)}  →  ${formatIqd(t.balanceAfter)}',
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _Doc extends StatelessWidget {
  const _Doc(this.label, this.path);
  final String label;
  final String? path;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label), StorageImage(path, height: 150)],
      ),
    );
  }
}

/// Couriers that this courier invited.
class _InvitedBy extends StatelessWidget {
  const _InvitedBy({required this.courierId});
  final String courierId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Courier>>(
      stream: AlBabApi.instance.couriers(),
      builder: (context, snap) {
        final invited = (snap.data ?? const <Courier>[])
            .where((c) => c.referredBy == courierId)
            .toList();
        if (invited.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'دعا ${invited.length}: '
            '${invited.map((c) => '${c.name} (${accountStatusLabel(c.status)})').join('، ')}',
          ),
        );
      },
    );
  }
}

/// Live position and today's route of a courier, refreshed every 15 seconds.
class _LiveRoute extends StatefulWidget {
  const _LiveRoute({required this.courier});
  final Courier courier;

  @override
  State<_LiveRoute> createState() => _LiveRouteState();
}

class _LiveRouteState extends State<_LiveRoute> {
  List<TrailPoint> _trail = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    try {
      final t = await AlBabApi.instance.courierTrail(
        widget.courier.id,
        since: DateTime(now.year, now.month, now.day),
      );
      if (mounted) setState(() => _trail = t);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.courier;
    final here = c.location ?? (_trail.isEmpty ? null : _trail.last.point);
    if (here == null) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Text('لا يوجد موقع للمندوب بعد'),
      );
    }
    // A separate line for each order, so the routes of different deliveries
    // are not joined.
    final lines = <List<LatLngPoint>>[];
    String? current = '-';
    for (final p in _trail) {
      if (lines.isEmpty || p.orderId != current) {
        lines.add([]);
        current = p.orderId;
      }
      lines.last.add(p.point);
    }
    final seen = c.locationAt ?? c.lastSeenAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'الموقع المباشر وخط السير اليوم',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          'آخر تحديث: ${formatDateTime(seen)}'
          '${c.activeOrderId != null ? ' • في توصيل الآن' : ''}',
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 300,
          child: AlBabMap(
            key: ValueKey(c.id),
            center: here,
            zoom: 14,
            lines: [
              for (final l in lines)
                if (l.length > 1) l,
            ],
            pins: [
              MapPin(
                here,
                color: c.activeOrderId == null
                    ? Colors.green.shade700
                    : Colors.blue,
                icon: Icons.delivery_dining,
                label: c.name,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
