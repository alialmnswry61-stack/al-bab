import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'order_screen.dart';
import 'register_screen.dart';
import 'shop_settings_screen.dart';

/// First screen of a new account: a shop (تجاري) or a person (شخصي).
/// While the admin keeps personal accounts off, it is the shop sign-up.
class AccountTypeScreen extends StatelessWidget {
  const AccountTypeScreen({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<AppSettings>(
    stream: AlBabApi.instance.settings(),
    builder: (context, snap) {
      if (!snap.hasData) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return snap.data!.personalEnabled
          ? const _AccountTypeChooser()
          : const RegisterMerchantScreen();
    },
  );
}

class _AccountTypeChooser extends StatefulWidget {
  const _AccountTypeChooser();

  @override
  State<_AccountTypeChooser> createState() => _AccountTypeScreenState();
}

class _AccountTypeScreenState extends State<_AccountTypeChooser> {
  String? _type;

  @override
  Widget build(BuildContext context) {
    if (_type == 'business') {
      return RegisterMerchantScreen(
        onCancel: () => setState(() => _type = null),
      );
    }
    if (_type == 'personal') {
      return PersonalRegisterScreen(
        onCancel: () => setState(() => _type = null),
      );
    }
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('اختر نوع حسابك'),
        actions: [
          IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Center(child: QwkWordmark(height: 56)),
          const SizedBox(height: 24),
          _TypeCard(
            icon: Icons.storefront,
            title: 'حساب تجاري',
            text: 'لأصحاب المحلات والمطاعم: ترسل طلبات زبائنك مع مندوب.',
            onTap: () => setState(() => _type = 'business'),
          ),
          const SizedBox(height: 16),
          _TypeCard(
            icon: Icons.person,
            title: 'حساب شخصي',
            text:
                'لاستخدامك الشخصي: اطلب مندوباً '
                'لنقل أغراضك من مكان إلى مكان.',
            onTap: () => setState(() => _type = 'personal'),
          ),
          const SizedBox(height: 16),
          Text(
            'لا يمكن تغيير نوع الحساب بعد التسجيل.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: scheme.primary,
                child: Icon(icon, size: 34, color: qwkLime),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(text, style: const TextStyle(height: 1.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Personal sign-up: just the name (the phone comes from the login).
class PersonalRegisterScreen extends StatefulWidget {
  const PersonalRegisterScreen({super.key, this.onCancel});
  final VoidCallback? onCancel;

  @override
  State<PersonalRegisterScreen> createState() => _PersonalRegisterScreenState();
}

class _PersonalRegisterScreenState extends State<PersonalRegisterScreen> {
  final _name = TextEditingController();

  Future<void> _submit() async {
    if (_name.text.trim().length < 3) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اكتب اسمك')));
      return;
    }
    await runWithFeedback(
      context,
      () => AlBabApi.instance.rpc('register_personal', {
        'p_name': _name.text.trim(),
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('حساب شخصي'),
        leading: widget.onCancel == null
            ? null
            : IconButton(
                onPressed: widget.onCancel,
                icon: const Icon(Icons.arrow_forward),
              ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            controller: _name,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'اسمك',
              prefixIcon: Icon(Icons.person),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _submit, child: const Text('إنشاء الحساب')),
        ],
      ),
    );
  }
}

/// Home of a personal account: "اطلب مندوب" and the person's requests.
class PersonalHomeScreen extends StatelessWidget {
  const PersonalHomeScreen({super.key, required this.merchant});
  final Merchant merchant;

  void _go(BuildContext context, Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('أهلاً ${merchant.name}'),
        actions: [
          StreamBuilder<List<ChatMessage>>(
            stream: AlBabApi.instance.messages(merchant.id),
            builder: (context, snap) {
              final unread = (snap.data ?? const <ChatMessage>[])
                  .where((m) => !m.fromUser && !m.readByUser)
                  .length;
              return IconButton(
                tooltip: 'الدعم والرسائل',
                onPressed: () => _go(
                  context,
                  ChatScreen(
                    userId: merchant.id,
                    title: 'المساعدة والرسائل',
                    intro: 'اكتب للإدارة أي مشكلة أو سؤال وسيصلك الرد هنا.',
                  ),
                ),
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text('$unread'),
                  child: const Icon(Icons.support_agent),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'الإعدادات',
            onPressed: () =>
                _go(context, ShopSettingsScreen(merchantId: merchant.id)),
            icon: const Icon(Icons.settings),
          ),
          IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Material(
              borderRadius: BorderRadius.circular(22),
              elevation: 6,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () =>
                    _go(context, RequestCourierScreen(merchant: merchant)),
                child: Ink(
                  height: 110,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [scheme.primary, scheme.tertiary],
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 18),
                      const Text('🚚', style: TextStyle(fontSize: 48)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'اطلب مندوب',
                              style: TextStyle(
                                color: scheme.onPrimary,
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            StreamBuilder<List<VehicleType>>(
                              stream: AlBabApi.instance.vehicleTypes(),
                              builder: (context, snap) => Text(
                                (snap.data ?? const <VehicleType>[])
                                    .map((v) => v.name)
                                    .join(' • '),
                                style: TextStyle(color: scheme.onPrimary),
                              ),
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
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'طلباتي',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<DeliveryOrder>>(
              stream: AlBabApi.instance.merchantOrders(merchant.id),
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
                if (orders.isEmpty) {
                  return const Center(
                    child: Text('لا توجد طلبات بعد. اضغط "اطلب مندوب".'),
                  );
                }
                return ListView.separated(
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final o = orders[i];
                    return ListTile(
                      leading: Text(
                        vehicleEmoji[o.vehicleType] ?? '📦',
                        style: const TextStyle(fontSize: 28),
                      ),
                      title: Text('${o.pickupName} ← ${o.zoneName}'),
                      subtitle: Text(
                        '${orderStatusLabel(o.status)}\n${formatDateTime(o.createdAt)}',
                      ),
                      isThreeLine: true,
                      trailing: Text(formatIqd(o.deliveryFee)),
                      onTap: () => _go(context, OrderScreen(orderId: o.id)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// "اطلب مندوب": pickup and drop-off areas, vehicle, price, confirm.
class RequestCourierScreen extends StatefulWidget {
  const RequestCourierScreen({super.key, required this.merchant});
  final Merchant merchant;

  @override
  State<RequestCourierScreen> createState() => _RequestCourierScreenState();
}

class _RequestCourierScreenState extends State<RequestCourierScreen> {
  final _api = AlBabApi.instance;
  late final _zones = _api.zones().asBroadcastStream();
  late final _vehicles = _api.vehicleTypes();
  late final _settings = _api.settings();

  Zone? _pickup, _dropoff;
  LatLngPoint? _pickupPin;
  String? _vehicle;
  String _service = 'goods';
  int _passengers = 1;
  final _pickupAddress = TextEditingController();
  final _dropoffAddress = TextEditingController();
  final _receiver = TextEditingController();
  final _notes = TextEditingController();

  /// Finding the phone's location for the pickup point.
  bool _locating = false;
  List<Zone> _allZones = const [];

  @override
  void initState() {
    super.initState();
    _useMyLocation();
  }

  /// Pickup = where the person is now (GPS), with the nearest area.
  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    final p = await currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذر تحديد موقعك. شغّل الموقع (GPS) أو اختر المنطقة يدوياً.',
          ),
        ),
      );
      return;
    }
    var zones = _allZones;
    if (zones.isEmpty) zones = await _zones.first;
    if (!mounted) return;
    setState(() {
      _pickupPin = p;
      _pickup = _nearest(zones, p);
    });
  }

  Zone? _nearest(List<Zone> zones, LatLngPoint p) {
    Zone? nearest;
    var best = double.infinity;
    for (final z in zones) {
      if (z.center == null) continue;
      final d = distanceKm(p, z.center!);
      if (d < best) (best, nearest) = (d, z);
    }
    return nearest;
  }

  LatLngPoint? get _from => _pickupPin ?? _pickup?.center;

  double? get _km => (_from != null && _dropoff?.center != null)
      ? distanceKm(_from!, _dropoff!.center!)
      : null;

  /// Searchable list of areas, nearest to [near] first.
  Future<Zone?> _pickZone(List<Zone> zones, LatLngPoint? near, String hint) {
    final sorted = [...zones];
    if (near != null) {
      double d(Zone z) =>
          z.center == null ? double.infinity : distanceKm(near, z.center!);
      sorted.sort((a, b) => d(a).compareTo(d(b)));
    }
    var query = '';
    return showModalBottomSheet<Zone>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final shown = sorted
              .where((z) => query.isEmpty || z.name.contains(query))
              .toList();
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.85,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: hint,
                    ),
                    onChanged: (v) => setSheet(() => query = v.trim()),
                  ),
                ),
                Expanded(
                  child: shown.isEmpty
                      ? const Center(child: Text('لا توجد منطقة بهذا الاسم'))
                      : ListView.builder(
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
  }

  /// Exact pickup point on the map; also picks the nearest area.
  Future<void> _pickPin(List<Zone> zones) async {
    final p = await Navigator.push<LatLngPoint>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          initial: _pickupPin ?? _pickup?.center,
          title: 'مكان الاستلام بالضبط',
        ),
      ),
    );
    if (p == null) return;
    setState(() {
      _pickupPin = p;
      _pickup = _nearest(zones, p);
    });
  }

  Future<void> _submit(VehicleType v, int price) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تأكيد الطلب'),
        content: Text(
          '${v.name} من ${_pickup!.name} إلى ${_dropoff!.name}\n\n'
          'الأجرة ${formatIqd(price)} تدفعها نقداً للمندوب عند التحميل.',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(minimumSize: const Size(110, 44)),
            child: const Text('اطلب الآن'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    String? id;
    await runWithFeedback(context, () async {
      id = await _api.rpc<String>('create_personal_order', {
        'p_pickup_zone': _pickup!.id,
        'p_dropoff_zone': _dropoff!.id,
        'p_vehicle': v.code,
        'p_pickup_address': _pickupAddress.text.trim(),
        'p_dropoff_address': _dropoffAddress.text.trim(),
        'p_receiver_phone': _receiver.text.trim(),
        'p_notes': _notes.text.trim(),
        'p_pickup_lat': _pickupPin?.lat,
        'p_pickup_lng': _pickupPin?.lng,
        'p_service': _service,
        'p_passengers': _service == 'passengers' ? _passengers : null,
      });
    });
    if (id != null && mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => OrderScreen(orderId: id!)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اطلب مندوب')),
      body: StreamBuilder<AppSettings>(
        stream: _settings,
        builder: (context, settingsSnap) => StreamBuilder<List<Zone>>(
          stream: _zones,
          builder: (context, zonesSnap) => StreamBuilder<List<VehicleType>>(
            stream: _vehicles,
            builder: (context, vSnap) {
              final zones = zonesSnap.data;
              final vehicles = vSnap.data;
              if (zones == null || vehicles == null) {
                return const Center(child: CircularProgressIndicator());
              }
              _allZones = zones;
              final settings = settingsSnap.data ?? AppSettings.fromRow(null);
              return _form(zones, vehicles, settings);
            },
          ),
        ),
      ),
    );
  }

  Widget _form(
    List<Zone> zones,
    List<VehicleType> vehicles,
    AppSettings settings,
  ) {
    final km = _km;
    final v = vehicles.where((x) => x.code == _vehicle).firstOrNull;
    final price = (v == null || km == null) ? null : v.feeFor(km);
    final canCarryPeople =
        settings.passengersEnabled && (v?.carriesPassengers ?? false);
    if (!canCarryPeople && _service == 'passengers') _service = 'goods';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _section('1. من وين؟'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.trip_origin, color: Colors.green),
            title: Text(
              _locating
                  ? 'جاري تحديد موقعك...'
                  : _pickupPin != null
                  ? 'موقعي الحالي${_pickup == null ? '' : ' (${_pickup!.name})'}'
                  : (_pickup?.name ?? 'اختر منطقة الاستلام'),
            ),
            subtitle: _pickupPin == null
                ? const Text('اضغط لاختيار منطقة أخرى')
                : const Text(
                    'الاستلام من مكانك بالضبط. اضغط لاختيار منطقة أخرى',
                  ),
            trailing: const Icon(Icons.chevron_left),
            onTap: () async {
              final z = await _pickZone(
                zones,
                _pickupPin,
                'ابحث عن حي الاستلام',
              );
              if (z != null) {
                setState(() {
                  _pickup = z;
                  _pickupPin = null;
                });
              }
            },
          ),
        ),
        Wrap(
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: _locating ? null : _useMyLocation,
              icon: const Icon(Icons.my_location),
              label: const Text('موقعي الحالي'),
            ),
            TextButton.icon(
              onPressed: () => _pickPin(zones),
              icon: const Icon(Icons.map),
              label: const Text('حدد على الخريطة'),
            ),
          ],
        ),
        TextField(
          controller: _pickupAddress,
          decoration: const InputDecoration(
            labelText: 'عنوان الاستلام (اختياري)',
            hintText: 'مثل: قرب جامع ...، البيت الثالث',
          ),
        ),
        const SizedBox(height: 16),
        _section('2. إلى وين؟'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.place, color: Colors.red),
            title: Text(_dropoff?.name ?? 'اختر منطقة التوصيل'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () async {
              final z = await _pickZone(zones, _from, 'ابحث عن حي التوصيل');
              if (z != null) setState(() => _dropoff = z);
            },
          ),
        ),
        TextField(
          controller: _dropoffAddress,
          decoration: const InputDecoration(
            labelText: 'عنوان التوصيل (اختياري)',
          ),
        ),
        TextField(
          controller: _receiver,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'رقم المستلم (اختياري، إذا غيرك)',
            hintText: '07xxxxxxxxx',
          ),
        ),
        const SizedBox(height: 16),
        _section('3. نوع العجلة'),
        for (final x in vehicles)
          if (x.carriesGoods ||
              (settings.passengersEnabled && x.carriesPassengers))
            _vehicleCard(x, km),
        if (canCarryPeople) ...[
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'goods',
                label: Text('أغراض'),
                icon: Icon(Icons.inventory_2),
              ),
              ButtonSegment(
                value: 'passengers',
                label: Text('ركاب'),
                icon: Icon(Icons.groups),
              ),
            ],
            selected: {_service},
            onSelectionChanged: (s) => setState(() => _service = s.first),
          ),
          if (_service == 'passengers')
            Row(
              children: [
                const Text('عدد الركاب'),
                const Spacer(),
                IconButton(
                  onPressed: _passengers > 1
                      ? () => setState(() => _passengers--)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('$_passengers', style: const TextStyle(fontSize: 18)),
                IconButton(
                  onPressed: _passengers < 4
                      ? () => setState(() => _passengers++)
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'شنو تريد تنقل؟ (اختياري)',
            hintText: 'مثل: ثلاجة وغسالة، أو كارتونتين',
          ),
        ),
        const SizedBox(height: 16),
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  price == null
                      ? (v == null
                            ? 'اختر المناطق ونوع العجلة لترى السعر'
                            : km == null
                            ? 'اختر منطقة الاستلام والتوصيل'
                            : 'المسافة أبعد من نطاق ${v.name}')
                      : 'الأجرة ${formatIqd(price)}',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                if (price != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'تقريباً ${km!.toStringAsFixed(1)} كم • تدفعها نقداً للمندوب عند التحميل',
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: price == null || _pickup == null || _dropoff == null
              ? null
              : () => _submit(v!, price),
          icon: const Icon(Icons.check),
          label: const Text('تأكيد الطلب'),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      t,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    ),
  );

  Widget _vehicleCard(VehicleType v, double? km) {
    final selected = _vehicle == v.code;
    final fee = km == null ? null : v.feeFor(km);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? qwkLime : Colors.transparent,
          width: 3,
        ),
      ),
      child: ListTile(
        leading: Text(
          vehicleEmoji[v.code] ?? '🚘',
          style: const TextStyle(fontSize: 30),
        ),
        title: Text(
          v.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(v.description),
        trailing: Text(
          km == null
              ? ''
              : fee == null
              ? 'بعيد'
              : formatIqd(fee),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        onTap: () => setState(() => _vehicle = v.code),
      ),
    );
  }
}
