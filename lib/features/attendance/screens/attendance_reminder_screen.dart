import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/database/app_database.dart';
import '../services/attendance_reminder_service.dart';

class AttendanceReminderScreen extends ConsumerStatefulWidget {
  const AttendanceReminderScreen({super.key});

  @override
  ConsumerState<AttendanceReminderScreen> createState() => _AttendanceReminderScreenState();
}

class _AttendanceReminderScreenState extends ConsumerState<AttendanceReminderScreen> {
  bool _enabled = false; // Off by default per V2 spec
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  String _repeatMode = 'working_days';
  Set<int> _selectedDays = {1, 2, 3, 4, 5, 6}; // Mon..Sat
  bool _exactAlarmAllowed = true;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _checkExactAlarmStatus();
  }

  Future<void> _checkExactAlarmStatus() async {
    final allowed = await AttendanceReminderService.canScheduleExactAlarms();
    if (mounted) {
      setState(() => _exactAlarmAllowed = allowed);
    }
  }

  Future<void> _loadPrefs() async {
    final db = ref.read(appDatabaseProvider);
    final row = await (db.select(db.attendanceReminderPrefs)..where((t) => t.id.equals(1))).getSingleOrNull();
    if (row != null && mounted) {
      setState(() {
        _enabled = row.enabled;
        _time = TimeOfDay(hour: row.hour, minute: row.minute);
        _repeatMode = row.repeatMode;
        _selectedDays = row.weekdaysCsv
            .split(',')
            .map((e) => int.tryParse(e.trim()))
            .whereType<int>()
            .toSet();
      });
    }
  }

  List<int> get _effectiveWeekdays {
    if (_repeatMode == 'daily') return [1, 2, 3, 4, 5, 6, 7];
    if (_repeatMode == 'working_days') return [1, 2, 3, 4, 5, 6];
    return _selectedDays.toList()..sort();
  }

  Future<void> _save() async {
    if (_enabled) {
      final granted = await AttendanceReminderService.hasNotificationPermission();
      if (!granted && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Notification & Alarm permission is required to ring the attendance alarm.'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
      await _checkExactAlarmStatus();
    }

    final days = _effectiveWeekdays;
    final db = ref.read(appDatabaseProvider);
    await db.into(db.attendanceReminderPrefs).insertOnConflictUpdate(
          AttendanceReminderPrefsCompanion.insert(
            id: const Value(1),
            enabled: Value(_enabled),
            hour: Value(_time.hour),
            minute: Value(_time.minute),
            repeatMode: Value(_repeatMode),
            weekdaysCsv: Value(days.join(',')),
            updatedAt: DateTime.now().toIso8601String(),
          ),
        );

    await AttendanceReminderService.applySchedule(
      enabled: _enabled,
      hour: _time.hour,
      minute: _time.minute,
      weekdays: days,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_enabled ? 'Attendance alarm saved!' : 'Attendance alarms turned off.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final nextDt = _enabled
        ? AttendanceReminderService.previewNextReminder(
            hour: _time.hour,
            minute: _time.minute,
            weekdays: _effectiveWeekdays,
          )
        : null;

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: SwitchListTile(
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
              secondary: const Icon(Icons.alarm_on_rounded, color: AppColors.primary),
              title: const Text('Enable Attendance Alarm', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text('Exact alarm with ringtone, vibration & Snooze/Dismiss controls.'),
            ),
          ),
          if (_enabled && !_exactAlarmAllowed) ...[
            const SizedBox(height: 10),
            Card(
              color: AppColors.warning.withValues(alpha: 0.14),
              child: ListTile(
                leading: const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                title: const Text('Exact Alarm Permission Needed', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: const Text('Tap Allow so the alarm rings exactly on time even in battery saver mode.', style: TextStyle(fontSize: 12)),
                trailing: TextButton(
                  onPressed: () async {
                    await AttendanceReminderService.hasNotificationPermission();
                    await _checkExactAlarmStatus();
                  },
                  child: const Text('Allow'),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.alarm_rounded, color: AppColors.primary),
                  title: const Text('Alarm Time'),
                  trailing: Text(
                    DateFormat('hh:mm a').format(DateTime(2026, 1, 1, _time.hour, _time.minute)),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: _time,
                      builder: (ctx, child) => MediaQuery(
                        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false),
                        child: child ?? const SizedBox.shrink(),
                      ),
                    );
                    if (picked != null) setState(() => _time = picked);
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.repeat_rounded, color: AppColors.primary),
                  title: const Text('Repeat'),
                  trailing: DropdownButton<String>(
                    value: _repeatMode,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'working_days', child: Text('Working Days (Mon–Sat)')),
                      DropdownMenuItem(value: 'daily', child: Text('Daily')),
                      DropdownMenuItem(value: 'selected_days', child: Text('Selected Days')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _repeatMode = v);
                    },
                  ),
                ),
                if (_repeatMode == 'selected_days')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final day in [
                          (1, 'Mon'),
                          (2, 'Tue'),
                          (3, 'Wed'),
                          (4, 'Thu'),
                          (5, 'Fri'),
                          (6, 'Sat'),
                          (7, 'Sun'),
                        ])
                          FilterChip(
                            label: Text(day.$2),
                            selected: _selectedDays.contains(day.$1),
                            onSelected: (sel) {
                              setState(() {
                                if (sel) {
                                  _selectedDays.add(day.$1);
                                } else {
                                  _selectedDays.remove(day.$1);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (nextDt != null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.alarm_rounded, color: AppColors.success),
                title: const Text('Next Scheduled Alarm'),
                subtitle: Text(DateFormat('EEE, dd MMM yyyy · hh:mm a').format(nextDt)),
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              final granted = await AttendanceReminderService.hasNotificationPermission();
              if (!granted) return;
              await AttendanceReminderService.sendTestReminder();
            },
            icon: const Icon(Icons.alarm_add_rounded),
            label: const Text('Test Alarm Ring'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _save,
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
              icon: const Icon(Icons.save_rounded),
              label: const Text('Save Alarm', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Uses Android\'s Alarm clock stream (exact timing, rings continuously with alarm tone & Snooze/Dismiss actions even on Doze or media mute). Never automatically marks you Present.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
