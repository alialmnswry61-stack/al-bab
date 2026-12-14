import 'dart:typed_data';

import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Sound + notification for new offers, and a foreground service that keeps
/// the app running while the courier is online, so offers still ring when the
/// app is in the background or the screen is off.
class OfferAlerts {
  OfferAlerts._();

  static final _notifications = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static const _offerNotificationId = 1;

  /// FLAG_INSISTENT: the sound repeats until the notification is gone.
  static final _insistent = Int32List.fromList([4]);

  static Future<void> init() async {
    if (_ready) return;
    _ready = true;
    try {
      await _notifications.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      await _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'albab_online',
          channelName: 'حالة الاتصال',
          channelDescription: 'يظهر أثناء استقبال الطلبات',
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
          onlyAlertOnce: true,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false,
          playSound: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
    } catch (_) {
      // Alerts are a convenience: the app keeps working without them.
    }
  }

  /// Rings and shows "new order" for the offer's countdown.
  static Future<void> ring(Offer o) async {
    await init();
    final ms = o.expiresAt.difference(DateTime.now()).inMilliseconds;
    if (ms <= 0) return;
    try {
      await _notifications.show(
        id: _offerNotificationId,
        title: 'طلب جديد من ${o.merchantName}',
        body:
            'إلى ${o.zoneName} • أجرة التوصيل ${formatIqd(o.deliveryFee)} • اضغط للرد',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'albab_offers',
            'طلبات جديدة',
            channelDescription: 'صوت وتنبيه عند وصول طلب جديد',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.call,
            audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
            enableVibration: true,
            vibrationPattern: Int64List.fromList([0, 600, 300, 600, 300, 600]),
            timeoutAfter: ms,
            additionalFlags: _insistent,
            ticker: 'طلب جديد',
          ),
        ),
      );
    } catch (_) {}
  }

  /// Stops the ringing (answered, expired, or taken by someone else).
  static Future<void> stop() async {
    try {
      await _notifications.cancel(id: _offerNotificationId);
    } catch (_) {}
  }

  static Future<void> setOnline(bool online) async {
    await init();
    try {
      final running = await FlutterForegroundTask.isRunningService;
      if (online && !running) {
        await FlutterForegroundTask.startService(
          serviceId: 300,
          serviceTypes: [ForegroundServiceTypes.location],
          notificationTitle: 'علباب: أنت متصل',
          notificationText: 'تستقبل الطلبات الآن. اضغط لفتح التطبيق',
          callback: _startCallback,
        );
      } else if (!online && running) {
        await FlutterForegroundTask.stopService();
      }
    } catch (_) {}
  }
}

@pragma('vm:entry-point')
void _startCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveHandler());
}

/// The service only keeps the app process alive; the work happens in the app.
class _KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
