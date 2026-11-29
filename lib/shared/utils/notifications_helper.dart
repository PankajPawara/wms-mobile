import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_colors.dart';
import '../../features/notifications/providers/notification_provider.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/settings/repositories/inventory_repository.dart';
import '../widgets/sync_progress_dialog.dart';

void showNotificationsDialog(BuildContext context, WidgetRef ref) {

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) {
          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
              ),
            ),
            child: Consumer(
              builder: (context, ref, child) {
                final notifState = ref.watch(notificationNotifierProvider);
                final isAdmin = ref.read(authNotifierProvider).user?.isAdminOrAbove ?? false;

                return Column(
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                                                    const Text(
                            'Notifications',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
                          ),
                          Row(
                            children: [
                              TextButton(
                                onPressed: () => ref.read(notificationNotifierProvider.notifier).markAllAsRead(),
                                child: const Text('Mark all as read', style: TextStyle(fontSize: 12)),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () => Navigator.of(sheetContext).pop(),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),

                    // List
                    Expanded(
                      child: notifState.when(
                        loading: () => const Center(child: CircularProgressIndicator()),
                        error: (err, stack) => Center(child: Text('Error: $err')),
                        data: (items) {
                          if (items.isEmpty) {
                            return const Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.notifications_off_outlined, size: 48, color: Colors.grey),
                                  SizedBox(height: 12),
                                  Text('No notifications yet', style: TextStyle(color: Colors.grey)),
                                ],
                              ),
                            );
                          }
                          return ListView.separated(
                            controller: scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final item = items[index];
                              final isPasswordRequest = item.type == 'PASSWORD_RESET_REQUEST';

                              return InkWell(
                                onTap: () async {
                                  // Mark as read immediately on click
                                  if (!item.isRead) {
                                    ref.read(notificationNotifierProvider.notifier).markAsRead(item.id);
                                  }

                                  if (item.type == 'APP_UPDATE' || item.type == 'INVENTORY_UPDATE') {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                        title: const Row(
                                          children: [
                                            Icon(Icons.system_update_rounded, color: AppColors.primary),
                                            SizedBox(width: 10),
                                            Expanded(
                                              child: Text('Download Latest Inventory File?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                            ),
                                          ],
                                        ),
                                        content: Text(
                                          '${item.message}\n\nWould you like to download the latest Excel inventory file now to update part locations?',
                                          style: const TextStyle(fontSize: 14, height: 1.4),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.of(ctx, rootNavigator: true).pop(false),
                                            child: const Text('Later', style: TextStyle(color: Colors.grey)),
                                          ),
                                          FilledButton(
                                            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                                            onPressed: () => Navigator.of(ctx, rootNavigator: true).pop(true),
                                            child: const Text('Download File'),
                                          ),
                                        ],
                                      ),
                                    );

                                    if (confirmed == true && sheetContext.mounted) {
                                      Navigator.of(sheetContext).pop(); // close bottom sheet
                                      if (context.mounted) {
                                        SyncProgressDialog.show(
                                          context,
                                          (onProgress) => ref.read(inventoryRepositoryProvider).syncInventory(
                                            force: true, 
                                            skipCheck: false, 
                                            onProgress: onProgress,
                                          ),
                                          title: 'Downloading File',
                                          successMessage: 'File Downloaded Successfully!',
                                          errorMessage: 'Download Failed',
                                        );
                                      }
                                    }
                                  }
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: item.isRead ? Colors.white : const Color(0xFFF5F3FF),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: item.isRead ? const Color(0xFFE5E7EB) : const Color(0xFFDDD6FE),
                                    ),
                                  ),
                                  child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                                                        Row(
                                      children: [
                                        if (!item.isRead)
                                          Container(
                                            margin: const EdgeInsets.only(right: 8),
                                            width: 8,
                                            height: 8,
                                            decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle),
                                          ),
                                        Icon(
                                          isPasswordRequest
                                              ? Icons.lock_reset_rounded
                                              : (item.type == 'APP_UPDATE' || item.type == 'INVENTORY_UPDATE')
                                                  ? Icons.system_update_rounded
                                                  : item.type == 'LOCATION_UPDATE'
                                                      ? Icons.location_on_outlined
                                                      : item.type == 'ANNOUNCEMENT'
                                                          ? Icons.campaign_rounded
                                                          : Icons.info_outline_rounded,
                                          color: isPasswordRequest
                                              ? AppColors.primary
                                              : (item.type == 'APP_UPDATE' || item.type == 'INVENTORY_UPDATE')
                                                  ? const Color(0xFFD97706)
                                                  : item.type == 'LOCATION_UPDATE'
                                                      ? AppColors.success
                                                      : item.type == 'ANNOUNCEMENT'
                                                          ? AppColors.primaryMid
                                                          : const Color(0xFF0EA5E9),
                                          size: 20,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            item.title,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF111827)),
                                          ),
                                        ),
                                        Text(
                                          _formatTime(item.createdAt),
                                          style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.grey),
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.only(left: 8),
                                          onPressed: () => ref.read(notificationNotifierProvider.notifier).deleteNotification(item.id),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      item.message,
                                      style: const TextStyle(fontSize: 13, color: Color(0xFF4B5563), height: 1.4),
                                    ),
                                    if (isPasswordRequest && !item.isActioned && isAdmin) ...[
                                      const SizedBox(height: 12),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: [
                                          _ActionButton(
                                            label: 'Reject',
                                            isOutline: true,
                                            onTap: () => ref
                                                .read(notificationNotifierProvider.notifier)
                                                .actionResetRequest(item.id, 'reject'),
                                          ),
                                          const SizedBox(width: 8),
                                          _ActionButton(
                                            label: 'Approve',
                                            isOutline: false,
                                            onTap: () => ref
                                                .read(notificationNotifierProvider.notifier)
                                                .actionResetRequest(item.id, 'approve'),
                                          ),
                                        ],
                                      ),
                                    ] else if (isPasswordRequest && item.isActioned) ...[
                                      const SizedBox(height: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE5E7EB),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'Resolved',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF4B5563),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ));
                            },
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      );
    },
  );
}

String _formatTime(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

class _ActionButton extends StatefulWidget {
  final String label;
  final bool isOutline;
  final Future<bool> Function() onTap;

  const _ActionButton({
    required this.label,
    required this.isOutline,
    required this.onTap,
  });

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
      );
    }

    if (widget.isOutline) {
      return OutlinedButton(
        onPressed: () async {
          setState(() => _isLoading = true);
          await widget.onTap();
          if (mounted) setState(() => _isLoading = false);
        },
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.danger,
          side: const BorderSide(color: AppColors.danger),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(widget.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
      );
    }

    return ElevatedButton(
      onPressed: () async {
        setState(() => _isLoading = true);
        await widget.onTap();
        if (mounted) setState(() => _isLoading = false);
      },
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.success,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        elevation: 0,
      ),
      child: Text(widget.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
    );
  }
}
