import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/database/app_database.dart';
import 'package:wms_mobile/core/network/api_client.dart';
import 'package:wms_mobile/core/router/app_router.dart';
import 'package:wms_mobile/core/storage/secure_storage.dart';
import 'package:wms_mobile/features/auth/models/user_model.dart';
import 'package:wms_mobile/features/auth/providers/auth_provider.dart';
import 'package:wms_mobile/features/notifications/models/notification_model.dart';
import 'package:wms_mobile/features/notifications/providers/notification_provider.dart';

class _FakeAuth extends AuthNotifier {
  final String role;
  _FakeAuth({this.role = 'picker'});

  @override
  AuthState build() => AuthState(
        status: AuthStatus.authenticated,
        user: UserModel(
          id: 'u1',
          employeeId: role == 'admin' ? 'TS0001' : 'TS1001',
          name: 'Test User',
          mobile: '',
          email: '',
          role: role,
          status: 'active',
          isFirstLogin: false,
        ),
      );
}

class _FakeNotif extends NotificationNotifier {
  @override
  Future<List<NotificationModel>> build() async => const [];
}

class _FakeApi extends ApiClient {
  _FakeApi() : super(SecureStorage());

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParams}) async {
    if (path == '/inventory/version') {
      return {
        'data': {'version': 'v1'}
      };
    }
    return {'data': {}};
  }
}

void main() {
  testWidgets('Navigating ShellRoute tabs (Home -> Scan -> Manual -> Home -> Settings -> Home) never triggers _dependents assertion', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.inventoryMetas).insert(
          InventoryMetasCompanion.insert(
            currentVersion: 'v1',
            originalFilename: const drift.Value('test.xlsx'),
            lastUpdated: DateTime.now().toIso8601String(),
            totalProducts: 10,
          ),
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(_FakeApi()),
          authNotifierProvider.overrideWith(() => _FakeAuth(role: 'picker')),
          notificationNotifierProvider.overrideWith(_FakeNotif.new),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final router = ref.watch(appRouterProvider);
            return MaterialApp.router(
              routerConfig: router,
            );
          },
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Search tab
    await tester.tap(find.text('Search'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Scan tab (bottom nav item)
    await tester.tap(find.text('Scan').last);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    // Push Manual Search from Scan, then tap Home tab while Manual route is pushed!
    await tester.tap(find.text('Manual'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    // Switch back to Home tab immediately
    await tester.tap(find.text('Home'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Notice tab
    await tester.tap(find.text('Notice'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Settings tab
    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    // Open & dismiss notifications dialog on Settings
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    if (find.byIcon(Icons.close).evaluate().isNotEmpty) {
      await tester.tap(find.byIcon(Icons.close).first);
    } else {
      await tester.tapAt(const Offset(10, 10));
    }
    await tester.pumpAndSettle();

    // Switch back to Home tab
    await tester.tap(find.text('Home'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    // Cleanly unmount tree before closing Drift DB so StreamQueryStore timer flushes
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();

    expect(tester.takeException(), null);
  });

  testWidgets('Navigating Admin ShellRoute tabs (Home -> Inventory -> Scan -> Notice -> More -> Home) never triggers _dependents assertion', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.inventoryMetas).insert(
          InventoryMetasCompanion.insert(
            currentVersion: 'v1',
            originalFilename: const drift.Value('test.xlsx'),
            lastUpdated: DateTime.now().toIso8601String(),
            totalProducts: 10,
          ),
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(_FakeApi()),
          authNotifierProvider.overrideWith(() => _FakeAuth(role: 'admin')),
          notificationNotifierProvider.overrideWith(_FakeNotif.new),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final router = ref.watch(appRouterProvider);
            return MaterialApp.router(
              routerConfig: router,
            );
          },
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in ['Inventory', 'Scan', 'Notice', 'More', 'Home', 'Scan', 'Home']) {
      await tester.tap(find.text(label).last);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
    }

    // Open More -> navigate back Home
    await tester.tap(find.text('More').last);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Home').last);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();

    expect(tester.takeException(), null);
  });

  testWidgets('Search Part -> Part Details -> Scan Another navigates directly to Scan Page', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.inventoryMetas).insert(
          InventoryMetasCompanion.insert(
            currentVersion: 'v1',
            originalFilename: const drift.Value('test.xlsx'),
            lastUpdated: DateTime.now().toIso8601String(),
            totalProducts: 1,
          ),
        );
    await db.into(db.inventory).insert(
          InventoryCompanion.insert(
            partNo: '06439MAK003',
            barcode: '06439MAK003',
            description: const drift.Value('BRAKE PAD SET'),
            location: 'A-12-03',
            version: 'v1',
          ),
        );

    late dynamic capturedRouter;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(_FakeApi()),
          authNotifierProvider.overrideWith(() => _FakeAuth(role: 'picker')),
          notificationNotifierProvider.overrideWith(_FakeNotif.new),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            capturedRouter = ref.watch(appRouterProvider);
            return MaterialApp.router(
              routerConfig: capturedRouter,
            );
          },
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 300));

    // 1. Navigate to Search Part (/manual-search)
    await tester.tap(find.text('Search'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(capturedRouter.routerDelegate.currentConfiguration.uri.path, '/manual-search');

    // 2. Search for a part and open Part Details
    await tester.enterText(find.byType(TextField).first, '06439');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('06439MAK003'), findsOneWidget);

    await tester.tap(find.text('06439MAK003'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Scan Another'), findsOneWidget);

    // 3. Tap 'Scan Another' -> must navigate to Scan Page (/scan-to-find)
    await tester.ensureVisible(find.text('Scan Another'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Scan Another'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 300));
    expect(capturedRouter.routerDelegate.currentConfiguration.uri.path, '/scan-to-find');
    expect(find.byKey(const ValueKey('scanning')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();

    expect(tester.takeException(), null);
  });

  testWidgets('Admin More menu pushes opaque child routes without background bleed-through', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.inventoryMetas).insert(
          InventoryMetasCompanion.insert(
            currentVersion: 'v1',
            originalFilename: const drift.Value('test.xlsx'),
            lastUpdated: DateTime.now().toIso8601String(),
            totalProducts: 1,
          ),
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(_FakeApi()),
          authNotifierProvider.overrideWith(() => _FakeAuth(role: 'admin')),
          notificationNotifierProvider.overrideWith(_FakeNotif.new),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final router = ref.watch(appRouterProvider);
            return MaterialApp.router(routerConfig: router);
          },
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 300));

    // Open Admin More tab
    await tester.tap(find.text('More').last);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Employee Management'), findsOneWidget);
    expect(find.text('Upload Excel File'), findsOneWidget);

    // Push Employee Management on top of Admin More
    await tester.tap(find.text('Employee Management'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));

    // Admin More list items behind the pushed route must NOT be hit-testable/bleeding through
    expect(find.text('Upload Excel File').hitTestable(), findsNothing);
    expect(find.byIcon(Icons.person_add_alt_1_rounded).hitTestable(), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();

    expect(tester.takeException(), null);
  });
}
