import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wms_mobile/core/storage/secure_storage.dart';
import 'package:wms_mobile/features/auth/providers/auth_provider.dart';
import 'package:wms_mobile/features/auth/screens/forgot_password_screen.dart';
import 'package:wms_mobile/features/notifications/models/notification_model.dart';
import 'package:wms_mobile/features/notifications/providers/notification_provider.dart';

class _FakeAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class _InMemorySecureStorage extends SecureStorage {
  Map<String, String>? pending;

  @override
  Future<void> savePendingResetRequest({
    required String requestId,
    required String requestSecret,
    required String employeeId,
    String notifiedStatus = '',
  }) async {
    pending = {
      'requestId': requestId,
      'requestSecret': requestSecret,
      'employeeId': employeeId,
      'notifiedStatus': notifiedStatus,
    };
  }

  @override
  Future<Map<String, String>?> getPendingResetRequest() async => pending;

  @override
  Future<void> setPendingResetNotifiedStatus(String status) async {
    if (pending != null) pending!['notifiedStatus'] = status;
  }

  @override
  Future<void> clearPendingResetRequest() async {
    pending = null;
  }
}

class _FakeNotif extends NotificationNotifier {
  String decision = 'PENDING';

  @override
  Future<List<NotificationModel>> build() async => const [];

  @override
  Future<({bool success, String message, String? requestId, String? requestSecret, String? employeeId})>
      requestPasswordResetDetailed(String employeeId, {String? fcmToken}) async {
    final storage = ref.read(secureStorageProvider);
    await storage.savePendingResetRequest(
      requestId: 'req_1',
      requestSecret: 'sec_1',
      employeeId: employeeId,
      notifiedStatus: 'PENDING',
    );
    return (
      success: true,
      message: 'Password reset request submitted successfully',
      requestId: 'req_1',
      requestSecret: 'sec_1',
      employeeId: employeeId,
    );
  }

  @override
  Future<Map<String, dynamic>?> checkPendingResetStatus() async {
    if (decision == 'PENDING') {
      return {
        'request_id': 'req_1',
        'employee_id': 'TS1008',
        'status': 'PENDING',
        'title': 'Reset Request Pending',
        'message': 'Waiting for administrator approval.',
      };
    }
    if (decision == 'REJECTED') {
      return {
        'request_id': 'req_1',
        'employee_id': 'TS1008',
        'status': 'REJECTED',
        'title': 'Password Reset Rejected',
        'message': 'Your password reset request was REJECTED by the administrator.',
      };
    }
    return {
      'request_id': 'req_1',
      'employee_id': 'TS1008',
      'status': 'APPROVED',
      'notification_id': 'notif_1',
      'title': 'Password Reset Approved',
      'message': 'Sign in with your temporary password to set a new password.',
    };
  }
}

void main() {
  testWidgets('Forgot Password -> Pending -> Approved decision returns user cleanly to Login', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = _InMemorySecureStorage();
    final fakeNotif = _FakeNotif();

    final router = GoRouter(
      initialLocation: '/forgot-password',
      routes: [
        GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Center(child: Text('LOGIN_PAGE'))),
        ),
        GoRoute(
          path: '/forgot-password',
          builder: (_, __) => const ForgotPasswordScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          authNotifierProvider.overrideWith(_FakeAuth.new),
          notificationNotifierProvider.overrideWith(() => fakeNotif),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Submit request
    await tester.enterText(find.byType(TextFormField).first, 'TS1008');
    await tester.tap(find.text('Request Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Reset Request Pending (TS1008)'), findsOneWidget);

    // Admin approves (resets to default Pass@1234 + is_first_login=true)
    fakeNotif.decision = 'APPROVED';
    await tester.tap(find.text('Check Admin Decision'));
    await tester.pumpAndSettle();

    expect(find.text('Password Reset Approved (TS1008)'), findsOneWidget);
    expect(find.text('Back to Login'), findsOneWidget);

    await tester.tap(find.text('Back to Login'));
    await tester.pumpAndSettle();
    expect(find.text('LOGIN_PAGE'), findsOneWidget);
  });
}
