import 'dart:async';

import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
              Tab(text: 'جدد وللمراجعة'),
              Tab(text: 'المفعّلون'),
              Tab(text: 'الموقوفون والمرفوضون'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _CourierList(filter: needsReview),
            _CourierList(filter: _active),
            _CourierList(filter: _stopped),
          ],
        ),
      ),
    );
  }
}

/// New signups the admin hasn't looked at yet, and accounts waiting for
/// approval or for the corrections the admin asked for.
bool needsReview(Courier c) =>
    !c.reviewed ||
    c.pendingPhotoPath != null ||
    c.status == AccountStatus.pending ||
    c.status == AccountStatus.needs_changes;
bool _active(Courier c) => c.status == AccountStatus.active;
bool _stopped(Courier c) =>
    c.status == AccountStatus.suspended || c.status == AccountStatus.rejected;

class _CourierList extends StatelessWidget {
  const _CourierList({required this.filter});
  final bool Function(Courier) filter;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Courier>>(
      stream: AlBabApi.instance.couriers(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snap.data!.where(filter).toList()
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
              title: Row(
                children: [
                  Flexible(child: Text(c.name)),
                  if (c.featured) ...[
                    const SizedBox(width: 6),
                    const FeaturedBadge(small: true),
                  ],
                  if (c.pendingPhotoPath != null) ...[
                    const SizedBox(width: 6),
                    const Chip(label: Text('صورة جديدة')),
                  ],
                ],
              ),
              subtitle: Text(
                '${vehicleEmoji[c.vehicleType] ?? ''} ${vehicleLabel(c.vehicleType)} • '
                '${c.phone} • إنذارات الأسبوع: ${c.weeklyWarnings}'
                '${c.referrerName == null ? '' : ' • مدعو من ${c.referrerName}'}',
                textDirection: TextDirection.rtl,
              ),
              trailing: !c.reviewed
                  ? const Chip(label: Text('جديد'))
                  : c.status == AccountStatus.active
                  ? Text(formatIqd(c.balance))
                  : Chip(label: Text(accountStatusLabel(c.status))),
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

  Future<void> _markReviewed(BuildContext context) => runWithFeedback(
    context,
    () => AlBabApi.instance.rpc('mark_account_reviewed', {
      'p_kind': 'courier',
      'p_id': id,
    }),
    success: 'تم تسجيل المراجعة',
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
                  if (c.featured)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FeaturedBadge(label: 'مندوب مميز'),
                      ),
                    ),
                  if (c.pendingPhotoPath != null)
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'صورة جديدة بانتظار موافقتك '
                              '(${formatDateTime(c.pendingPhotoAt)})',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _Doc('الصورة الحالية', c.avatarPath),
                                _Doc(
                                  'الصورة الجديدة (حية)',
                                  c.pendingPhotoPath,
                                ),
                                _Doc(
                                  'صورة البطاقة الوطنية',
                                  c.nationalIdFrontPath,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            // Expanded: the theme's full-width buttons need a
                            // bounded width inside a Row.
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: () =>
                                        _reviewPhoto(context, c, true),
                                    icon: const Icon(Icons.check),
                                    label: const Text('موافقة واعتماد الصورة'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () =>
                                        _reviewPhoto(context, c, false),
                                    icon: const Icon(Icons.close),
                                    label: const Text('رفض'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(label: Text(accountStatusLabel(c.status))),
                      ActionChip(
                        avatar: Text(vehicleEmoji[c.vehicleType] ?? '🚘'),
                        label: Text(
                          [
                            vehicleLabel(c.vehicleType),
                            if (c.vehiclePlate != null)
                              'لوحة ${c.vehiclePlate}',
                            if (c.vehicleCapacity != null) c.vehicleCapacity!,
                          ].join(' • '),
                        ),
                        tooltip: 'تغيير نوع العجلة',
                        onPressed: () => _changeVehicle(context, c),
                      ),
                      if (!c.reviewed)
                        const Chip(
                          avatar: Icon(Icons.fiber_new, size: 18),
                          label: Text('لم تتم مراجعته بعد'),
                        ),
                      Chip(
                        avatar: const Icon(Icons.badge, size: 18),
                        label: Text(
                          'البطاقة الوطنية: ${c.nationalIdNumber ?? '-'}',
                        ),
                      ),
                      Chip(
                        avatar: const Icon(Icons.home_work, size: 18),
                        label: Text(
                          'بطاقة السكن: ${c.residenceCardNumber ?? '-'}',
                        ),
                      ),
                      Chip(
                        avatar: const Icon(Icons.email, size: 18),
                        label: Text(c.email ?? 'لم يضف بريداً'),
                      ),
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
                  if (c.status == AccountStatus.needs_changes)
                    Card(
                      color: Colors.orange.shade50,
                      child: ListTile(
                        leading: const Icon(Icons.edit_note),
                        title: const Text('طلبت منه التعديل:'),
                        subtitle: Text(c.statusNote),
                      ),
                    ),
                  if (c.deletionRequestedAt != null)
                    Card(
                      color: Colors.red.shade50,
                      child: ListTile(
                        leading: const Icon(
                          Icons.delete_forever,
                          color: Colors.red,
                        ),
                        title: Text(
                          'طلب حذف حسابه في ${formatDateTime(c.deletionRequestedAt)}',
                        ),
                        subtitle: const Text(
                          'سوِّ رصيده أولاً، ثم احذف بياناته.',
                        ),
                        trailing: c.name == 'حساب محذوف'
                            ? const Text('تم الحذف')
                            : FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.red,
                                ),
                                onPressed: () =>
                                    eraseAccount(context, 'courier', c.id),
                                child: const Text('حذف البيانات'),
                              ),
                      ),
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
                      if (!c.reviewed)
                        FilledButton.icon(
                          onPressed: () => _markReviewed(context),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.green.shade700,
                            minimumSize: const Size(140, 44),
                          ),
                          icon: const Icon(Icons.verified),
                          label: const Text('تمت المراجعة، كل شيء صحيح'),
                        ),
                      if (c.status == AccountStatus.active ||
                          c.status == AccountStatus.pending)
                        OutlinedButton.icon(
                          onPressed: () =>
                              requestChanges(context, 'courier', c.id),
                          icon: const Icon(Icons.edit_note),
                          label: const Text('طلب تعديل'),
                        ),
                      if (c.status != AccountStatus.active)
                        FilledButton(
                          onPressed: () => _setStatus(context, 'active'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(140, 44),
                          ),
                          child: const Text('تفعيل'),
                        ),
                      if (c.status == AccountStatus.pending ||
                          c.status == AccountStatus.needs_changes ||
                          !c.reviewed)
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
                  _SmartCheck(c.docCheck),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _Doc('البطاقة الوطنية (وجه)', c.nationalIdFrontPath),
                      _Doc('السيلفي الحي (قارنه بصورة البطاقة)', c.selfiePath),
                      _Doc('البطاقة الوطنية (ظهر)', c.nationalIdBackPath),
                      _Doc('بطاقة السكن (وجه)', c.residenceCardPath),
                      if (c.residenceCardBackPath != null)
                        _Doc('بطاقة السكن (ظهر)', c.residenceCardBackPath),
                      if (c.drivingLicencePath != null)
                        _Doc('إجازة السوق', c.drivingLicencePath),
                      if (c.vehicleRegistrationPath != null)
                        _Doc('سنوية العجلة', c.vehicleRegistrationPath),
                      if (c.vehiclePhotoPath != null)
                        _Doc('صورة العجلة واللوحة', c.vehiclePhotoPath),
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

/// What the smart checker on the courier's phone found at signup.
/// Admin moves a courier to another vehicle type.
Future<void> _changeVehicle(BuildContext context, Courier c) async {
  final code = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('نوع عجلة المندوب'),
      children: [
        for (final v in const ['bike', 'car', 'stuta', 'kia'])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, v),
            child: Text(
              '${vehicleEmoji[v]} ${vehicleLabel(v)}'
              '${v == c.vehicleType ? '  (الحالي)' : ''}',
              style: const TextStyle(fontSize: 18),
            ),
          ),
      ],
    ),
  );
  if (code == null || code == c.vehicleType || !context.mounted) return;
  await runWithFeedback(
    context,
    () => AlBabApi.instance.rpc('set_courier_vehicle', {
      'p_courier': c.id,
      'p_vehicle': code,
    }),
    success: 'تم تغيير نوع العجلة',
  );
}

class _SmartCheck extends StatelessWidget {
  const _SmartCheck(this.check);
  final Map<String, dynamic> check;

  @override
  Widget build(BuildContext context) {
    if (check.isEmpty) {
      return const Card(
        child: ListTile(
          leading: Icon(Icons.help_outline),
          title: Text('المدقق الذكي'),
          subtitle: Text('سجّل قبل إضافة المدقق الذكي. راجع الصور بنفسك.'),
        ),
      );
    }
    Widget row(String key, String ok, String bad) {
      final passed = check[key] == true;
      return ListTile(
        dense: true,
        leading: Icon(
          passed ? Icons.check_circle : Icons.cancel,
          color: passed ? Colors.green : Colors.red,
        ),
        title: Text(passed ? ok : bad),
      );
    }

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'المدقق الذكي (على هاتف المندوب)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          row(
            'liveness',
            'السيلفي حي: ابتسم ورمش أمام الكاميرا',
            'لم يجتز فحص السيلفي الحي',
          ),
          row(
            'cards_ok',
            'الصور الثلاث بطاقات حقيقية الشكل',
            'صورة بطاقة أو أكثر لم تُعرف كبطاقة',
          ),
          row(
            'nid_matches',
            'الرقم الوطني المقروء من البطاقة يطابق المكتوب',
            'الرقم الوطني لم يُقرأ من البطاقة أو لا يطابق',
          ),
          row(
            'rid_matches',
            'رقم بطاقة السكن مقروء ومطابق',
            'رقم بطاقة السكن لم يُقرأ (طبيعي إذا كان بالعربي)',
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'قارن وجه السيلفي بصورة البطاقة بنفسك. المدقق لا يستطيع إثبات أن '
              'البطاقة أصلية.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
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

/// Asks a courier or shop to correct their information (with a note that
/// they see in their app). Their account is paused until they send it again.
Future<void> requestChanges(
  BuildContext context,
  String kind,
  String id,
) async {
  final note = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('طلب تعديل المعلومات'),
      content: TextField(
        controller: note,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'ما المطلوب تعديله؟',
          hintText: 'مثلاً: صورة بطاقة السكن غير واضحة، أعد تصويرها',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('إرسال'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await runWithFeedback(
    context,
    () => AlBabApi.instance.rpc('request_account_changes', {
      'p_kind': kind,
      'p_id': id,
      'p_note': note.text.trim(),
    }),
    success: 'تم إرسال طلب التعديل',
  );
}

/// Erases a courier's or shop's data after they asked to delete the account:
/// removes their uploaded files, then their personal details.
Future<void> eraseAccount(BuildContext context, String kind, String id) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('حذف بيانات الحساب نهائياً؟'),
      content: const Text(
        'تُحذف الصور والمستمسكات والرسائل والاسم والهاتف. تبقى الطلبات '
        'وسجل المحفظة للحسابات بدون اسم. لا يمكن التراجع.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('حذف نهائي'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await runWithFeedback(context, () async {
    final bucket = Supabase.instance.client.storage.from('uploads');
    final paths = <String>[];
    Future<void> collect(String folder) async {
      for (final f in await bucket.list(path: folder)) {
        final path = '$folder/${f.name}';
        if (f.id == null) {
          await collect(path); // a sub-folder, such as receipts
        } else {
          paths.add(path);
        }
      }
    }

    await collect(id);
    if (paths.isNotEmpty) await bucket.remove(paths);
    await AlBabApi.instance.rpc('erase_account', {'p_kind': kind, 'p_id': id});
  }, success: 'تم حذف بيانات الحساب');
}

Future<void> _reviewPhoto(BuildContext context, Courier c, bool approve) =>
    runWithFeedback(
      context,
      () => AlBabApi.instance.rpc('review_photo_change', {
        'p_courier': c.id,
        'p_approve': approve,
      }),
      success: approve ? 'تم اعتماد الصورة الجديدة' : 'تم رفض الصورة',
    );
