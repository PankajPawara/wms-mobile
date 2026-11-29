import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';

class AdminMoreScreen extends StatelessWidget {
  const AdminMoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tiles = [
      (
        icon: Icons.upload_file_rounded,
        color: AppColors.success,
        title: 'Upload Excel File',
        subtitle: 'Validate & update warehouse inventory catalog',
        route: '/admin/upload',
      ),
      (
        icon: Icons.people_alt_rounded,
        color: AppColors.primary,
        title: 'Employee Management',
        subtitle: 'Create accounts, roles, reset Pass@1234',
        route: '/admin/employees',
      ),
      (
        icon: Icons.inventory_2_rounded,
        color: AppColors.cardBlueDark,
        title: 'Parts Master Database',
        subtitle: 'Browse & edit canonical part descriptions and locations',
        route: '/parts-master',
      ),
      (
        icon: Icons.analytics_rounded,
        color: AppColors.warning,
        title: 'Scan Activity & Online Users',
        subtitle: 'Warehouse scan analytics and live staff presence',
        route: '/admin/scan-activity',
      ),
      (
        icon: Icons.campaign_rounded,
        color: AppColors.primaryMid,
        title: 'Communication Center & Compose',
        subtitle: 'Publish, schedule, push & manage staff requests',
        route: '/admin/announcements',
      ),
      (
        icon: Icons.calendar_month_rounded,
        color: const Color(0xFF0D9488),
        title: 'My Attendance Tracker',
        subtitle: 'Personal attendance calendar & alarm',
        route: '/attendance',
      ),
      (
        icon: Icons.storage_rounded,
        color: Colors.blueGrey,
        title: 'Database & Sync Diagnostics',
        subtitle: 'Check local SQLite catalog & download status',
        route: '/diagnostics',
      ),
      (
        icon: Icons.settings_rounded,
        color: colorScheme.onSurfaceVariant,
        title: 'App Settings',
        subtitle: 'Appearance, profile & security',
        route: '/settings',
      ),
    ];

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        itemCount: tiles.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, idx) {
          final t = tiles[idx];
          return Card(
            margin: EdgeInsets.zero,
            elevation: isDark ? 0 : 1.5,
            shadowColor: Colors.black.withValues(alpha: 0.08),
            color: isDark ? colorScheme.surface : Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              onTap: () => context.push(t.route),
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: t.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(t.icon, color: t.color),
              ),
              title: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              subtitle: Text(t.subtitle, style: const TextStyle(fontSize: 12)),
              trailing: Icon(Icons.chevron_right_rounded, color: colorScheme.outline),
            ),
          );
        },
      ),
    );
  }
}
