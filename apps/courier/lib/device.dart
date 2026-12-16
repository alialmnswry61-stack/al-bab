import 'package:flutter/services.dart';

/// Native helpers of the courier app (see MainActivity.kt).
class Device {
  Device._();
  static const _ch = MethodChannel('albab/device');

  static Future<void> _call(String m, [Map<String, Object?>? args]) async {
    try {
      await _ch.invokeMethod<void>(m, args);
    } catch (_) {}
  }

  /// Motorbike engine sound of the opening animation.
  static Future<void> engineSound() => _call('engineSound');

  /// A camera frame in NV21 turned into an upright JPEG (null on failure).
  static Future<Uint8List?> nv21ToJpeg(
    Uint8List bytes,
    int width,
    int height,
    int rotation,
  ) async {
    try {
      return await _ch.invokeMethod<Uint8List>('nv21ToJpeg', {
        'bytes': bytes,
        'width': width,
        'height': height,
        'rotation': rotation,
      });
    } catch (_) {
      return null;
    }
  }

  /// Short sounds on the alarm volume: "offer", "tick" or "urgent".
  static Future<void> tone(String kind) => _call('tone', {'kind': kind});

  static Future<void> vibrate([int ms = 400]) => _call('vibrate', {'ms': ms});

  /// Keeps the screen from turning off while the courier is online, since
  /// offers only arrive while the app is open.
  static Future<void> keepScreenOn(bool on) =>
      _call('keepScreenOn', {'on': on});

  /// Directions to [lat],[lng] in "waze", "darbuna" or "google". Returns
  /// false when the app could only be opened (or installed), without the
  /// destination.
  static Future<bool> navigate(String app, double lat, double lng) async {
    try {
      return await _ch.invokeMethod<bool>('navigate', {
            'app': app,
            'lat': lat,
            'lng': lng,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Phone notification that opens the app when tapped. id 1 = reminder to
  /// come back, id 2 = new order.
  static Future<void> notify(
    int id,
    String title,
    String body, {
    bool urgent = false,
  }) => _call('notify', {
    'id': id,
    'title': title,
    'body': body,
    'urgent': urgent,
  });

  static Future<void> cancelNotifications() => _call('cancelNotifications');

  static Future<void> askNotificationPermission() =>
      _call('askNotificationPermission');

  static Future<void> openSoundSettings() => _call('openSoundSettings');

  /// True when the phone is on silent/vibrate or the alarm volume is off, so
  /// the courier might miss new orders.
  static Future<bool> isMuted() async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('soundStatus');
      if (r == null) return false;
      return r['ringerSilent'] == true || (r['alarmVolume'] as int? ?? 1) == 0;
    } catch (_) {
      return false;
    }
  }
}
