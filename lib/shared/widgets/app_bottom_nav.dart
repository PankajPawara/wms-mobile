import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/providers/page_cache_provider.dart';
import '../../core/services/keep_alive_service.dart';
import '../../core/services/scan_analytics_service.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/notifications/providers/notification_provider.dart';
import '../../features/settings/repositories/inventory_repository.dart';
import '../utils/notifications_helper.dart';
import '../utils/permissions_helper.dart';
import 'sync_progress_dialog.dart';

const _pageTitles = {
  '/home': AppStrings.appName,
  '/manual-search': 'Search Part',
  '/scan-to-find': 'Scan to Find',
  '/notices': 'Communication Center',
  '/requests/new': 'Request to Admin',
  '/settings': 'Settings',
  '/settings/attendance-reminder': 'Attendance Reminder',
  '/attendance': 'My Attendance',
  '/profile': 'My Profile',
  '/parts-master': 'Parts Master',
  '/diagnostics': 'Database & Sync Diagnostics',
  '/admin/more': 'Admin Tools',
  '/admin/upload': 'Upload Excel File',
  '/admin/employees': 'Employees',
  '/admin/announcements': 'Manage Announcements',
  '/admin/scan-activity': 'Scan Activity & Online Users',
};

String _titleFor(String path) {
  return _pageTitles[path] ?? AppStrings.appName;
}

List<String> _shellTabsForRole(bool isAdmin) {
  if (isAdmin) {
    return ['/home', '/parts-master', '/scan-to-find', '/notices', '/admin/more'];
  }
  return ['/home', '/manual-search', '/scan-to-find', '/notices', '/settings'];
}

int _tabIndexFor(String path, List<String> tabs) {
  for (int i = 0; i < tabs.length; i++) {
    if (path.startsWith(tabs[i])) return i;
  }
  return -1;
}

class MainLayout extends ConsumerStatefulWidget {
  final Widget child;
  final String currentPath;

  const MainLayout({
    super.key,
    required this.child,
    required this.currentPath,
  });

  @override
  ConsumerState<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends ConsumerState<MainLayout> with WidgetsBindingObserver {
  StreamSubscription<RemoteMessage>? _fcmSub;
  StreamSubscription<RemoteMessage>? _fcmOpenedSub;
  static bool _isUpdatePromptActive = false;
  DateTime _lastResumeSyncAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initDashboardSession());

    if (Firebase.apps.isNotEmpty) {
      _fcmSub = FirebaseMessaging.onMessage.listen((msg) {
        if (!mounted) return;
        ref.read(notificationNotifierProvider.notifier).refresh();
        final type = msg.data['type']?.toString();
        if (type == 'INVENTORY_UPDATE') {
          _checkInventoryUpdate();
        }
      });

      _fcmOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        if (!mounted) return;
        ref.read(notificationNotifierProvider.notifier).refresh();
        final type = msg.data['type']?.toString();
        if (type == 'INVENTORY_UPDATE') {
          _checkInventoryUpdate();
        } else if (type == 'ANNOUNCEMENT' || type == 'EVENT' || type == 'APP_UPDATE' || type == 'LOCATION_UPDATE') {
          context.go('/notices');
        }
      });

      FirebaseMessaging.instance.getInitialMessage().then((msg) {
        if (msg != null && mounted) {
          ref.read(notificationNotifierProvider.notifier).refresh();
          final type = msg.data['type']?.toString();
          if (type == 'INVENTORY_UPDATE') {
            _checkInventoryUpdate();
          } else if (type == 'ANNOUNCEMENT' || type == 'EVENT' || type == 'APP_UPDATE' || type == 'LOCATION_UPDATE') {
            context.go('/notices');
          }
        }
      });
    }
  }

  Future<void> _initDashboardSession() async {
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;
    if (ref.read(authNotifierProvider).status != AuthStatus.authenticated) return;

    await requestAppPermissions();
    if (!mounted) return;

    ref.read(keepAliveServiceProvider).startForegroundLoop();
    ref.read(scanAnalyticsServiceProvider).flushPendingBatch();
    ref.read(notificationNotifierProvider.notifier).refresh();
    await _checkInventoryUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkAndSyncPeriodRollover(ref);
      ref.read(keepAliveServiceProvider).startForegroundLoop();
      final now = DateTime.now();
      if (now.difference(_lastResumeSyncAt) >= const Duration(seconds: 45)) {
        _lastResumeSyncAt = now;
        ref.read(scanAnalyticsServiceProvider).flushPendingBatch();
        ref.read(notificationNotifierProvider.notifier).refresh();
        _checkInventoryUpdate();
      }
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      ref.read(keepAliveServiceProvider).pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fcmSub?.cancel();
    _fcmOpenedSub?.cancel();
    super.dispose();
  }

  Future<void> _checkInventoryUpdate() async {
    if (_isUpdatePromptActive || SyncProgressDialog.isDialogActive) return;
    if (!mounted) return;

    try {
      final repo = ref.read(inventoryRepositoryProvider);
      final status = await repo.checkUpdateStatus();
      if (!mounted) return;

      if (status == InventoryUpdateStatus.needsInitialSync ||
          status == InventoryUpdateStatus.updateAvailable) {
        if (_isUpdatePromptActive || SyncProgressDialog.isDialogActive) return;
        _isUpdatePromptActive = true;

        final isInitial = status == InventoryUpdateStatus.needsInitialSync;

        final shouldDownload = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          useRootNavigator: true,
          builder: (ctx) => PopScope(
            canPop: false,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(
                    isInitial ? Icons.cloud_download_rounded : Icons.system_update_rounded,
                    color: AppColors.primary,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isInitial ? 'Download Initial Inventory File' : 'New Inventory File Available',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: Text(
                isInitial
                    ? 'The local warehouse catalog file must be downloaded before you can start scanning or searching.'
                    : 'A newer Excel inventory file was uploaded to the server. Download the latest file to get updated part locations.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              actions: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.of(ctx, rootNavigator: true).pop(true),
                  child: const Text('Download File', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        );

        if (shouldDownload == true && mounted) {
          await SyncProgressDialog.show(
            context,
            (onProgress) => ref.read(inventoryRepositoryProvider).syncInventory(
                  force: true,
                  skipCheck: false,
                  onProgress: onProgress,
                ),
            title: isInitial ? 'Downloading File' : 'Downloading Latest File',
            successMessage: 'File Downloaded Successfully!',
            errorMessage: 'Download Failed',
            errorDescription: 'Failed to download inventory file. Check your connection and try again.',
          );
        }
      }
    } catch (e) {
      debugPrint('Error checking inventory update: $e');
    } finally {
      _isUpdatePromptActive = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authNotifierProvider).user;
    final isAdmin = user?.isAdminOrAbove ?? false;
    final tabs = _shellTabsForRole(isAdmin);

    final actualPath = widget.currentPath;
    final tabIndex = _tabIndexFor(actualPath, tabs);
    final isShellTabRoot = tabs.contains(actualPath);
    final title = _titleFor(actualPath);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (!isShellTabRoot) {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/home');
          }
          return;
        }
        if (tabIndex == 0) {
          final shouldExit = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Text('Exit App'),
              content: const Text('Are you sure you want to exit TULSI SPARE?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(
                    'Exit',
                    style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          );
          if (shouldExit == true) SystemNavigator.pop();
        } else {
          context.go('/home');
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: 0.15),
          centerTitle: false,
          leading: actualPath != '/home'
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/home');
                    }
                  },
                )
              : null,
          title: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          actions: [
            const NotificationBell(),
            IconButton(
              icon: const Icon(Icons.account_circle_outlined, color: Colors.white, size: 24),
              onPressed: () => context.push('/profile'),
              tooltip: 'My Profile',
            ),
          ],
        ),
        body: widget.child,
        bottomNavigationBar: AppBottomNav(
          currentIndex: tabIndex < 0 ? 0 : tabIndex,
          isAdmin: isAdmin,
        ),
      ),
    );
  }
}

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifState = ref.watch(notificationNotifierProvider);

    return notifState.maybeWhen(
      data: (items) {
        final unreadCount = items.where((i) => !i.isRead).length;
        return Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.notifications_none_rounded, color: Colors.white, size: 24),
              onPressed: () => showNotificationsDialog(context, ref),
              tooltip: 'Notifications',
            ),
            if (unreadCount > 0)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    color: Color(0xFFEF4444),
                    shape: BoxShape.circle,
                  ),
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  child: Text(
                    unreadCount > 9 ? '9+' : '$unreadCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        );
      },
      orElse: () => IconButton(
        icon: const Icon(Icons.notifications_none_rounded, color: Colors.white, size: 24),
        onPressed: () => showNotificationsDialog(context, ref),
        tooltip: 'Notifications',
      ),
    );
  }
}

class AppBottomNav extends StatelessWidget {
  final int currentIndex;
  final bool isAdmin;

  const AppBottomNav({super.key, required this.currentIndex, this.isAdmin = false});

  @override
  Widget build(BuildContext context) {
    final items = isAdmin
        ? const [
            (icon: Icons.home_rounded, label: 'Home', route: '/home'),
            (icon: Icons.inventory_2_rounded, label: 'Inventory', route: '/parts-master'),
            (icon: Icons.qr_code_scanner_rounded, label: 'Scan', route: '/scan-to-find'),
            (icon: Icons.campaign_rounded, label: 'Notice', route: '/notices'),
            (icon: Icons.more_horiz_rounded, label: 'More', route: '/admin/more'),
          ]
        : const [
            (icon: Icons.home_rounded, label: 'Home', route: '/home'),
            (icon: Icons.search_rounded, label: 'Search', route: '/manual-search'),
            (icon: Icons.qr_code_scanner_rounded, label: 'Scan', route: '/scan-to-find'),
            (icon: Icons.campaign_rounded, label: 'Notice', route: '/notices'),
            (icon: Icons.settings_rounded, label: 'Settings', route: '/settings'),
          ];

    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: AppColors.primary,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            spreadRadius: 4,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (int i = 0; i < items.length; i++)
              _NavItem(
                icon: items[i].icon,
                label: items[i].label,
                active: currentIndex == i,
                isCenterHighlight: i == 2,
                onTap: () => context.go(items[i].route),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool isCenterHighlight;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    this.isCenterHighlight = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 5),
            if (isCenterHighlight)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: active ? Colors.white : Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: active ? AppColors.primary : Colors.white,
                  size: 20,
                ),
              )
            else
              Icon(
                icon,
                color: active ? Colors.white : Colors.white60,
                size: 22,
              ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 9,
                fontWeight: active ? FontWeight.bold : FontWeight.w400,
                color: active ? Colors.white : Colors.white60,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            Container(
              height: 2,
              width: 20,
              color: active ? Colors.white : Colors.transparent,
            ),
          ],
        ),
      ),
    );
  }
}
