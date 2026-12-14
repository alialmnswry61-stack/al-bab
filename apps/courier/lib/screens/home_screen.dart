import 'dart:async';

import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import '../offer_alerts.dart';
import 'active_order_screen.dart';
import 'invite_screen.dart';
import 'offer_card.dart';
import 'wallet_screen.dart';

/// Map of merchants, online switch, today's hours, and incoming offers.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.courier});
  final Courier courier;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _api = AlBabApi.instance;
  Timer? _heartbeat;
  bool _busy = false;
  int _todaySeconds = 0;
  int _requiredSeconds = 6 * 3600;
  LatLngPoint? _me;
  StreamSubscription<List<Offer>>? _offersSub;
  final _rung = <String>{};
  List<Offer> _offers = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.courier.online) _startHeartbeat();
    _beat(online: widget.courier.online, quiet: true);
    OfferAlerts.setOnline(widget.courier.online);
    // Listened to here, not in build(): build() does not run while the app
    // is in the background, but offers must still ring.
    _offersSub = _api.pendingOffers(widget.courier.id).listen(_onOffers);
    if (widget.courier.activeOrderId != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openOrder(widget.courier.activeOrderId!),
      );
    }
  }

  @override
  void didUpdateWidget(HomeScreen old) {
    super.didUpdateWidget(old);
    final c = widget.courier;
    // The server switches couriers offline when their balance runs out.
    if (!c.online && _heartbeat != null) _stopHeartbeat();
    if (c.online != old.courier.online) OfferAlerts.setOnline(c.online);
    // Just accepted an order: go straight to the shop's location.
    if (c.activeOrderId != null &&
        c.activeOrderId != old.courier.activeOrderId) {
      OfferAlerts.stop();
      _openOrder(c.activeOrderId!);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _offersSub?.cancel();
    _stopHeartbeat();
    super.dispose();
  }

  void _onOffers(List<Offer> offers) {
    if (mounted) setState(() => _offers = offers);
    final c = widget.courier;
    final live = offers
        .where((o) => o.expiresAt.isAfter(DateTime.now()))
        .toList();
    if (live.isEmpty || !c.online || c.activeOrderId != null) {
      OfferAlerts.stop();
      return;
    }
    for (final o in live) {
      if (_rung.add(o.id)) OfferAlerts.ring(o);
    }
  }

  String? _openOrderId;

  Future<void> _openOrder(String orderId) async {
    if (!mounted || _openOrderId == orderId) return;
    _openOrderId = orderId;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ActiveOrderScreen(orderId: orderId)),
    );
    _openOrderId = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.courier.online) {
      _beat(online: true, quiet: true);
    }
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _beat(online: true, quiet: true),
    );
  }

  void _stopHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
  }

  Future<void> _beat({required bool online, bool quiet = false}) async {
    try {
      final pos = await currentPosition();
      if (pos != null) _me = pos;
      final res = await _api.rpc<Map<String, dynamic>>('courier_heartbeat', {
        'p_online': online,
        'p_lat': pos?.lat,
        'p_lng': pos?.lng,
      });
      if (!mounted || res == null) return;
      setState(() {
        _todaySeconds =
            (res['today_seconds'] as num?)?.toInt() ?? _todaySeconds;
        _requiredSeconds =
            (res['required_seconds'] as num?)?.toInt() ?? _requiredSeconds;
      });
    } catch (e) {
      if (!quiet && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _toggle(bool online) async {
    setState(() => _busy = true);
    await _beat(online: online);
    online ? _startHeartbeat() : _stopHeartbeat();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.courier;
    return StreamBuilder<AppSettings>(
      stream: _api.settings(),
      builder: (context, settingsSnap) {
        final settings = settingsSnap.data ?? AppSettings.fromRow(null);
        final locked =
            c.balance < settings.commissionPerOrder && c.activeOrderId == null;
        if (locked) return LockedScreen(courier: c, settings: settings);

        return Scaffold(
          appBar: AppBar(
            title: Text('أهلاً ${c.name.split(' ').first}'),
            actions: [
              IconButton(
                tooltip: 'دعوة صديق',
                icon: const Icon(Icons.person_add_alt_1),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => InviteScreen(courier: c)),
                ),
              ),
              TextButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        WalletScreen(courier: c, settings: settings),
                  ),
                ),
                icon: const Icon(Icons.account_balance_wallet),
                label: Text(formatIqd(c.balance)),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'history') {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => HistoryScreen(courierId: c.id),
                      ),
                    );
                  } else if (v == 'logout') {
                    OfferAlerts.setOnline(false);
                    _beat(online: false, quiet: true).whenComplete(signOut);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'history',
                    child: Text('طلباتي السابقة'),
                  ),
                  PopupMenuItem(value: 'logout', child: Text('تسجيل الخروج')),
                ],
              ),
            ],
          ),
          body: Stack(
            children: [
              _MerchantsMap(me: _me),
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: _StatusCard(
                  online: c.online,
                  busy: _busy,
                  onToggle: _toggle,
                  todaySeconds: _todaySeconds,
                  requiredSeconds: _requiredSeconds,
                  weeklyWarnings: c.weeklyWarnings,
                  warningsBeforeFine: settings.warningsBeforeFine,
                ),
              ),
              if (c.activeOrderId != null)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 24,
                  child: FilledButton.icon(
                    onPressed: () => _openOrder(c.activeOrderId!),
                    icon: const Icon(Icons.delivery_dining),
                    label: const Text('الطلب الحالي'),
                  ),
                ),
              if (c.online && c.activeOrderId == null)
                Builder(
                  builder: (context) {
                    final offers =
                        _offers
                            .where((o) => o.expiresAt.isAfter(DateTime.now()))
                            .toList()
                          ..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
                    if (offers.isEmpty) return const SizedBox.shrink();
                    return Align(
                      alignment: Alignment.bottomCenter,
                      child: OfferCard(
                        key: ValueKey(offers.first.id),
                        offer: offers.first,
                        me: _me,
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.online,
    required this.busy,
    required this.onToggle,
    required this.todaySeconds,
    required this.requiredSeconds,
    required this.weeklyWarnings,
    required this.warningsBeforeFine,
  });
  final bool online, busy;
  final ValueChanged<bool> onToggle;
  final int todaySeconds, requiredSeconds, weeklyWarnings, warningsBeforeFine;

  @override
  Widget build(BuildContext context) {
    final progress = requiredSeconds == 0
        ? 1.0
        : (todaySeconds / requiredSeconds).clamp(0.0, 1.0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: online,
              onChanged: busy ? null : onToggle,
              title: Text(
                online ? 'متصل، تستقبل الطلبات' : 'غير متصل',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Text(
              'ساعات اليوم: ${formatHours(todaySeconds)} من ${requiredSeconds ~/ 3600} ساعات',
            ),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: progress),
            if (weeklyWarnings > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'إنذارات هذا الأسبوع: $weeklyWarnings من $warningsBeforeFine',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Merchants shown as points on the map, plus the courier's own position.
class _MerchantsMap extends StatelessWidget {
  const _MerchantsMap({this.me});
  final LatLngPoint? me;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Merchant>>(
      stream: AlBabApi.instance.merchants(),
      builder: (context, snap) {
        final merchants = (snap.data ?? const <Merchant>[]).where(
          (m) => m.status == AccountStatus.active && m.location != null,
        );
        return AlBabMap(
          key: ValueKey(me == null),
          center: me ?? defaultCenter,
          pins: [
            for (final m in merchants)
              MapPin(
                m.location!,
                color: Colors.orange.shade800,
                icon: Icons.storefront,
                label: m.name,
              ),
            if (me != null)
              MapPin(
                me!,
                color: Colors.blue,
                icon: Icons.delivery_dining,
                label: 'أنا',
              ),
          ],
        );
      },
    );
  }
}

/// Shown when the balance cannot cover one order's commission.
class LockedScreen extends StatelessWidget {
  const LockedScreen({
    super.key,
    required this.courier,
    required this.settings,
  });
  final Courier courier;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('علباب'),
        actions: [
          IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.lock, size: 72),
          const SizedBox(height: 12),
          Text(
            'رصيدك نفد',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'رصيدك الحالي ${formatIqd(courier.balance)}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TopUpInstructions(settings: settings),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    WalletScreen(courier: courier, settings: settings),
              ),
            ),
            child: const Text('سجل المحفظة'),
          ),
        ],
      ),
    );
  }
}
