import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class AttendanceReminderService {
  AttendanceReminderService._();

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _tzInitialized = false;
  static const int _baseReminderId = 7100;
  static const String _channelId = 'attendance_reminders_v2';

  static void _ensureTimezone() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    _tzInitialized = true;
  }

  static Future<bool> hasNotificationPermission() async {
    final status = await Permission.notification.status;
    if (status.isGranted) return true;
    final req = await Permission.notification.request();
    return req.isGranted;
  }

  static Future<void> cancelAllReminders() async {
    for (int weekday = 1; weekday <= 7; weekday++) {
      await _plugin.cancel(_baseReminderId + weekday);
    }
    await _plugin.cancel(_baseReminderId + 99);
  }

  /// Schedules weekly wall-clock reminders cleanly without duplicates.
  /// Never automatically marks attendance Present when triggered.
  static Future<void> applySchedule({
    required bool enabled,
    required int hour,
    required int minute,
    required List<int> weekdays,
  }) async {
    _ensureTimezone();
    await cancelAllReminders();
    if (!enabled || weekdays.isEmpty) return;

    const androidDetails = AndroidNotificationDetails(
      _channelId,
      'Attendance Reminders',
      channelDescription: 'Daily personal reminder to log your attendance note.',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
    );
    const details = NotificationDetails(android: androidDetails, iOS: DarwinNotificationDetails());

    final now = tz.TZDateTime.now(tz.local);
    for (final day in weekdays) {
      if (day < 1 || day > 7) continue;
      var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      while (scheduled.weekday != day || scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      try {
        await _plugin.zonedSchedule(
          _baseReminderId + day,
          'Attendance Reminder',
          'Tap to open My Attendance and record today\'s personal status.',
          scheduled,
          details,
          payload: '/attendance',
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.wallClockTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      } catch (e) {
        if (kDebugMode) debugPrint('[AttendanceReminder] schedule error: $e');
      }
    }
  }

  static Future<void> sendTestReminder() async {
    const androidDetails = AndroidNotificationDetails(
      _channelId,
      'Attendance Reminders',
      channelDescription: 'Daily personal reminder to log your attendance note.',
      importance: Importance.high,
      priority: Priority.high,
    );
    await _plugin.show(
      _baseReminderId + 99,
      'Attendance Reminder (Test)',
      'Tap to open My Attendance calendar.',
      const NotificationDetails(android: androidDetails, iOS: DarwinNotificationDetails()),
      payload: '/attendance',
    );
  }

  static DateTime? previewNextReminder({
    required int hour,
    required int minute,
    required List<int> weekdays,
  }) {
    if (weekdays.isEmpty) return null;
    final now = DateTime.now();
    for (int offset = 0; offset <= 7; offset++) {
      final candidate = DateTime(now.year, now.month, now.day, hour, minute).add(Duration(days: offset));
      if (weekdays.contains(candidate.weekday) && candidate.isAfter(now)) {
        return candidate;
      }
    }
    return null;
  }
}
