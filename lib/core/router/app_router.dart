import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/admin/screens/admin_announcements_screen.dart';
import '../../features/admin/screens/admin_employees_screen.dart';
import '../../features/admin/screens/admin_more_screen.dart';
import '../../features/admin/screens/admin_scan_activity_screen.dart';
import '../../features/admin/screens/admin_upload_screen.dart';
import '../../features/announcements/screens/notices_screen.dart';
import '../../features/attendance/screens/attendance_calendar_screen.dart';
import '../../features/attendance/screens/attendance_reminder_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/screens/change_password_screen.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/splash_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/parts_master/screens/parts_master_screen.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../features/requests/screens/employee_request_screen.dart';
import '../../features/scan_to_find/screens/scan_to_find_screen.dart';
import '../../features/settings/screens/diagnostics_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../shared/widgets/app_bottom_nav.dart';
import 'auth_listenable.dart';

part 'app_router.g.dart';

Widget _opaqueShellPage(BuildContext context, Widget child) {
  return Material(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: child,
  );
}

@Riverpod(keepAlive: true)
GoRouter appRouter(AppRouterRef ref) {
  final listenable = AuthListenable(ref);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: listenable,
    redirect: (context, state) {
      final authState = ref.read(authNotifierProvider);
      final status = authState.status;
      final path = state.matchedLocation;
      final isLoginPage = path == '/login';
      final isForgotPage = path == '/forgot-password';
      final isChangePassword = path == '/change-password';
      final isSplashPage = path == '/';

      if (status == AuthStatus.unknown) return null;

      if (status == AuthStatus.unauthenticated) {
        if (!isLoginPage && !isForgotPage) return '/login';
      }

      if (status == AuthStatus.authenticated) {
        if (authState.isFirstLogin) {
          if (!isChangePassword) return '/change-password';
        } else {
          if (isLoginPage || isSplashPage || isForgotPage) return '/home';
        }

        final isAdminOrAbove = authState.user?.isAdminOrAbove ?? false;
        if (path.startsWith('/admin') && !isAdminOrAbove) {
          return '/home';
        }
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/forgot-password', builder: (_, __) => const ForgotPasswordScreen()),
      GoRoute(path: '/change-password', builder: (_, __) => const ChangePasswordScreen()),

      ShellRoute(
        builder: (context, state, child) {
          return MainLayout(
            currentPath: state.matchedLocation,
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: '/home',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: _opaqueShellPage(context, const HomeScreen()),
            ),
          ),
          GoRoute(
            path: '/scan-to-find',
            pageBuilder: (context, state) {
              final extra = state.extra as Map<String, dynamic>?;
              return NoTransitionPage(
                key: state.pageKey,
                child: _opaqueShellPage(
                  context,
                  ScanToFindScreen(
                    initialManualMode: false,
                    returnResult: extra?['returnResult'] as bool? ?? false,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/manual-search',
            pageBuilder: (context, state) {
              final extra = state.extra as Map<String, dynamic>?;
              return NoTransitionPage(
                key: state.pageKey,
                child: _opaqueShellPage(
                  context,
                  ScanToFindScreen(
                    initialManualMode: true,
                    initialQuery: extra?['initialQuery'] as String?,
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/notices',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: _opaqueShellPage(context, const NoticesScreen()),
            ),
          ),
          GoRoute(
            path: '/requests/new',
            builder: (context, state) => _opaqueShellPage(
              context,
              EmployeeRequestScreen(
                initialType: state.uri.queryParameters['type'] ?? 'general',
                initialDate: state.uri.queryParameters['date'],
              ),
            ),
          ),
          GoRoute(
            path: '/attendance',
            builder: (context, __) => _opaqueShellPage(context, const AttendanceCalendarScreen()),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: _opaqueShellPage(context, const SettingsScreen()),
            ),
          ),
          GoRoute(
            path: '/settings/attendance-reminder',
            builder: (context, __) => _opaqueShellPage(context, const AttendanceReminderScreen()),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, __) => _opaqueShellPage(context, const ProfileScreen()),
          ),
          GoRoute(
            path: '/parts-master',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: _opaqueShellPage(context, const PartsMasterScreen()),
            ),
          ),
          GoRoute(
            path: '/diagnostics',
            builder: (context, __) => _opaqueShellPage(context, const DiagnosticsScreen()),
          ),
          GoRoute(
            path: '/admin/more',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: _opaqueShellPage(context, const AdminMoreScreen()),
            ),
          ),
          GoRoute(
            path: '/admin/upload',
            builder: (context, __) => _opaqueShellPage(context, const AdminUploadScreen()),
          ),
          GoRoute(
            path: '/admin/employees',
            builder: (context, __) => _opaqueShellPage(context, const AdminEmployeesScreen()),
          ),
          GoRoute(
            path: '/admin/announcements',
            builder: (context, __) => _opaqueShellPage(context, const AdminAnnouncementsScreen()),
          ),
          GoRoute(
            path: '/admin/scan-activity',
            builder: (context, __) => _opaqueShellPage(context, const AdminScanActivityScreen()),
          ),
        ],
      ),
    ],
  );
}
