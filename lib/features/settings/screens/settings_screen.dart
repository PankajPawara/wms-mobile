import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../shared/widgets/sync_progress_dialog.dart';
import '../repositories/inventory_repository.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authNotifierProvider).user;
    final name = user?.name ?? 'User';
    final roleRaw = (user?.role ?? 'picker').toLowerCase().trim();
    final roleDisplay = roleRaw
        .split('_')
        .where((s) => s.isNotEmpty)
        .map((s) => s[0].toUpperCase() + s.substring(1))
        .join(' ');
    final isAdminOrDev = user?.isAdminOrAbove ?? false;
    final empId = user?.employeeId ?? 'EMP000';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        context.go('/home');
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        body: Builder(
          builder: (context) {
            final colorScheme = Theme.of(context).colorScheme;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                GestureDetector(
                  onTap: () => context.push('/profile'),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.person_rounded, color: Colors.white, size: 30),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              Text(
                                '$roleDisplay • $empId',
                                style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          children: [
                            Icon(Icons.chevron_right_rounded, color: colorScheme.outline),
                            const SizedBox(height: 4),
                            const Text('View Profile', style: TextStyle(fontSize: 11, color: AppColors.primary)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                const _SectionLabel('PERSONAL TRACKING'),
                const SizedBox(height: 8),
                _SettingsGroup(
                  items: [
                    _SettingsItem(
                      icon: Icons.notifications_active_outlined,
                      iconColor: AppColors.primary,
                      title: 'Attendance Reminder',
                      subtitle: 'Daily local reminder for personal attendance',
                      onTap: () => context.push('/settings/attendance-reminder'),
                    ),
                    _SettingsItem(
                      icon: Icons.calendar_month_rounded,
                      iconColor: const Color(0xFF0D9488),
                      title: 'My Attendance Calendar',
                      subtitle: 'Log Present, Half Day, Absent or Leave',
                      onTap: () => context.push('/attendance'),
                      showDivider: false,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                const _SectionLabel('DATA & CATALOG FILE'),
                const SizedBox(height: 8),
                StreamBuilder<InventoryMeta?>(
                  stream: ref
                      .watch(appDatabaseProvider)
                      .select(ref.watch(appDatabaseProvider).inventoryMetas)
                      .watchSingleOrNull(),
                  builder: (context, snapshot) {
                    final meta = snapshot.data;
                    String fileSubtitle = 'No inventory file downloaded yet';
                    if (meta != null) {
                      final fn = meta.originalFilename.isNotEmpty
                          ? meta.originalFilename
                          : 'Catalog ${meta.currentVersion}';
                      var ts = '';
                      if (meta.lastUpdated.isNotEmpty) {
                        try {
                          final dt = DateTime.parse(meta.lastUpdated).toLocal();
                          ts = ' • ${DateFormat('dd/MM hh:mm a').format(dt)}';
                        } catch (_) {}
                      }
                      fileSubtitle = 'Downloaded: $fn (${meta.currentVersion})$ts';
                    }

                    return _SettingsGroup(
                      items: [
                        if (isAdminOrDev)
                          _SettingsItem(
                            icon: Icons.file_upload_outlined,
                            iconColor: AppColors.success,
                            title: 'Upload Excel File',
                            subtitle: 'Validate & upload updated rack inventory',
                            onTap: () => context.push('/admin/upload'),
                          ),
                        _SettingsItem(
                          icon: Icons.download_rounded,
                          iconColor: AppColors.cardBlueDark,
                          title: 'Download Latest File',
                          subtitle: fileSubtitle,
                          onTap: () => _runManualDownload(context, ref),
                        ),
                        _SettingsItem(
                          icon: Icons.storage_rounded,
                          iconColor: AppColors.success,
                          title: 'Database & Sync Diagnostics',
                          subtitle: 'Local catalog stats, scan queue & status',
                          onTap: () => context.push('/diagnostics'),
                          showDivider: false,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),

                const _SectionLabel('TOOLS'),
                const SizedBox(height: 8),
                _SettingsGroup(
                  items: [
                    _SettingsItem(
                      icon: Icons.inventory_2_rounded,
                      iconColor: AppColors.success,
                      title: 'Parts Master Database',
                      subtitle: 'Browse part descriptions, MRP & locations',
                      onTap: () => context.push('/parts-master'),
                    ),
                    _SettingsItem(
                      icon: Icons.qr_code_scanner_rounded,
                      iconColor: AppColors.cardBlueDark,
                      title: 'Barcode Scanner',
                      subtitle: 'Scan barcode or search part manually',
                      onTap: () => context.go('/scan-to-find'),
                      showDivider: false,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                const _SectionLabel('SCANNER SETTINGS'),
                const SizedBox(height: 8),
                const _ScannerSettingsSection(),
                const SizedBox(height: 16),

                const _SectionLabel('APPEARANCE'),
                const SizedBox(height: 8),
                _SettingsGroup(
                  items: [
                    _SettingsItem(
                      icon: Icons.palette_outlined,
                      iconColor: AppColors.primary,
                      title: 'App Theme',
                      subtitle: 'Light, Dark, or System default',
                      onTap: () => _showThemeSettingsSheet(context, ref),
                      showDivider: false,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                const _SectionLabel('OTHERS'),
                const SizedBox(height: 8),
                _SettingsGroup(
                  items: [
                    _SettingsItem(
                      icon: Icons.help_outline_rounded,
                      iconColor: const Color(0xFF1D4ED8),
                      title: 'Help & Support',
                      subtitle: 'Usage tips and administrator contact',
                      onTap: () => _showHelpSupportDialog(context),
                    ),
                    _SettingsItem(
                      icon: Icons.info_outline_rounded,
                      iconColor: const Color(0xFF6B7280),
                      title: 'About',
                      subtitle: 'TULSI SPARE v2.0.0',
                      onTap: () => _showAboutDialog(context),
                      showDivider: false,
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                _SettingsGroup(
                  items: [
                    _SettingsItem(
                      icon: Icons.logout_rounded,
                      iconColor: const Color(0xFFDC2626),
                      title: 'Log Out',
                      subtitle: 'Sign out of your account on this device',
                      onTap: () async {
                        await ref.read(authNotifierProvider.notifier).logout();
                        if (context.mounted) context.go('/login');
                      },
                      showDivider: false,
                    ),
                  ],
                ),
                const SizedBox(height: 84),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showHelpSupportDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Help & Support'),
        content: const Text(
          'For account unlocks, role changes, or catalog updates:\n\n'
          '• Contact your System Administrator or Stock Manager.\n\n'
          '• Quick Tips:\n'
          '  Use Scan to Find for barcode lookup or Search Part by part number, description, or rack location.',
        ),
        actions: [
          TextButton(
            onPressed: () => context.pop(),
            child: const Text('Close', style: TextStyle(color: AppColors.textSecondary)),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('About ${AppStrings.appName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              AppStrings.appFullName,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text('Version: 2.0.0'),
            const Text('Engine: Offline SQLite (Drift) + Cloud Sync'),
            const SizedBox(height: 12),
            Text(
              '© 2026 TULSI SPARE',
              style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => context.pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _runManualDownload(BuildContext context, WidgetRef ref) async {
    final success = await SyncProgressDialog.show(
      context,
      (onProgress) => ref.read(inventoryRepositoryProvider).syncInventory(
            force: true,
            skipCheck: false,
            onProgress: onProgress,
          ),
      title: 'Downloading Latest File',
      successMessage: 'File Downloaded!',
      errorMessage: 'Download Failed',
    );

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success ? 'Latest inventory file downloaded!' : 'Local inventory file is already up to date!',
        ),
      ),
    );
  }

  void _showThemeSettingsSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        final currentMode = ref.watch(themeModeProvider);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'App Theme Preference',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              for (final option in const [
                (
                  mode: ThemeMode.light,
                  title: 'Light Mode',
                  subtitle: 'Clean high-contrast light layout',
                  icon: Icons.light_mode_rounded,
                ),
                (
                  mode: ThemeMode.dark,
                  title: 'Dark Mode',
                  subtitle: 'Eye-friendly slate dark layout',
                  icon: Icons.dark_mode_rounded,
                ),
                (
                  mode: ThemeMode.system,
                  title: 'System Default',
                  subtitle: 'Follow device theme setting',
                  icon: Icons.brightness_auto_rounded,
                ),
              ])
                ListTile(
                  leading: Icon(option.icon, color: currentMode == option.mode ? AppColors.primary : null),
                  title: Text(
                    option.title,
                    style: TextStyle(
                      fontWeight: currentMode == option.mode ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(option.subtitle),
                  trailing: Icon(
                    currentMode == option.mode ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: currentMode == option.mode ? AppColors.primary : Colors.grey,
                  ),
                  onTap: () {
                    ref.read(themeModeProvider.notifier).setThemeMode(option.mode);
                    Navigator.pop(context);
                  },
                ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.outline,
        letterSpacing: 0.8,
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  final List<Widget> items;
  const _SettingsGroup({required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(children: items),
    );
  }
}

class _SettingsItem extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool showDivider;
  final Widget? trailing;

  const _SettingsItem({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.showDivider = true,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                trailing ?? Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.outline, size: 20),
              ],
            ),
          ),
        ),
        if (showDivider) const Divider(height: 1, indent: 66, endIndent: 14),
      ],
    );
  }
}

class _ScannerSettingsSection extends ConsumerWidget {
  const _ScannerSettingsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);

    return StreamBuilder<List<AppSetting>>(
      stream: db.select(db.appSettings).watch(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final settings = snapshot.data!;
        final vibrate = settings
                .firstWhere(
                  (e) => e.key == 'vibrate_on_scan',
                  orElse: () => const AppSetting(key: 'vibrate_on_scan', value: 'true'),
                )
                .value ==
            'true';
        final beep = settings
                .firstWhere(
                  (e) => e.key == 'beep_on_scan',
                  orElse: () => const AppSetting(key: 'beep_on_scan', value: 'true'),
                )
                .value ==
            'true';

        return _SettingsGroup(
          items: [
            _SettingsItem(
              icon: Icons.vibration_rounded,
              iconColor: const Color(0xFF1D4ED8),
              title: 'Vibrate on scan',
              subtitle: 'Haptic feedback upon successful scan',
              onTap: null,
              trailing: Switch(
                value: vibrate,
                activeThumbColor: AppColors.primary,
                onChanged: (val) async {
                  await db.into(db.appSettings).insertOnConflictUpdate(
                        AppSettingsCompanion(
                          key: const Value('vibrate_on_scan'),
                          value: Value(val.toString()),
                        ),
                      );
                },
              ),
            ),
            _SettingsItem(
              icon: Icons.volume_up_rounded,
              iconColor: const Color(0xFF16A34A),
              title: 'Beep sound on scan',
              subtitle: 'Play sound upon successful scan',
              onTap: null,
              showDivider: false,
              trailing: Switch(
                value: beep,
                activeThumbColor: AppColors.primary,
                onChanged: (val) async {
                  await db.into(db.appSettings).insertOnConflictUpdate(
                        AppSettingsCompanion(
                          key: const Value('beep_on_scan'),
                          value: Value(val.toString()),
                        ),
                      );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
