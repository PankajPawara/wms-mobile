import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/constants/app_colors.dart';
import 'package:wms_mobile/core/network/api_client.dart';
import 'package:wms_mobile/core/storage/secure_storage.dart';
import 'package:wms_mobile/features/auth/models/user_model.dart';
import 'package:wms_mobile/features/auth/providers/auth_provider.dart';
import 'package:wms_mobile/features/auth/repositories/auth_repository.dart';
import 'package:wms_mobile/features/auth/screens/login_screen.dart';

class _MemorySecureStorage extends SecureStorage {
  String? _token;
  final Map<String, String?> _user = {};

  @override
  Future<void> saveToken(String token) async => _token = token;

  @override
  Future<String?> getToken() async => _token;

  @override
  Future<void> saveUser({
    required String id,
    required String employeeId,
    required String name,
    required String role,
  }) async {
    _user['id'] = id;
    _user['employeeId'] = employeeId;
    _user['name'] = name;
    _user['role'] = role;
  }

  @override
  Future<Map<String, String?>> getUser() async => Map<String, String?>.from(_user);

  @override
  Future<void> clearAll() async {
    _token = null;
    _user.clear();
  }

  @override
  Future<bool> isLoggedIn() async => _token != null && _token!.isNotEmpty;
}

class _FakeAuthRepository implements AuthRepository {
  int logoutCalls = 0;
  Exception? nextLoginError;

  @override
  Future<({UserModel user, bool isFirstLogin})> login(
    String employeeId,
    String password,
  ) async {
    if (nextLoginError != null) throw nextLoginError!;
    return (
      user: UserModel(
        id: 'u1',
        employeeId: employeeId.toUpperCase(),
        name: 'Test Picker',
        mobile: '9999999999',
        email: 'picker@tulsispare.com',
        role: 'picker',
        status: 'active',
        isFirstLogin: false,
      ),
      isFirstLogin: false,
    );
  }

  @override
  Future<void> changePassword(String currentPassword, String newPassword) async {}

  @override
  Future<UserModel> getMe() async => throw UnimplementedError();

  @override
  Future<void> logout() async {
    logoutCalls++;
  }
}

class _MutableAuthNotifier extends AuthNotifier {
  final AuthState initial;
  _MutableAuthNotifier(this.initial);

  @override
  AuthState build() => initial;
}

void main() {
  test('Failed 401 login keeps descriptive error without triggering logout loop', () async {
    final fakeRepo = _FakeAuthRepository()
      ..nextLoginError = ApiException(
        message: 'Invalid Employee ID or password',
        errorCode: 'UNAUTHORIZED',
        statusCode: 401,
      );
    final storage = _MemorySecureStorage();

    final container = ProviderContainer(
      overrides: [
        secureStorageProvider.overrideWithValue(storage),
        authRepositoryProvider.overrideWithValue(fakeRepo),
      ],
    );
    addTearDown(container.dispose);

    // Seed stale unauthenticated event from earlier requests to ensure login clears it.
    container.read(unauthenticatedEventProvider.notifier).state = true;

    final ok = await container
        .read(authNotifierProvider.notifier)
        .login('TS1001', 'wrong');
    final authState = container.read(authNotifierProvider);

    expect(ok, isFalse);
    expect(authState.status, AuthStatus.unauthenticated);
    expect(authState.error, 'Invalid Employee ID or password');
    expect(container.read(unauthenticatedEventProvider), isFalse);
    expect(fakeRepo.logoutCalls, 0);
  });

  test('429 rate-limit error preserves wait message cleanly on login failure', () async {
    final fakeRepo = _FakeAuthRepository()
      ..nextLoginError = ApiException(
        message: 'Too many authentication attempts. Please try again later.',
        errorCode: 'RATE_LIMITED',
        statusCode: 429,
        retryAfterSeconds: 60,
      );
    final storage = _MemorySecureStorage();

    final container = ProviderContainer(
      overrides: [
        secureStorageProvider.overrideWithValue(storage),
        authRepositoryProvider.overrideWithValue(fakeRepo),
      ],
    );
    addTearDown(container.dispose);

    final ok = await container
        .read(authNotifierProvider.notifier)
        .login('TS1001', 'Pass@1234');
    expect(ok, isFalse);
    expect(
      container.read(authNotifierProvider).error,
      'Too many authentication attempts. Please try again later.',
    );
  });

  test('handleSessionExpired logs out authenticated user once with message and ignores repeats', () async {
    final fakeRepo = _FakeAuthRepository();
    final storage = _MemorySecureStorage();

    final container = ProviderContainer(
      overrides: [
        secureStorageProvider.overrideWithValue(storage),
        authRepositoryProvider.overrideWithValue(fakeRepo),
      ],
    );
    addTearDown(container.dispose);

    final ok = await container
        .read(authNotifierProvider.notifier)
        .login('TS1001', 'Pass@1234');
    expect(ok, isTrue);
    expect(container.read(authNotifierProvider).status, AuthStatus.authenticated);

    await container.read(authNotifierProvider.notifier).handleSessionExpired();
    expect(container.read(authNotifierProvider).status, AuthStatus.unauthenticated);
    expect(
      container.read(authNotifierProvider).error,
      'Your session has expired. Please sign in again.',
    );
    expect(fakeRepo.logoutCalls, 1);

    // Calling again while unauthenticated must be a no-op
    await container.read(authNotifierProvider.notifier).handleSessionExpired();
    expect(fakeRepo.logoutCalls, 1);
  });

  testWidgets('LoginScreen displays auth error alert cleanly and dismisses on tap', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(
            () => _MutableAuthNotifier(
              const AuthState(
                status: AuthStatus.unauthenticated,
                error: 'Invalid Employee ID or password',
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary),
          ),
          home: const LoginScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Invalid Employee ID or password'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss error'));
    await tester.pump();
    expect(find.text('Invalid Employee ID or password'), findsNothing);
  });
}
