import 'dart:async';

import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// What needs the admin's attention: signups waiting for approval and
/// unread messages. Watches the database while the admin app is running and
/// raises a phone notification (with sound) for each new one.
class AdminAlerts extends ChangeNotifier {
  AdminAlerts() {
    _subs = [
      _api.couriers().listen(_onCouriers),
      _api.merchants().listen(_onMerchants),
      _api.allMessages().listen(_onMessages),
      _api.topUpRequests().listen(_onTopUps),
    ];
    _initNotifications();
  }

  final _api = AlBabApi.instance;
  late final List<StreamSubscription<Object?>> _subs;
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _notificationsReady = false;
  int _nextId = 100;

  int pendingCouriers = 0;
  int pendingTopUps = 0;
  Set<String>? _pendingTopUpIds;
  int pendingMerchants = 0;
  int unreadFromCouriers = 0;
  int unreadFromMerchants = 0;
  int get unreadMessages => unreadFromCouriers + unreadFromMerchants;

  // Ids already known, so only new ones raise a notification. Null until the
  // first load, which never notifies.
  Set<String>? _pendingCourierIds, _pendingMerchantIds, _messageIds;
  Set<String>? _pendingPhotoIds;
  final _courierNames = <String, String>{};
  final _merchantNames = <String, String>{};

  /// Shown inside the app as well (a snackbar), set by the shell.
  void Function(String title, String body)? onAlert;

  Future<void> _initNotifications() async {
    if (kIsWeb) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      _notificationsReady = true;
    } catch (_) {}
  }

  void _alert(String title, String body) {
    onAlert?.call(title, body);
    if (!_notificationsReady) return;
    _plugin
        .show(
          id: _nextId++,
          title: title,
          body: body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'albab_admin',
              'تنبيهات الإدارة',
              channelDescription: 'طلبات تسجيل جديدة ورسائل',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
        )
        .catchError((_) {});
  }

  void _onCouriers(List<Courier> list) {
    for (final c in list) {
      _courierNames[c.id] = c.name;
    }
    // New joiners (activated automatically) and re-sent information wait
    // for the admin's review.
    final byId = {for (final c in list) c.id: c};
    final pending = {
      for (final c in list)
        if (!c.reviewed || c.status == AccountStatus.pending) c.id,
    };
    if (_pendingCourierIds != null) {
      for (final id in pending.difference(_pendingCourierIds!)) {
        final active = byId[id]?.status == AccountStatus.active;
        _alert(
          active ? 'انضم مندوب جديد' : 'طلب تسجيل مندوب جديد',
          active
              ? '${_courierNames[id]} انضم إلى QWK. راجع معلوماته ومستمسكاته'
              : '${_courierNames[id]} بانتظار الموافقة',
        );
      }
    }
    _pendingCourierIds = pending;
    // New photos waiting for approval.
    final photos = {
      for (final c in list)
        if (c.pendingPhotoPath != null) c.id,
    };
    if (_pendingPhotoIds != null) {
      for (final id in photos.difference(_pendingPhotoIds!)) {
        _alert(
          'صورة جديدة لمندوب',
          '${_courierNames[id]} أرسل صورة جديدة للموافقة',
        );
      }
    }
    _pendingPhotoIds = photos;
    pendingCouriers = pending.union(photos).length;
    notifyListeners();
  }

  void _onMerchants(List<Merchant> list) {
    for (final m in list) {
      _merchantNames[m.id] = m.name;
    }
    final byId = {for (final m in list) m.id: m};
    final pending = {
      for (final m in list)
        if (!m.reviewed || m.status == AccountStatus.pending) m.id,
    };
    if (_pendingMerchantIds != null) {
      for (final id in pending.difference(_pendingMerchantIds!)) {
        final active = byId[id]?.status == AccountStatus.active;
        _alert(
          active ? 'انضم محل جديد' : 'طلب تسجيل محل جديد',
          active
              ? '${_merchantNames[id]} انضم إلى QWK. راجع معلوماته'
              : '${_merchantNames[id]} بانتظار الموافقة',
        );
      }
    }
    _pendingMerchantIds = pending;
    pendingMerchants = pending.length;
    notifyListeners();
  }

  void _onMessages(List<ChatMessage> list) {
    final fromUsers = list.where((m) => m.fromUser).toList();
    final ids = {for (final m in fromUsers) m.id};
    if (_messageIds != null) {
      for (final m in fromUsers) {
        if (_messageIds!.contains(m.id) || m.readByAdmin) continue;
        final courier = _courierNames[m.userId];
        final who = courier != null
            ? 'المندوب $courier'
            : 'محل ${_merchantNames[m.userId] ?? ''}';
        _alert('رسالة جديدة من $who', m.body);
      }
    }
    _messageIds = ids;
    final unread = fromUsers.where((m) => !m.readByAdmin);
    unreadFromCouriers = unread
        .where((m) => _courierNames.containsKey(m.userId))
        .length;
    unreadFromMerchants = unread.length - unreadFromCouriers;
    notifyListeners();
  }

  void _onTopUps(List<TopUpRequest> list) {
    final pending = list.where((r) => r.pending).toList();
    final ids = {for (final r in pending) r.id};
    if (_pendingTopUpIds != null) {
      for (final r in pending) {
        if (_pendingTopUpIds!.contains(r.id)) continue;
        _alert(
          'طلب شحن محفظة جديد',
          '${_courierNames[r.courierId] ?? 'مندوب'} أرسل ${formatIqd(r.amount)} عبر ${r.methodLabel}',
        );
      }
    }
    _pendingTopUpIds = ids;
    pendingTopUps = pending.length;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
