import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

/// Displays an OS-level notification banner whose tap routes to [routePayload]
/// (e.g. `/reset-password?token=...`). Safe to call in headless tests.
Future<void> showLocalRouteNotification({
  required int id,
  required String title,
  required String body,
  required String routePayload,
}) async {
  try {
    const androidDetails = AndroidNotificationDetails(
      'inventory_updates_channel_v2',
      'Inventory Updates',
      channelDescription: 'Notifications for location data updates and account alerts.',
      icon: '@mipmap/ic_launcher',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
    );
    await flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      const NotificationDetails(android: androidDetails),
      payload: routePayload,
    );
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[LocalNotification] Skipped OS notification: $e');
    }
  }
}
