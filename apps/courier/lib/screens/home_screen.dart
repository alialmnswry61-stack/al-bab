import 'dart:async';

import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import '../device.dart';
import 'active_order_screen.dart';
import 'invite_screen.dart';
import 'offer_card.dart';
import 'profile_screen.dart';
import 'wallet_screen.dart';

/// Map with the courier's live position, the "active / closed" switch,
/// balance, messages, rewards and help. Offers only arrive while the app is
/// open on screen: leaving the app switches the courier off until they come
/// back.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.courier});
  final Courier courier;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _api = AlBabApi.instance;
  Stream<AppSettings>? _settings;
  final _map = MapController();
  Timer? _heartbeat;
  bool _busy = false;
  int _todaySeconds = 0;
  int _requiredSeconds = 6 * 3600;
  LatLngPoint? _me;
  bool _follow = true;
  StreamSubscription<LatLngPoint>? _gps;
  DateTime _lastSent = DateTime(2000);
  StreamSubscription<List<Offer>>? _offersSub;
  final _rung = <String>{};
  List<Offer> _offers = const [];

  bool _inBackground = false;
  Timer? _reminder;

  void _startReminders() {
    _reminder?.cancel();
    _reminder = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!_c.online || _c.activeOrderId != null) return;
      Device.notify(
        1,
        'ارجع إلى تطبيق QWK',
        'أنت نشط وتستقبل الطلبات. افتح التطبيق حتى لا يفوتك أي طلب.',
      );
    });
  }

  String? _openOrderId;

  Courier get _c => widget.courier;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _offersSub = _api.pendingOffers(_c.id).listen(_onOffers);
    if (_c.online) {
      _goOnline(quiet: true);
    } else {
      _beat(online: false, quiet: true);
    }
    currentPosition().then((p) {
      if (p != null && mounted) setState(() => _me = p);
    });
    if (_c.activeOrderId != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openOrder(_c.activeOrderId!),
      );
    }
  }

  @override
  void didUpdateWidget(HomeScreen old) {
    super.didUpdateWidget(old);
    // The server switches couriers off when their balance runs out.
    if (!_c.online && old.courier.online && _heartbeat != null) {
      _stopTracking();
    }
    // Just accepted an order: go straight to the shop's location.
    if (_c.activeOrderId != null &&
        _c.activeOrderId != old.courier.activeOrderId) {
      _openOrder(_c.activeOrderId!);
    }
    if (_gps != null &&
        (_c.activeOrderId == null) != (old.courier.activeOrderId == null)) {
      _startGps();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _offersSub?.cancel();
    _stopTracking();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Outside the app the courier stays online (a notification keeps the
    // app running) and is reminded every 20 seconds to come back.
    if (state == AppLifecycleState.paused) {
      _inBackground = true;
      if (_c.online && _c.activeOrderId == null) _startReminders();
    } else if (state == AppLifecycleState.resumed) {
      _inBackground = false;
      _reminder?.cancel();
      _reminder = null;
      Device.cancelNotifications();
      if (_c.online) _beat(online: true, quiet: true);
    }
  }

  // ---- Online / offline ----

  Future<void> _goOnline({bool quiet = false}) async {
    await _beat(online: true, quiet: quiet);
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _beat(online: true, quiet: true),
    );
    _startGps();
    Device.keepScreenOn(true);
    Device.askNotificationPermission();
    _checkMuted();
  }

  /// While online the position keeps coming even outside the app; the
  /// notification that Android shows for it also keeps the app running so
  /// offers still arrive.
  void _startGps() {
    _gps?.cancel();
    final delivering = _c.activeOrderId != null;
    _gps = positionStream(
      keepInBackground: true,
      notificationTitle: delivering ? 'QWK: توصيل جارٍ' : 'QWK: أنت نشط',
      notificationText: delivering
          ? 'موقعك يُرسل للإدارة حتى تنتهي من الطلب'
          : 'تستقبل الطلبات الآن. اضغط لفتح التطبيق',
    ).listen(_onPosition, onError: (_) {});
  }

  void _stopTracking() {
    _reminder?.cancel();
    _reminder = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    _gps?.cancel();
    _gps = null;
    Device.keepScreenOn(false);
  }

  Future<void> _toggle(bool online) async {
    setState(() => _busy = true);
    if (online) {
      await _goOnline();
    } else {
      _stopTracking();
      await _beat(online: false);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _beat({required bool online, bool quiet = false}) async {
    try {
      final pos = _me ?? await currentPosition();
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e is AlBabException ? e.message : e.toString()),
          ),
        );
      }
    }
  }

  /// Live position: moves the dot, and every 10 seconds tells the server
  /// (the administration follows the courier and their route).
  void _onPosition(LatLngPoint p) {
    if (!mounted) return;
    setState(() => _me = p);
    if (_follow) {
      try {
        _map.move(toLatLng(p), _map.camera.zoom);
      } catch (_) {}
    }
    final now = DateTime.now();
    if (now.difference(_lastSent).inSeconds >= 10) {
      _lastSent = now;
      _api.sendLocation(p).catchError((_) {});
    }
  }

  Future<void> _checkMuted() async {
    if (!await Device.isMuted() || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.error,
                  color: Theme.of(c).colorScheme.error,
                  size: 32,
                ),
                const SizedBox(width: 8),
                Text(
                  'وضع الجهاز صامت',
                  style: Theme.of(c).textTheme.titleLarge,
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'جهازك على الوضع الصامت أو صوت المنبّه مغلق. لكي تسمع الطلبات الجديدة ارفع صوت جهازك.',
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(c),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('إغلاق'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      Navigator.pop(c);
                      Device.openSoundSettings();
                    },
                    child: const Text('الإعدادات'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---- Offers and the current order ----

  void _onOffers(List<Offer> offers) {
    if (mounted) setState(() => _offers = offers);
    final live = offers.where((o) => o.expiresAt.isAfter(DateTime.now()));
    if (!_c.online || _c.activeOrderId != null) return;
    for (final o in live) {
      if (_rung.add(o.id)) {
        Device.tone('offer');
        Device.vibrate(700);
        if (_inBackground) {
          Device.notify(
            2,
            'طلب جديد من ${o.merchantName}',
            o.orderCount > 1
                ? '${o.orderCount} طلبات توصلها بالتدريج. افتح التطبيق بسرعة للقبول'
                : 'إلى ${o.zoneName} • أجرة التوصيل ${formatIqd(o.deliveryFee)}. افتح التطبيق بسرعة للقبول',
            urgent: true,
          );
        }
      }
    }
  }

  Future<void> _openOrder(String orderId) async {
    if (!mounted || _openOrderId == orderId) return;
    _openOrderId = orderId;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ActiveOrderScreen(orderId: orderId)),
    );
    _openOrderId = null;
  }

  void _push(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  void _messages() => _push(
    ChatScreen(
      userId: _c.id,
      title: 'المساعدة والرسائل',
      intro:
          'اكتب للإدارة أي مشكلة أو سؤال وسيصلك الرد هنا. وتصلك هنا أيضاً إشعارات شحن المحفظة والمكافآت.',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return StreamBuilder<AppSettings>(
      stream: _settings ??= _api.settingsForVehicle(c.vehicleType),
      builder: (context, settingsSnap) {
        final settings = settingsSnap.data ?? AppSettings.fromRow(null);
        final locked =
            c.balance < settings.commissionPerOrder && c.activeOrderId == null;
        if (locked) return LockedScreen(courier: c, settings: settings);

        final offers =
            _offers.where((o) => o.expiresAt.isAfter(DateTime.now())).toList()
              ..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
        final showOffer =
            c.online && c.activeOrderId == null && offers.isNotEmpty;

        return Scaffold(
          drawer: _Menu(courier: c, settings: settings, onMessages: _messages),
          bottomNavigationBar: _BottomBar(
            online: c.online,
            busy: _busy,
            points: c.referralPoints,
            onToggle: () => _toggle(!c.online),
            onRewards: () => _push(InviteScreen(courier: c)),
            onHelp: _messages,
          ),
          body: Stack(
            children: [
              _LiveMap(
                controller: _map,
                me: _me,
                onUserMove: () => _follow = false,
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      _TopRow(
                        courier: c,
                        onBalance: () =>
                            _push(WalletScreen(courier: c, settings: settings)),
                      ),
                      const SizedBox(height: 10),
                      _InfoRow(
                        userId: c.id,
                        todaySeconds: _todaySeconds,
                        requiredSeconds: _requiredSeconds,
                        onTap: _messages,
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                bottom: 16,
                child: _RoundButton(
                  icon: Icons.my_location,
                  active: _follow && _me != null,
                  onTap: () {
                    setState(() => _follow = true);
                    if (_me != null) _map.move(toLatLng(_me!), 16);
                  },
                ),
              ),
              Positioned(
                right: 12,
                bottom: 16,
                child: _PulsingInvite(
                  onTap: () => _push(InviteScreen(courier: c)),
                ),
              ),
              if (!c.online)
                const Positioned(
                  left: 24,
                  right: 24,
                  bottom: 84,
                  child: _Hint(
                    'لاستلام الطلبات يجب عليك أن تضغط "مغلق" أدناه ليصبح "نشط"',
                  ),
                ),
              if (c.activeOrderId != null)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 84,
                  child: FilledButton.icon(
                    onPressed: () => _openOrder(c.activeOrderId!),
                    icon: const Icon(Icons.delivery_dining),
                    label: const Text('الطلب الحالي'),
                  ),
                ),
              if (showOffer)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: OfferCard(
                    key: ValueKey(offers.first.id),
                    offer: offers.first,
                    me: _me,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---- Pieces of the home screen ----

class _LiveMap extends StatelessWidget {
  const _LiveMap({required this.controller, this.me, required this.onUserMove});
  final MapController controller;
  final LatLngPoint? me;
  final VoidCallback onUserMove;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Merchant>>(
      stream: AlBabApi.instance.merchants(),
      builder: (context, snap) {
        final merchants = (snap.data ?? const <Merchant>[]).where(
          (m) => m.status == AccountStatus.active && m.location != null,
        );
        return Listener(
          onPointerMove: (_) => onUserMove(),
          child: AlBabMap(
            key: ValueKey(me == null),
            controller: controller,
            center: me ?? defaultCenter,
            zoom: 15,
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
                  color: Colors.blue.shade700,
                  icon: Icons.delivery_dining,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TopRow extends StatelessWidget {
  const _TopRow({required this.courier, required this.onBalance});
  final Courier courier;
  final VoidCallback onBalance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Builder(
          builder: (context) => _RoundButton(
            icon: Icons.menu,
            onTap: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Material(
            color: theme.colorScheme.surface,
            elevation: 3,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onBalance,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    const Text('الرصيد:'),
                    const Spacer(),
                    Text(
                      formatIqd(courier.balance),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProfileScreen(courierId: courier.id),
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: theme.colorScheme.primary, width: 3),
              boxShadow: const [
                BoxShadow(blurRadius: 4, color: Colors.black26),
              ],
            ),
            child: ClipOval(
              child: SizedBox(
                width: 60,
                height: 60,
                child: courier.avatarPath == null
                    ? const ColoredBox(
                        color: Colors.white,
                        child: Icon(Icons.person, size: 36),
                      )
                    : StorageImage(
                        courier.avatarPath,
                        key: ValueKey(courier.avatarPath),
                        height: 60,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Envelope with unread count, and today's working hours.
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.userId,
    required this.todaySeconds,
    required this.requiredSeconds,
    required this.onTap,
  });
  final String userId;
  final int todaySeconds, requiredSeconds;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<List<ChatMessage>>(
      stream: AlBabApi.instance.messages(userId),
      builder: (context, snap) {
        final unread = (snap.data ?? const <ChatMessage>[])
            .where((m) => !m.fromUser && !m.readByUser)
            .toList();
        final text = unread.isNotEmpty
            ? unread.last.body
            : 'ساعات اليوم: ${formatHours(todaySeconds)} من ${requiredSeconds ~/ 3600} ساعات';
        return Material(
          color: theme.colorScheme.surface,
          elevation: 3,
          borderRadius: BorderRadius.circular(30),
          child: InkWell(
            borderRadius: BorderRadius.circular(30),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Badge(
                    isLabelVisible: unread.isNotEmpty,
                    label: Text('${unread.length}'),
                    child: CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: const Icon(Icons.mail),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.online,
    required this.busy,
    required this.points,
    required this.onToggle,
    required this.onRewards,
    required this.onHelp,
  });
  final bool online, busy;
  final int points;
  final VoidCallback onToggle, onRewards, onHelp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = Colors.green.shade700;
    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: _BarItem(
                  icon: Icons.emoji_events,
                  label: 'المكافآت',
                  badge: '$points',
                  onTap: onRewards,
                ),
              ),
              Expanded(
                flex: 2,
                child: GestureDetector(
                  onTap: busy ? null : onToggle,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 60,
                    decoration: BoxDecoration(
                      color: online ? active : Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      textDirection: online
                          ? TextDirection.ltr
                          : TextDirection.rtl,
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: Colors.white,
                          child: busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                  ),
                                )
                              : Icon(
                                  Icons.power_settings_new,
                                  color: online ? active : Colors.black87,
                                ),
                        ),
                        Expanded(
                          child: Text(
                            online ? 'نشط' : 'مغلق',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: online ? Colors.white : Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _BarItem(
                  icon: Icons.support_agent,
                  label: 'مساعدة',
                  onTap: onHelp,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarItem extends StatelessWidget {
  const _BarItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badge != null,
              label: Text(badge ?? ''),
              child: Icon(icon, size: 30),
            ),
            const SizedBox(height: 4),
            Text(label),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      shape: const CircleBorder(),
      elevation: 3,
      color: active ? scheme.primary : scheme.surface,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Icon(
            icon,
            color: active ? scheme.onPrimary : scheme.primary,
            size: 28,
          ),
        ),
      ),
    );
  }
}

/// "Invite a friend" button that keeps pulsing to catch the eye.
class _PulsingInvite extends StatefulWidget {
  const _PulsingInvite({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_PulsingInvite> createState() => _PulsingInviteState();
}

class _PulsingInviteState extends State<_PulsingInvite>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween(
        begin: 0.92,
        end: 1.08,
      ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeInOut)),
      child: FilledButton.icon(
        onPressed: widget.onTap,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.amber.shade700,
          minimumSize: const Size(0, 52),
          shape: const StadiumBorder(),
          elevation: 4,
        ),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('ادعُ صديقاً'),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.primary,
      borderRadius: BorderRadius.circular(30),
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu({
    required this.courier,
    required this.settings,
    required this.onMessages,
  });
  final Courier courier;
  final AppSettings settings;
  final VoidCallback onMessages;

  @override
  Widget build(BuildContext context) {
    void go(Widget screen) {
      Navigator.pop(context);
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    }

    return Drawer(
      child: ListView(
        children: [
          DrawerHeader(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const AlBabLogo(size: 56),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        courier.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (courier.featured) ...[
                      const SizedBox(width: 8),
                      const FeaturedBadge(label: 'مندوب مميز', small: true),
                    ],
                  ],
                ),
                Text(courier.phone, textDirection: TextDirection.ltr),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.settings),
            title: const Text('الإعدادات والصورة الشخصية'),
            onTap: () => go(ProfileScreen(courierId: courier.id)),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet),
            title: const Text('المحفظة'),
            onTap: () => go(WalletScreen(courier: courier, settings: settings)),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('طلباتي السابقة'),
            onTap: () => go(HistoryScreen(courierId: courier.id)),
          ),
          ListTile(
            leading: const Icon(Icons.emoji_events),
            title: const Text('المكافآت ودعوة الأصدقاء'),
            onTap: () => go(InviteScreen(courier: courier)),
          ),
          ListTile(
            leading: const Icon(Icons.mail),
            title: const Text('الرسائل والمساعدة'),
            onTap: () {
              Navigator.pop(context);
              onMessages();
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('تسجيل الخروج'),
            onTap: () async {
              Navigator.pop(context);
              await AlBabApi.instance
                  .rpc('courier_heartbeat', {'p_online': false})
                  .catchError((_) => null);
              await Device.keepScreenOn(false);
              await signOut();
            },
          ),
        ],
      ),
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
        title: const Text('QWK'),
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
          TopUpInstructions(
            settings: settings,
            courierId: courier.id,
            vehicleType: courier.vehicleType,
          ),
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
