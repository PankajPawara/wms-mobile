import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class AttendanceReminderService {
  AttendanceReminderService._();

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _tzInitialized = false;
  static bool _channelCreated = false;
  static const int _baseReminderId = 7100;
  static const int _snoozeAlarmId = 7198;
  static const int _testAlarmId = 7199;
  static const String _channelId = 'attendance_alarm_v1';
  static const String _channelName = 'Attendance Alarm';
  static const String _alarmToneUri = 'content://settings/system/alarm_alert';
  static final Int64List _alarmVibrationPattern = Int64List.fromList(const [0, 700, 350, 700, 350, 700]);
  static final Int32List _insistentFlag = Int32List.fromList(const [4]); // Notification.FLAG_INSISTENT

  static void _ensureTimezone() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    _tzInitialized = true;
  }

  /// Ensures the dedicated Android alarm audio channel exists with USAGE_ALARM.
  static Future<void> ensureAlarmChannel() async {
    if (_channelCreated) return;
    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      await androidImpl.createNotificationChannel(
        AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: 'Exact daily alarm to mark your personal attendance log.',
          importance: Importance.max,
          playSound: true,
          sound: const UriAndroidNotificationSound(_alarmToneUri),
          audioAttributesUsage: AudioAttributesUsage.alarm,
          enableVibration: true,
          vibrationPattern: _alarmVibrationPattern,
          enableLights: true,
        ),
      );
    }
    _channelCreated = true;
  }

  static AndroidNotificationDetails _buildAlarmDetails({bool insistent = true}) {
    return AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Exact daily alarm to mark your personal attendance log.',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      playSound: true,
      sound: const UriAndroidNotificationSound(_alarmToneUri),
      enableVibration: true,
      vibrationPattern: _alarmVibrationPattern,
      fullScreenIntent: true,
      autoCancel: false,
      additionalFlags: insistent ? _insistentFlag : null,
      actions: const [
        AndroidNotificationAction(
          'open_attendance',
          'Open Attendance',
          showsUserInterface: true,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          'snooze_10m',
          'Snooze 10m',
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          'dismiss_alarm',
          'Dismiss',
          cancelNotification: true,
        ),
      ],
    );
  }

  static Future<bool> canScheduleExactAlarms() async {
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final canExact = await androidImpl?.canScheduleExactNotifications();
      return canExact ?? true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasNotificationPermission() async {
    final status = await Permission.notification.status;
    if (!status.isGranted) {
      final req = await Permission.notification.request();
      if (!req.isGranted) return false;
    }

    // Request Android 12+ exact alarm & Android 14+ full-screen alarm permissions cleanly
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl != null) {
        final canExact = await androidImpl.canScheduleExactNotifications();
        if (canExact == false) {
          await androidImpl.requestExactAlarmsPermission();
        }
        await androidImpl.requestFullScreenIntentPermission();
      }
    } catch (_) {}

    return true;
  }

  static Future<void> cancelAllReminders() async {
    for (int weekday = 1; weekday <= 7; weekday++) {
      await _plugin.cancel(_baseReminderId + weekday);
    }
    await _plugin.cancel(_snoozeAlarmId);
    await _plugin.cancel(_testAlarmId);
  }

  static Future<void> _zonedScheduleWithAlarmFallback({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    final details = NotificationDetails(
      android: _buildAlarmDetails(),
      iOS: const DarwinNotificationDetails(presentSound: true, presentAlert: true),
    );

    final modes = [
      AndroidScheduleMode.alarmClock,
      AndroidScheduleMode.exactAllowWhileIdle,
      AndroidScheduleMode.inexactAllowWhileIdle,
    ];

    for (final mode in modes) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          scheduledDate,
          details,
          payload: '/attendance',
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.wallClockTime,
          matchDateTimeComponents: matchDateTimeComponents,
        );
        return;
      } catch (e) {
        if (kDebugMode) debugPrint('[AttendanceAlarm] $mode failed ($id): $e');
      }
    }
  }

  /// Schedules weekly wall-clock exact alarms cleanly without duplicates.
  /// Never automatically marks attendance Present when triggered.
  static Future<void> applySchedule({
    required bool enabled,
    required int hour,
    required int minute,
    required List<int> weekdays,
  }) async {
    _ensureTimezone();
    await ensureAlarmChannel();
    await cancelAllReminders();
    if (!enabled || weekdays.isEmpty) return;

    final now = tz.TZDateTime.now(tz.local);
    for (final day in weekdays) {
      if (day < 1 || day > 7) continue;
      var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      while (scheduled.weekday != day || scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      await _zonedScheduleWithAlarmFallback(
        id: _baseReminderId + day,
        title: 'Attendance Alarm',
        body: 'Time to log today\'s personal attendance status.',
        scheduledDate: scheduled,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      );
    }
  }

  /// Schedules a 10-minute snooze alarm using exact AlarmClock scheduling.
  static Future<void> snoozeAlarm({Duration delay = const Duration(minutes: 10)}) async {
    _ensureTimezone();
    await ensureAlarmChannel();
    final target = tz.TZDateTime.now(tz.local).add(delay);
    await _zonedScheduleWithAlarmFallback(
      id: _snoozeAlarmId,
      title: 'Attendance Alarm (Snoozed)',
      body: 'Reminder to log today\'s personal attendance status.',
      scheduledDate: target,
    );
  }

  /// Rings the real alarm notification immediately so the user can test sound, vibration, and buttons.
  static Future<void> sendTestReminder() async {
    await ensureAlarmChannel();
    await _plugin.show(
      _testAlarmId,
      'Attendance Alarm (Test)',
      'Tap Dismiss or Open Attendance to stop the alarm.',
      NotificationDetails(
        android: _buildAlarmDetails(),
        iOS: const DarwinNotificationDetails(presentSound: true, presentAlert: true),
      ),
      payload: '/attendance',
    );
  }

  /// Handles foreground & background alarm action taps (`Open Attendance`, `Snooze 10m`, `Dismiss`).
  /// Returns an in-app route payload to navigate to if UI should open, or `null`.
  static Future<String?> handleAlarmNotificationResponse(
    NotificationResponse response, {
    bool initializeInBackground = false,
  }) async {
    if (initializeInBackground) {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
    }

    if (response.id != null) {
      await _plugin.cancel(response.id!);
    }

    if (response.actionId == 'snooze_10m') {
      await snoozeAlarm();
      return null;
    }
    if (response.actionId == 'dismiss_alarm') {
      return null;
    }

    final payload = response.payload;
    if (response.actionId == 'open_attendance' || (payload != null && payload.startsWith('/'))) {
      return (payload != null && payload.startsWith('/')) ? payload : '/attendance';
    }
    return null;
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
