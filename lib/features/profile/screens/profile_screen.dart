import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../features/auth/providers/auth_provider.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  String _formatRole(String role) {
    switch (role.toLowerCase().trim()) {
      case 'admin':
        return 'Administrator';
      case 'acting_admin':
        return 'Acting Admin';
      case 'stock_manager':
        return 'Stock Manager';
      case 'checker':
        return 'Checker';
      case 'developer':
        return 'Developer';
      default:
        return 'Picker';
    }
  }

  Future<void> _showEditProfileSheet(BuildContext context, WidgetRef ref) async {
    final user = ref.read(authNotifierProvider).user;
    final mobileCtrl = TextEditingController(text: user?.mobile ?? '');
    final emailCtrl = TextEditingController(text: user?.email ?? '');
    bool saving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Update Contact Details', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(
                controller: mobileCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email Address', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                onPressed: saving
                    ? null
                    : () async {
                        setModalState(() => saving = true);
                        try {
                          await ref.read(apiClientProvider).patch(
                            ApiEndpoints.me,
                            data: {
                              'mobile': mobileCtrl.text.trim(),
                              'email': emailCtrl.text.trim(),
                            },
                          );
                          await ref.read(authNotifierProvider.notifier).refreshUser();
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Profile updated successfully')),
                          );
                        } catch (e) {
                          setModalState(() => saving = false);
                          if (!ctx.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Failed to update: $e'), backgroundColor: AppColors.danger),
                          );
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save Changes'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final user = ref.watch(authNotifierProvider).user;
    final name = user?.name ?? 'User';
    final role = _formatRole(user?.role ?? 'picker');
    final empId = user?.employeeId ?? 'EMP000';
    final email = (user?.email.isNotEmpty ?? false) ? user!.email : 'Not Provided';
    final mobile = (user?.mobile.isNotEmpty ?? false) ? user!.mobile : 'Not Provided';
    final status = user?.status ?? 'active';

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      body: ListView(
        padding: const EdgeInsets.all(AppDimensions.md),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
            ),
            child: Column(
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.person_rounded, color: Colors.white, size: 48),
                ),
                const SizedBox(height: 16),
                Text(
                  name,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                ),
                const SizedBox(height: 2),
                Text(
                  'TULSI SPARE • ID: $empId',
                  style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppDimensions.radiusFull),
                  ),
                  child: Text(
                    role,
                    style: const TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSectionLabel(context, 'PERSONAL INFORMATION'),
              TextButton.icon(
                onPressed: () => _showEditProfileSheet(context, ref),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: const Text('Edit', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
            ),
            child: Column(
              children: [
                _buildProfileItem(context, Icons.badge_outlined, 'Employee ID', empId),
                Divider(height: 1, indent: 56, color: colorScheme.outlineVariant),
                _buildProfileItem(context, Icons.email_outlined, 'Email Address', email),
                Divider(height: 1, indent: 56, color: colorScheme.outlineVariant),
                _buildProfileItem(context, Icons.phone_outlined, 'Mobile Number', mobile),
                Divider(height: 1, indent: 56, color: colorScheme.outlineVariant),
                _buildProfileItem(
                  context,
                  Icons.check_circle_outline_rounded,
                  'Account Status',
                  status.toUpperCase(),
                  valueColor: status.toLowerCase() == 'active' ? AppColors.success : AppColors.danger,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildSectionLabel(context, 'TOOLS & SECURITY'),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.calendar_month_rounded, color: AppColors.primary, size: 20),
                  ),
                  title: Text('My Attendance Tracker', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: colorScheme.onSurface)),
                  subtitle: Text('Personal calendar & reminders', style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 11)),
                  trailing: Icon(Icons.chevron_right_rounded, color: colorScheme.outline),
                  onTap: () => context.push('/attendance'),
                ),
                Divider(height: 1, indent: 56, color: colorScheme.outlineVariant),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.lock_reset_outlined, color: AppColors.warning, size: 20),
                  ),
                  title: Text('Change Password', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: colorScheme.onSurface)),
                  subtitle: Text('Update account password', style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 11)),
                  trailing: Icon(Icons.chevron_right_rounded, color: colorScheme.outline),
                  onTap: () => context.push('/change-password'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionLabel(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.outline,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildProfileItem(BuildContext context, IconData icon, String label, String value, {Color? valueColor}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 11)),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: valueColor ?? colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
