import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'api_client.dart';

class PushService {
  static final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  static bool _firebaseReady = false;

  static const _channel = AndroidNotificationChannel(
    'duo_hub_default',
    'Duo Hub Notifications',
    description: 'Task reminders and partner activity alerts.',
    importance: Importance.high,
  );

  static Future<void> initialize() async {
    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _local.initialize(initSettings);

    final androidPlugin =
        _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(_channel);

    // Gracefully skip Firebase if google-services.json hasn't been configured yet.
    try {
      await Firebase.initializeApp();
      _firebaseReady = true;
      await FirebaseMessaging.instance.requestPermission();
      FirebaseMessaging.onMessage.listen((RemoteMessage msg) {
        final notif = msg.notification;
        if (notif == null) return;
        _local.show(
          msg.hashCode,
          notif.title ?? 'Duo Hub',
          notif.body ?? '',
          NotificationDetails(
            android: AndroidNotificationDetails(
              _channel.id,
              _channel.name,
              channelDescription: _channel.description,
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
        );
      });
    } catch (_) {
      _firebaseReady = false;
    }
  }

  static Future<void> syncDeviceToken(DuoHubApiClient api) async {
    if (!_firebaseReady) return;
    try {
      // Request Android 13+ POST_NOTIFICATIONS permission once Activity is active.
      final androidPlugin = _local
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
      await FirebaseMessaging.instance.requestPermission();

      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await api.registerFcmToken(token);
      }
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        api.registerFcmToken(newToken).catchError((_) {});
      });
    } catch (_) {
      // Ignore offline/push registration errors; retried on next sync.
    }
  }
}
