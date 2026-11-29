import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/constants/app_colors.dart';
import 'package:wms_mobile/core/storage/secure_storage.dart';
import 'package:wms_mobile/features/auth/providers/auth_provider.dart';
import 'package:wms_mobile/features/auth/screens/login_screen.dart';

class _TestAuthNotifier extends AuthNotifier {
  final AuthState initialState;
  _TestAuthNotifier([this.initialState = const AuthState()]);

  @override
  AuthState build() => initialState;

  @override
  Future<bool> login(String employeeId, String password) async {
    state = state.copyWith(isLoading: false, error: 'Invalid Employee ID or password');
    return false;
  }
}

class _FakeSecureStorage extends SecureStorage {
  @override
  Future<Map<String, String>?> getPendingResetRequest() async => null;
}

Widget _buildTestLogin({
  required ThemeMode themeMode,
  Size size = const Size(412, 915),
  AuthState initialState = const AuthState(),
}) {
  return ProviderScope(
    overrides: [
      authNotifierProvider.overrideWith(() => _TestAuthNotifier(initialState)),
      secureStorageProvider.overrideWithValue(_FakeSecureStorage()),
    ],
    child: MaterialApp(
      themeMode: themeMode,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary, brightness: Brightness.light),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary, brightness: Brightness.dark),
      ),
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: const LoginScreen(),
      ),
    ),
  );
}

void main() {
  testWidgets('LoginScreen renders cleanly and hides waking banner while loading', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildTestLogin(
      themeMode: ThemeMode.light,
      initialState: const AuthState(isLoading: true),
    ));
    await tester.pump(const Duration(seconds: 4));

    expect(find.text('TULSI SPARE'), findsOneWidget);
    expect(find.text('Warehouse Scanner'), findsOneWidget);
    expect(find.text('Employee Login'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Remember me'), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
    expect(find.text('Signing in...'), findsOneWidget);
    expect(find.text('Connecting to server (waking up)...'), findsNothing);
  });

  testWidgets('LoginScreen validation warnings and error banners disappear after 3 seconds', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildTestLogin(themeMode: ThemeMode.light));
    await tester.pumpAndSettle();

    // Tap Login empty -> validation warnings show
    await tester.tap(find.text('Login'));
    await tester.pump();
    expect(find.text('Employee ID is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);

    // Wait 3.1s -> validation warnings auto-clear
    await tester.pump(const Duration(milliseconds: 3100));
    await tester.pump();
    expect(find.text('Employee ID is required'), findsNothing);
    expect(find.text('Password is required'), findsNothing);

    // Enter credentials & trigger login error -> error shows then disappears after 3s
    await tester.enterText(find.byType(TextFormField).first, 'TS1001');
    await tester.enterText(find.byType(TextFormField).last, 'wrongpass');
    await tester.tap(find.text('Login'));
    await tester.pump();
    expect(find.text('Invalid Employee ID or password'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 3100));
    await tester.pump();
    expect(find.text('Invalid Employee ID or password'), findsNothing);
  });

  testWidgets('LoginScreen renders cleanly in dark mode on compact viewport', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildTestLogin(themeMode: ThemeMode.dark, size: const Size(360, 640)));
    await tester.pumpAndSettle();

    expect(find.text('Employee Login'), findsOneWidget);
    expect(find.text('Secure employee access'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
