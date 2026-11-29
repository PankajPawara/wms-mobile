import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/database/app_database.dart';
import 'package:wms_mobile/core/network/api_client.dart';
import 'package:wms_mobile/core/storage/secure_storage.dart';
import 'package:wms_mobile/features/announcements/screens/notices_screen.dart';
import 'package:wms_mobile/features/attendance/screens/attendance_calendar_screen.dart';
import 'package:wms_mobile/features/auth/models/user_model.dart';
import 'package:wms_mobile/features/auth/providers/auth_provider.dart';
import 'package:wms_mobile/features/notifications/models/notification_model.dart';
import 'package:wms_mobile/features/notifications/providers/notification_provider.dart';
import 'package:wms_mobile/features/requests/screens/employee_request_screen.dart';
import 'package:wms_mobile/shared/utils/communication_styles.dart';

class _PickerAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        user: UserModel(
          id: 'u1',
          employeeId: 'TS1008',
          name: 'Test Picker',
          mobile: '',
          email: '',
          role: 'picker',
          status: 'active',
          isFirstLogin: false,
        ),
      );
}

class _EmptyNotif extends NotificationNotifier {
  @override
  Future<List<NotificationModel>> build() async => const [];
}

class _RecordingApi extends ApiClient {
  final List<String> postedPaths = [];
  bool offline = false;

  _RecordingApi() : super(SecureStorage());

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParams}) async {
    if (offline) throw Exception('Offline');
    if (path == '/communications') {
      return {
        'data': {
          'items': [
            {
              'id': 'c1',
              'source': 'communication',
              'category': 'announcement',
              'title': 'Team Briefing',
              'body': 'Warehouse briefing tomorrow morning.',
              'priority': 'high',
              'visibility': 'public',
              'sender_name': 'Admin',
              'is_pinned': true,
              'is_read': false,
              'published_at': '2026-11-29T10:00:00.000Z',
            },
            {
              'id': 'c2',
              'source': 'communication',
              'category': 'notice',
              'title': 'Rack Label Audit',
              'body': 'Verify bay B2 labels.',
              'priority': 'normal',
              'visibility': 'public',
              'sender_name': 'Supervisor',
              'is_pinned': false,
              'is_read': true,
              'published_at': '2026-11-29T09:00:00.000Z',
            },
            {
              'id': 'r1',
              'source': 'request',
              'category': 'request',
              'request_code': 'REQ-20261129-001',
              'request_type': 'attendance_query',
              'request_status': 'responded',
              'title': 'Sunday Shift Confirmation',
              'body': 'Confirmed extra Sunday attendance.',
              'priority': 'normal',
              'visibility': 'personal',
              'sender_name': 'Test Picker',
              'is_read': false,
              'published_at': '2026-11-29T11:00:00.000Z',
            },
          ],
        },
      };
    }
    return {'data': {}};
  }

  @override
  Future<Map<String, dynamic>> post(String path, {dynamic data, ProgressCallback? onSendProgress}) async {
    if (offline) throw Exception('Offline');
    postedPaths.add(path);
    return {'data': {'success': true}};
  }
}

void main() {
  test('CommunicationStyles covers all 5 categories and 4 priority levels distinctly', () {
    final keys = ['announcement', 'notice', 'update', 'event', 'request']
        .map((c) => CommunicationStyles.category(c).label)
        .toSet();
    expect(keys, {'Announcement', 'Notice', 'Update', 'Event', 'Request'});

    final prios = ['low', 'normal', 'high', 'urgent']
        .map((p) => CommunicationStyles.priority(p).label)
        .toSet();
    expect(prios, {'Low', 'Normal', 'High', 'Urgent'});
  });

  test('AttendanceCalendarScreen defaults Sunday to Weekly Off while preserving explicit overrides', () {
    final sun = DateTime(2026, 11, 29); // Sunday
    final mon = DateTime(2026, 11, 30); // Monday

    expect(AttendanceCalendarScreen.effectiveStatusForDate(sun, null), 'weekly_off');
    expect(AttendanceCalendarScreen.effectiveStatusForDate(sun, 'present'), 'present');
    expect(AttendanceCalendarScreen.effectiveStatusForDate(mon, null), isNull);
    expect(AttendanceCalendarScreen.effectiveStatusForDate(mon, 'weekly_off'), 'weekly_off');
  });

  testWidgets('NoticesScreen filters categories, auto-marks read on open, and queues offline read', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final api = _RecordingApi();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(api),
          authNotifierProvider.overrideWith(_PickerAuth.new),
          notificationNotifierProvider.overrideWith(_EmptyNotif.new),
        ],
        child: const MaterialApp(
          home: Scaffold(body: NoticesScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Team Briefing'), findsOneWidget);
    expect(find.text('Rack Label Audit'), findsOneWidget);
    expect(find.text('Sunday Shift Confirmation'), findsOneWidget);

    // Filter by Request category
    final requestChip = find.widgetWithText(ChoiceChip, 'Request');
    await tester.ensureVisible(requestChip);
    await tester.pumpAndSettle();
    await tester.tap(requestChip);
    await tester.pumpAndSettle();
    expect(find.text('Sunday Shift Confirmation'), findsOneWidget);
    expect(find.text('Team Briefing'), findsNothing);

    // Switch back to All and tap unread 'Team Briefing' -> auto-marks read
    final allChip = find.widgetWithText(ChoiceChip, 'All');
    await tester.ensureVisible(allChip);
    await tester.pumpAndSettle();
    await tester.tap(allChip);
    await tester.pumpAndSettle();

    // Go offline before tapping 'Team Briefing' -> queued in SyncQueues!
    api.offline = true;
    await tester.tap(find.text('Team Briefing'));
    await tester.pumpAndSettle();

    final row = await (db.select(db.announcements)..where((t) => t.id.equals('c1'))).getSingle();
    expect(row.isRead, isTrue);

    final queued = await db.select(db.syncQueues).get();
    expect(queued.length, 1);
    expect(queued.first.entityType, 'comm_read');
    expect(jsonDecode(queued.first.payload)['id'], 'c1');

    // Clean unmount before closing DB
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  });

  testWidgets('EmployeeRequestScreen enforces Admin-only recipient and blocks secret leaks', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(_PickerAuth.new),
          notificationNotifierProvider.overrideWith(_EmptyNotif.new),
        ],
        child: const MaterialApp(
          home: Scaffold(body: EmployeeRequestScreen(initialType: 'attendance_query')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Recipient: Administrators Only'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Att check');
    await tester.enterText(find.byType(TextFormField).last, 'pass@9999');
    await tester.tap(find.text('Send Request to Admin'));
    await tester.pump();

    expect(find.text('Do not enter passwords or secrets in request messages.'), findsOneWidget);
  });
}
