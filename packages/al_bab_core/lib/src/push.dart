import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';

/// Asks for notification permission and registers this device's token.
Future<void> registerForPush() async {
  try {
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();
    messaging.onRegistered.listen((t) => AlBabApi.instance.call('saveFcmToken', {'token': t}));
    await messaging.register();
  } catch (e) {
    debugPrint('push registration failed: $e');
  }
}
