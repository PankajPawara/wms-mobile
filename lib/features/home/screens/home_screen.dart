import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/database/app_database.dart';
import '../../../core/providers/page_cache_provider.dart';
import '../../../core/services/scan_analytics_service.dart';
import '../../../shared/utils/communication_styles.dart';
import '../../auth/providers/auth_provider.dart';
import '../../settings/repositories/inventory_repository.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    WidgetsBinding.instance.addPostFrameCallback((_) => checkAndSyncPeriodRollover(ref));
    final auth = ref.watch(authNotifierProvider);
    final user = auth.user;
    final isAdmin = user?.isAdminOrAbove ?? false;
    final db = ref.watch(appDatabaseProvider);

    return RefreshIndicator(
      onRefresh: () async {
        checkAndSyncPeriodRollover(ref);
        ref.invalidate(homeStatsProvider);
        ref.invalidate(adminOverviewProvider);
        try {
          await ref.read(scanAnalyticsServiceProvider).flushPendingBatch();
        } catch (_) {}
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        children: [
          _WelcomeHeaderCard(
            name: user?.name ?? 'Team Member',
            role: user?.role ?? 'picker',
            employeeId: user?.employeeId ?? '',
          ),
          const SizedBox(height: 16),
          if (isAdmin) ...[
            _AdminDashboardSection(db: db),
          ] else ...[
            _EmployeeDashboardSection(db: db),
          ],
        ],
      ),
    );
  }
}

class _WelcomeHeaderCard extends StatelessWidget {
  final String name;
  final String role;
  final String employeeId;

  const _WelcomeHeaderCard({
    required this.name,
    required this.role,
    required this.employeeId,
  });

  String _roleLabel(String raw) {
    switch (raw.toLowerCase().trim()) {
      case 'admin':
        return 'Administrator';
      case 'acting_admin':
        return 'Acting Admin';
      case 'picker':
        return 'Picker';
      case 'checker':
        return 'Checker';
      case 'developer':
        return 'Developer';
      default:
        return 'Picker';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // Base deep-to-vibrant purple hero gradient
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0xFF4C1D95),
                      Color(0xFF6D28D9),
                      Color(0xFF8B5CF6),
                    ],
                    stops: [0.0, 0.55, 1.0],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
              ),
            ),
            // Large subtle angled Honda wing watermark sweeping across the center-right
            Positioned(
              right: 52,
              bottom: -26,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.10,
                  child: Transform.rotate(
                    angle: -0.18,
                    child: Image.asset(
                      'assets/images/honda_logo.png',
                      width: 210,
                      color: Colors.white,
                      colorBlendMode: BlendMode.srcIn,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
            // Frosted lavender-white radial spotlight on the right behind the Honda emblem
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.76, -0.02),
                    radius: 0.92,
                    colors: [
                      const Color(0xFFFDFBFF).withValues(alpha: 0.97),
                      const Color(0xFFF3E8FF).withValues(alpha: 0.86),
                      const Color(0xFFC4B5FD).withValues(alpha: 0.28),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.34, 0.62, 1.0],
                  ),
                ),
              ),
            ),
            // Foreground user details on left + crisp red Honda emblem on right
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 18, 20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Welcome back,',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.86),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          employeeId.isNotEmpty ? '${_roleLabel(role)} • $employeeId' : _roleLabel(role),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Image.asset(
                    'assets/images/honda_logo.png',
                    width: 96,
                    fit: BoxFit.contain,
                    semanticLabel: 'Honda Logo',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmployeeDashboardSection extends ConsumerWidget {
  final AppDatabase db;

  const _EmployeeDashboardSection({required this.db});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(homeStatsProvider);
    final noticeAsync = ref.watch(latestNoticeProvider);
    final monthLabel = DateFormat('MMM').format(DateTime.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: () => context.go('/scan-to-find'),
          icon: const Icon(Icons.qr_code_scanner_rounded, size: 22),
          label: const Text('Scan Barcode', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 16),

        const Text("Today's Activity", style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),

        statsAsync.when(
          data: (snap) => Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Total Scans (All Time)',
                      value: '${snap.totalScans}',
                      icon: Icons.analytics_outlined,
                      bg: const Color(0xFFF3E8FF),
                      fg: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatTile(
                      label: "Today's Scans",
                      value: '${snap.todayScans}',
                      icon: Icons.today_rounded,
                      bg: const Color(0xFFDCFCE7),
                      fg: AppColors.success,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'This Month ($monthLabel)',
                      value: '${snap.monthlyScans}',
                      icon: Icons.calendar_month_rounded,
                      bg: const Color(0xFFDBEAFE),
                      fg: AppColors.cardBlueDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatTile(
                      label: 'Unique Parts ($monthLabel)',
                      value: '${snap.uniquePartsMonth}',
                      icon: Icons.inventory_2_outlined,
                      bg: const Color(0xFFFEF3C7),
                      fg: AppColors.warning,
                    ),
                  ),
                ],
              ),
            ],
          ),
          loading: () => const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
          error: (_, __) => const SizedBox.shrink(),
        ),

        const SizedBox(height: 18),
        const Text('Quick Actions', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _QuickActionCard(
                icon: Icons.search_rounded,
                title: 'Search Part',
                subtitle: 'Part no., name or loc',
                bg: const Color(0xFFEDE9FE),
                fg: AppColors.primary,
                onTap: () => context.go('/manual-search'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickActionCard(
                icon: Icons.qr_code_scanner_rounded,
                title: 'Scan Barcode',
                subtitle: 'Scan & locate fast',
                bg: const Color(0xFFDCFCE7),
                fg: AppColors.success,
                onTap: () => context.go('/scan-to-find'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _QuickActionCard(
                icon: Icons.event_available_rounded,
                title: 'My Attendance',
                subtitle: 'Track workdays & Weekly Off',
                bg: const Color(0xFFE0F2FE),
                fg: const Color(0xFF0369A1),
                onTap: () => context.push('/attendance'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickActionCard(
                icon: Icons.support_agent_rounded,
                title: 'Request Admin',
                subtitle: 'Leave, payout or query',
                bg: const Color(0xFFFFE4E6),
                fg: const Color(0xFFE11D48),
                onTap: () => context.push('/requests/new'),
              ),
            ),
          ],
        ),

        const SizedBox(height: 18),
        noticeAsync.when(
          data: (notice) {
            if (notice == null) return const SizedBox.shrink();
            final catStyle = CommunicationStyles.category(notice.category);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Latest Communication', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    TextButton(
                      onPressed: () => context.go('/notices'),
                      child: const Text('View All'),
                    ),
                  ],
                ),
                InkWell(
                  onTap: () => context.go('/notices'),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Icon(catStyle.icon, color: catStyle.color),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(notice.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              Text(
                                notice.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            );
          },
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
        ),

        const Text('Recent Scans', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        statsAsync.when(
          data: (snap) {
            if (snap.recentScans.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                ),
                child: const Text(
                  'No scans recorded yet. Tap Scan Barcode to look up your first part!',
                  style: TextStyle(fontSize: 12),
                ),
              );
            }
            return Column(
              children: snap.recentScans.take(5).map((s) {
                final partLabel = (s.partNo != null && s.partNo!.isNotEmpty)
                    ? s.partNo!.toUpperCase()
                    : s.barcodeValue;
                final found = s.resultStatus == 'found';
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.qr_code_2_rounded, color: AppColors.primary),
                    title: Text(
                      partLabel,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      'Barcode: ${s.barcodeValue} • ${s.lookupSource.toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: found
                            ? AppColors.adaptiveTint(context, AppColors.successLight, AppColors.success)
                            : AppColors.adaptiveTint(context, AppColors.warningLight, AppColors.warning),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        found ? 'Found' : 'Not Found',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                          color: found ? AppColors.success : AppColors.warning,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _AdminDashboardSection extends ConsumerWidget {
  final AppDatabase db;

  const _AdminDashboardSection({required this.db});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overviewAsync = ref.watch(adminOverviewProvider);
    final metaAsync = ref.watch(inventoryMetaStreamProvider);
    final meta = metaAsync.valueOrNull;
    final overview = overviewAsync.valueOrNull;
    final scanReport = overview?['scan'] as Map<String, dynamic>?;
    final kpis = (scanReport?['kpis'] as Map?)?.cast<String, dynamic>() ?? const {};
    final totalUsers = (overview?['totalUsers'] as int?) ?? 0;
    final onlineNow = (overview?['onlineNow'] as int?) ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _StatTile(
                        label: 'Total Parts',
                        value: '${meta?.totalProducts ?? 0}',
                        icon: Icons.inventory_2_rounded,
                        bg: const Color(0xFFF3E8FF),
                        fg: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatTile(
                        label: 'Total Users',
                        value: '$totalUsers',
                        icon: Icons.people_rounded,
                        bg: const Color(0xFFFEF3C7),
                        fg: AppColors.warning,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _StatTile(
                        label: 'Online Now',
                        value: '$onlineNow',
                        icon: Icons.wifi_tethering_rounded,
                        bg: const Color(0xFFDCFCE7),
                        fg: AppColors.success,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatTile(
                        label: "Today's Scans",
                        value: '${kpis['today_scans'] ?? 0}',
                        icon: Icons.qr_code_scanner_rounded,
                        bg: const Color(0xFFDBEAFE),
                        fg: AppColors.cardBlueDark,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Current Inventory File',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.table_chart_rounded, color: AppColors.success),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  meta?.originalFilename.isNotEmpty == true
                                      ? meta!.originalFilename
                                      : 'Catalog ${meta?.currentVersion ?? 'v0'}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                Text(
                                  'Version ${meta?.currentVersion ?? 'v0'}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => ref.read(inventoryRepositoryProvider).syncInventory(force: true),
                            child: const Text('Download'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
        const SizedBox(height: 16),
        const Text('Admin Actions', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _QuickActionCard(
                icon: Icons.upload_file_rounded,
                title: 'Upload Excel File',
                subtitle: 'Update rack catalog',
                bg: const Color(0xFFEDE9FE),
                fg: AppColors.primary,
                onTap: () => context.push('/admin/upload'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickActionCard(
                icon: Icons.people_alt_rounded,
                title: 'Employees',
                subtitle: 'Manage staff & roles',
                bg: const Color(0xFFDCFCE7),
                fg: AppColors.success,
                onTap: () => context.push('/admin/employees'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _QuickActionCard(
                icon: Icons.campaign_rounded,
                title: 'Notices',
                subtitle: 'Broadcast announcements',
                bg: const Color(0xFFDBEAFE),
                fg: AppColors.cardBlueDark,
                onTap: () => context.push('/admin/announcements'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickActionCard(
                icon: Icons.analytics_rounded,
                title: 'Scan Activity',
                subtitle: 'Online & metrics',
                bg: const Color(0xFFFEF3C7),
                fg: AppColors.warning,
                onTap: () => context.push('/admin/scan-activity'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color bg;
  final Color fg;

  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = (isDark && fg == AppColors.primary) ? AppColors.darkPrimaryAccent : fg;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.adaptiveTint(context, bg, fg, darkAlpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        border: isDark ? Border.all(color: fg.withValues(alpha: 0.35)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: accent)),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? colorScheme.onSurfaceVariant : const Color(0xFF1F2937),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  const _QuickActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = (isDark && fg == AppColors.primary) ? AppColors.darkPrimaryAccent : fg;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(
          color: AppColors.adaptiveTint(context, bg, fg, darkAlpha: 0.16),
          borderRadius: BorderRadius.circular(14),
          border: isDark ? Border.all(color: fg.withValues(alpha: 0.35)) : null,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isDark ? fg.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accent, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      maxLines: 1,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? colorScheme.onSurfaceVariant : const Color(0xFF374151),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
