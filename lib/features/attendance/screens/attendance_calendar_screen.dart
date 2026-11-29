import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers/page_cache_provider.dart';

class AttendanceCalendarScreen extends ConsumerStatefulWidget {
  const AttendanceCalendarScreen({super.key});

  /// Same day + up to 7 days after (locked beyond 7 days or future dates).
  static bool isDateEditable(DateTime date, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final target = DateTime(date.year, date.month, date.day);
    final diffDays = today.difference(target).inDays;
    return diffDays >= 0 && diffDays <= 7;
  }

  /// Helper used both by UI and tests to resolve effective status for a calendar day:
  /// Sunday defaults to `weekly_off` unless explicitly recorded otherwise.
  static String? effectiveStatusForDate(DateTime date, String? recordedStatus) {
    if (recordedStatus != null && recordedStatus.isNotEmpty) return recordedStatus;
    if (date.weekday == DateTime.sunday) return 'weekly_off';
    return null;
  }

  @override
  ConsumerState<AttendanceCalendarScreen> createState() => _AttendanceCalendarScreenState();
}

class _AttendanceCalendarScreenState extends ConsumerState<AttendanceCalendarScreen> {
  static const Color _weeklyOffColor = Color(0xFF0D9488);

  DateTime _visibleMonth = DateTime(DateTime.now().year, DateTime.now().month);
  Map<String, AttendanceSelfRecord> _recordsByDate = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadMonth();
  }

  String _dateKey(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);
  String get _monthParam => DateFormat('yyyy-MM').format(_visibleMonth);

  bool _isEditable(DateTime date) => AttendanceCalendarScreen.isDateEditable(date);

  Future<void> _loadMonth({bool forceSync = false}) async {
    final monthKey = _monthParam;
    final cachedMap = ref.read(attendanceMonthCacheProvider);
    final cachedMonth = cachedMap[monthKey];

    if (cachedMonth != null && !forceSync) {
      setState(() {
        _recordsByDate = cachedMonth.records;
        _isLoading = false;
      });
      if (DateTime.now().difference(cachedMonth.syncedAt) < const Duration(minutes: 2)) {
        return;
      }
    } else if (_recordsByDate.isEmpty) {
      setState(() => _isLoading = true);
    }

    final db = ref.read(appDatabaseProvider);
    final localRows = await (db.select(db.attendanceSelfRecords)
          ..where((t) => t.attendanceDate.like('$monthKey-%')))
        .get();
    final map = <String, AttendanceSelfRecord>{for (final r in localRows) r.attendanceDate: r};
    if (mounted) {
      setState(() {
        _recordsByDate = map;
        _isLoading = false;
      });
    }

    try {
      final res = await ref.read(apiClientProvider).get(
            ApiEndpoints.attendanceMy,
            queryParams: {'month': monthKey},
          );
      final rawList = (res['data']?['records'] as List<dynamic>?) ?? [];
      for (final raw in rawList) {
        final m = raw as Map<String, dynamic>;
        final entry = AttendanceSelfRecordsCompanion.insert(
          attendanceDate: m['attendance_date'].toString(),
          selfStatus: m['self_status'].toString(),
          note: Value((m['note'] ?? '').toString()),
          recordedAt: (m['recorded_at'] ?? DateTime.now().toIso8601String()).toString(),
          isSynced: const Value(1),
        );
        await db.into(db.attendanceSelfRecords).insertOnConflictUpdate(entry);
      }

      final refreshed = await (db.select(db.attendanceSelfRecords)
            ..where((t) => t.attendanceDate.like('$monthKey-%')))
          .get();
      final nextRecords = {for (final r in refreshed) r.attendanceDate: r};
      ref.read(attendanceMonthCacheProvider.notifier).state = {
        ...ref.read(attendanceMonthCacheProvider),
        monthKey: AttendanceMonthCache(records: nextRecords, syncedAt: DateTime.now()),
      };
      if (mounted) {
        setState(() {
          _recordsByDate = nextRecords;
        });
      }
    } catch (_) {
      // Offline mode safely displays local personal tracker records
    }
  }

  Future<void> _openMarkSheet(DateTime date) async {
    final key = _dateKey(date);
    final existing = _recordsByDate[key];
    final canEdit = _isEditable(date);
    final isSunday = date.weekday == DateTime.sunday;
    String selectedStatus = existing?.selfStatus ?? (isSunday ? 'weekly_off' : 'present');
    final noteController = TextEditingController(text: existing?.note ?? '');
    bool isSaving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    DateFormat('EEE, dd MMM yyyy').format(date),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center,
                  ),
                  if (isSunday && existing == null) ...[
                    const SizedBox(height: 6),
                    const Text(
                      'Default Weekly Off (Sunday) — tap Save to confirm or choose another status',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: _weeklyOffColor, fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 12),
                  for (final opt in [
                    ('present', 'Present', 'Full working day', Icons.check_circle_rounded, AppColors.success),
                    ('half_day', 'Half Day', 'Worked for half day', Icons.timelapse_rounded, AppColors.warning),
                    ('absent', 'Absent', 'Not working', Icons.cancel_rounded, AppColors.danger),
                    ('leave', 'Leave', 'Approved / planned leave', Icons.event_busy_rounded, AppColors.primary),
                    ('late', 'Late', 'Arrived late', Icons.schedule_rounded, Colors.deepOrange),
                    (
                      'weekly_off',
                      'Weekly Off',
                      isSunday ? 'Default Sunday weekly rest day' : 'Scheduled rest / alternate weekly off',
                      Icons.weekend_rounded,
                      _weeklyOffColor,
                    ),
                  ])
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(opt.$4, color: opt.$5),
                        title: Text(opt.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(opt.$3, style: const TextStyle(fontSize: 12)),
                        trailing: Icon(
                          selectedStatus == opt.$1 ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: selectedStatus == opt.$1 ? AppColors.primary : Colors.grey,
                        ),
                        onTap: canEdit ? () => setModalState(() => selectedStatus = opt.$1) : null,
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteController,
                    enabled: canEdit,
                    maxLength: 300,
                    decoration: InputDecoration(
                      labelText: 'Private Note (Optional)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (canEdit)
                    SizedBox(
                      height: 48,
                      child: FilledButton.icon(
                        onPressed: isSaving
                            ? null
                            : () async {
                                setModalState(() => isSaving = true);
                                await _saveRecord(key, selectedStatus, noteController.text.trim());
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                        style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                        icon: const Icon(Icons.check),
                        label: Text(isSaving ? 'Saving...' : 'Save Personal Record'),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Entries can only be edited on the same day or up to 7 days after.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      context.push('/requests/new?type=attendance_query&date=${Uri.encodeComponent(key)}');
                    },
                    icon: const Icon(Icons.support_agent_rounded, size: 18),
                    label: const Text('Report Attendance / Payout Discrepancy to Admin'),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline_rounded, size: 18, color: AppColors.primary),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'This is your personal attendance record for tracking only. It is not linked to the official biometric system. Contact an admin if payout counts differ.',
                            style: TextStyle(fontSize: 12, height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveRecord(String dateKey, String status, String note) async {
    final db = ref.read(appDatabaseProvider);
    final nowIso = DateTime.now().toIso8601String();

    await db.into(db.attendanceSelfRecords).insertOnConflictUpdate(
          AttendanceSelfRecordsCompanion.insert(
            attendanceDate: dateKey,
            selfStatus: status,
            note: Value(note),
            recordedAt: nowIso,
            isSynced: const Value(0),
          ),
        );

    try {
      await ref.read(apiClientProvider).put(
        ApiEndpoints.attendanceMy,
        data: {'attendance_date': dateKey, 'self_status': status, 'note': note},
      );
      await (db.update(db.attendanceSelfRecords)..where((t) => t.attendanceDate.equals(dateKey))).write(
        const AttendanceSelfRecordsCompanion(isSynced: Value(1)),
      );
    } catch (_) {
      // Saved locally offline cleanly
    }

    await _loadMonth(forceSync: true);
  }

  Color _statusColor(String? status) {
    return switch (status) {
      'present' => AppColors.success,
      'half_day' => AppColors.warning,
      'absent' => AppColors.danger,
      'leave' => AppColors.primary,
      'late' => Colors.deepOrange,
      'weekly_off' => _weeklyOffColor,
      _ => Colors.transparent,
    };
  }

  @override
  Widget build(BuildContext context) {
    final firstDay = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    final leadingBlanks = firstDay.weekday % 7; // Sunday = 0 column

    int present = 0, halfDay = 0, absent = 0, leave = 0, weeklyOff = 0;
    for (int dayNum = 1; dayNum <= daysInMonth; dayNum++) {
      final cellDate = DateTime(_visibleMonth.year, _visibleMonth.month, dayNum);
      final rec = _recordsByDate[_dateKey(cellDate)];
      final effective = AttendanceCalendarScreen.effectiveStatusForDate(cellDate, rec?.selfStatus);
      if (effective == 'present') present++;
      if (effective == 'half_day') halfDay++;
      if (effective == 'absent') absent++;
      if (effective == 'leave') leave++;
      if (effective == 'weekly_off') weeklyOff++;
    }

    final today = DateTime.now();

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.chevron_left_rounded),
                          onPressed: () {
                            setState(() => _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month - 1));
                            _loadMonth();
                          },
                        ),
                        Text(
                          DateFormat('MMM yyyy').format(_visibleMonth),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right_rounded),
                          onPressed: () {
                            setState(() => _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1));
                            _loadMonth();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        for (final d in ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'])
                          Expanded(
                            child: Text(
                              d,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: d == 'Sun' ? FontWeight.bold : FontWeight.w600,
                                color: d == 'Sun'
                                    ? _weeklyOffColor
                                    : Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_isLoading)
                      const Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator())
                    else
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                        itemCount: leadingBlanks + daysInMonth,
                        itemBuilder: (context, idx) {
                          if (idx < leadingBlanks) return const SizedBox.shrink();
                          final dayNum = idx - leadingBlanks + 1;
                          final cellDate = DateTime(_visibleMonth.year, _visibleMonth.month, dayNum);
                          final rec = _recordsByDate[_dateKey(cellDate)];
                          final effective =
                              AttendanceCalendarScreen.effectiveStatusForDate(cellDate, rec?.selfStatus);
                          final isToday = cellDate.year == today.year &&
                              cellDate.month == today.month &&
                              cellDate.day == today.day;
                          final statusColor = _statusColor(effective);

                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _openMarkSheet(cellDate),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isToday
                                    ? AppColors.primary
                                    : effective != null
                                        ? statusColor.withValues(alpha: 0.16)
                                        : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: isToday
                                    ? null
                                    : Border.all(
                                        color: effective != null
                                            ? statusColor.withValues(alpha: 0.45)
                                            : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4),
                                      ),
                              ),
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$dayNum',
                                    style: TextStyle(
                                      fontWeight: isToday || effective != null ? FontWeight.bold : FontWeight.normal,
                                      color: isToday
                                          ? Colors.white
                                          : (effective == 'weekly_off' ? _weeklyOffColor : null),
                                    ),
                                  ),
                                  if (effective != null && !isToday)
                                    Text(
                                      effective == 'weekly_off'
                                          ? 'OFF'
                                          : effective == 'present'
                                              ? 'P'
                                              : effective == 'half_day'
                                                  ? 'HD'
                                                  : effective == 'absent'
                                                      ? 'A'
                                                      : effective == 'leave'
                                                          ? 'L'
                                                          : 'LT',
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        color: statusColor,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 12),
                    const Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        _LegendDot(color: AppColors.success, label: 'Present'),
                        _LegendDot(color: AppColors.warning, label: 'Half Day'),
                        _LegendDot(color: AppColors.danger, label: 'Absent'),
                        _LegendDot(color: AppColors.primary, label: 'Leave'),
                        _LegendDot(color: _weeklyOffColor, label: 'Weekly Off (Sun default)'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This Month (${DateFormat('MMM yyyy').format(_visibleMonth)})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _SummaryTile(count: present, label: 'Present', color: AppColors.success),
                        _SummaryTile(count: halfDay, label: 'Half Day', color: AppColors.warning),
                        _SummaryTile(count: absent, label: 'Absent', color: AppColors.danger),
                        _SummaryTile(count: leave, label: 'Leave', color: AppColors.primary),
                        _SummaryTile(count: weeklyOff, label: 'Weekly Off', color: _weeklyOffColor),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: () => _openMarkSheet(DateTime.now()),
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                icon: const Icon(Icons.event_available_rounded),
                label: const Text("Mark Today's Status", style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => context.push('/requests/new?type=payout_query'),
              icon: const Icon(Icons.support_agent_rounded, size: 18),
              label: const Text('Report Attendance / Payout Discrepancy'),
            ),
            const SizedBox(height: 10),
            Text(
              'Personal consistency log only (not linked to official biometric attendance). Sunday defaults to Weekly Off.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11.5)),
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final int count;
  final String label;
  final Color color;
  const _SummaryTile({required this.count, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2.5),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text('$count', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}
