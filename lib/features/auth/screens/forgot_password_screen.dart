import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../shared/utils/local_notification_helper.dart';
import '../../notifications/providers/notification_provider.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _employeeIdController = TextEditingController();

  bool _isSubmitting = false;
  bool _isCheckingStatus = false;
  bool _showValidationErrors = false;
  Map<String, dynamic>? _resetStatus;
  String? _feedbackMessage;
  bool _feedbackIsError = false;
  Timer? _feedbackTimer;
  Timer? _validationTimer;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadExistingStatus);
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _validationTimer?.cancel();
    _pollTimer?.cancel();
    _employeeIdController.dispose();
    super.dispose();
  }

  void _showTransientFeedback(String message, {bool isError = false}) {
    _feedbackTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _feedbackMessage = message;
      _feedbackIsError = isError;
    });
    _feedbackTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _feedbackMessage = null);
    });
  }

  Future<void> _loadExistingStatus({bool showSpinner = false}) async {
    final storage = ref.read(secureStorageProvider);
    final saved = await storage.getPendingResetRequest();
    if (saved == null || !mounted) {
      _pollTimer?.cancel();
      if (mounted && _resetStatus != null) setState(() => _resetStatus = null);
      return;
    }

    if (_employeeIdController.text.isEmpty && (saved['employeeId'] ?? '').isNotEmpty) {
      _employeeIdController.text = saved['employeeId']!;
    }

    if (showSpinner && mounted) setState(() => _isCheckingStatus = true);
    final status = await ref.read(notificationNotifierProvider.notifier).checkPendingResetStatus();
    if (!mounted) return;

    setState(() {
      _isCheckingStatus = false;
      _resetStatus = status;
    });

    final state = status?['status']?.toString() ?? '';
    final prevNotified = saved['notifiedStatus'] ?? '';

    if (state == 'PENDING') {
      _ensurePolling();
    } else {
      _pollTimer?.cancel();
      if (state == 'APPROVED' && prevNotified != 'APPROVED') {
        await storage.setPendingResetNotifiedStatus('APPROVED');
        await showLocalRouteNotification(
          id: (saved['requestId'] ?? 'approved').hashCode,
          title: status?['title']?.toString() ?? 'Password Reset Approved',
          body: status?['message']?.toString() ??
              'Your password reset request was approved. Sign in with your temporary password to set a new password.',
          routePayload: '/login',
        );
      } else if (state == 'REJECTED' && prevNotified != 'REJECTED') {
        await storage.setPendingResetNotifiedStatus('REJECTED');
        await showLocalRouteNotification(
          id: (saved['requestId'] ?? 'rejected').hashCode,
          title: 'Password Reset Rejected',
          body: 'Your password reset request was rejected by the administrator.',
          routePayload: '/forgot-password',
        );
      }
    }
  }

  void _ensurePolling() {
    if (_pollTimer?.isActive ?? false) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) _loadExistingStatus();
    });
  }

  Future<void> _submit() async {
    setState(() => _showValidationErrors = true);
    if (!_formKey.currentState!.validate()) {
      _validationTimer?.cancel();
      _validationTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        setState(() => _showValidationErrors = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _formKey.currentState?.validate();
        });
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSubmitting = true);

    final empId = _employeeIdController.text.trim().toUpperCase();
    final result = await ref
        .read(notificationNotifierProvider.notifier)
        .requestPasswordResetDetailed(empId);

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    _showTransientFeedback(result.message, isError: !result.success);

    if (result.success) {
      await _loadExistingStatus();
    }
  }

  Future<void> _startNewRequest() async {
    _pollTimer?.cancel();
    await ref.read(secureStorageProvider).clearPendingResetRequest();
    if (!mounted) return;
    setState(() => _resetStatus = null);
  }

  void _goToLogin() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = AppColors.adaptivePrimary(context);
    final statusStr = _resetStatus?['status']?.toString() ?? '';
    final hasActivePendingOrDecision = _resetStatus != null && statusStr.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        title: const Text(
          'Forgot Password',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Icon(Icons.lock_outline_rounded, size: 60, color: accent),
              const SizedBox(height: 16),
              Text(
                'Reset Your Password',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
              ),
              const SizedBox(height: 8),
              Text(
                'Request administrator approval. Once approved, sign in with your temporary password to set a new password.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: colorScheme.onSurfaceVariant, height: 1.4),
              ),
              const SizedBox(height: 22),

              if (_feedbackMessage != null) ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                  decoration: BoxDecoration(
                    color: _feedbackIsError
                        ? colorScheme.errorContainer
                        : AppColors.adaptiveTint(context, const Color(0xFFDCFCE7), AppColors.success),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _feedbackIsError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
                        color: _feedbackIsError ? colorScheme.onErrorContainer : AppColors.success,
                        size: 19,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _feedbackMessage!,
                          style: TextStyle(
                            color: _feedbackIsError ? colorScheme.onErrorContainer : colorScheme.onSurface,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: _feedbackIsError ? colorScheme.onErrorContainer : colorScheme.onSurface,
                        ),
                        onPressed: () {
                          _feedbackTimer?.cancel();
                          setState(() => _feedbackMessage = null);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              if (hasActivePendingOrDecision) ...[
                _DecisionNotificationCard(
                  status: _resetStatus!,
                  isChecking: _isCheckingStatus,
                  onRefresh: () => _loadExistingStatus(showSpinner: true),
                  onBackToLogin: _goToLogin,
                  onNewRequest: _startNewRequest,
                ),
                const SizedBox(height: 20),
              ],

              if (!hasActivePendingOrDecision) ...[
                TextFormField(
                  controller: _employeeIdController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Employee ID',
                    hintText: 'Enter your Employee ID',
                    prefixIcon: Icon(Icons.person_outline_rounded, color: accent),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: (v) {
                    if (!_showValidationErrors) return null;
                    return v == null || v.trim().isEmpty ? 'Employee ID is required' : null;
                  },
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _isSubmitting ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.arrow_forward_rounded),
                    label: Text(
                      _isSubmitting ? 'Submitting...' : 'Request Reset',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.adaptiveTint(context, AppColors.primaryLight, AppColors.primary),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline_rounded, color: accent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'A reset request notification will be sent to the Administrator for approval.',
                          style: TextStyle(fontSize: 13, color: colorScheme.onSurface),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DecisionNotificationCard extends StatelessWidget {
  final Map<String, dynamic> status;
  final bool isChecking;
  final VoidCallback onRefresh;
  final VoidCallback onBackToLogin;
  final VoidCallback onNewRequest;

  const _DecisionNotificationCard({
    required this.status,
    required this.isChecking,
    required this.onRefresh,
    required this.onBackToLogin,
    required this.onNewRequest,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final state = status['status']?.toString() ?? 'PENDING';
    final empId = status['employee_id']?.toString() ?? '';
    final title = status['title']?.toString() ?? 'Reset Status';
    final message = status['message']?.toString() ?? '';

    final bool isApproved = state == 'APPROVED';
    final bool isRejected = state == 'REJECTED';
    final bool isPending = state == 'PENDING';

    final Color badgeColor = isApproved
        ? AppColors.success
        : isRejected
            ? colorScheme.error
            : isPending
                ? AppColors.adaptivePrimary(context)
                : AppColors.warning;

    final IconData icon = isApproved
        ? Icons.notifications_active_rounded
        : isRejected
            ? Icons.cancel_outlined
            : isPending
                ? Icons.hourglass_top_rounded
                : Icons.verified_user_outlined;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: isApproved ? onBackToLogin : null,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.adaptiveTint(
              context,
              isApproved
                  ? const Color(0xFFDCFCE7)
                  : isRejected
                      ? const Color(0xFFFEE2E2)
                      : AppColors.primaryLight,
              badgeColor,
              darkAlpha: 0.16,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, color: badgeColor, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      empId.isNotEmpty ? '$title ($empId)' : title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: TextStyle(
                  fontSize: 13.5,
                  color: colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              if (isApproved)
                FilledButton.icon(
                  onPressed: onBackToLogin,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text(
                    'Back to Login',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              if (isPending)
                OutlinedButton.icon(
                  onPressed: isChecking ? null : onRefresh,
                  icon: isChecking
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(isChecking ? 'Checking...' : 'Check Admin Decision'),
                ),
              if (!isPending && !isApproved)
                FilledButton(
                  onPressed: onNewRequest,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Submit New Request', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              if (isPending) ...[
                const SizedBox(height: 6),
                TextButton(
                  onPressed: onNewRequest,
                  child: const Text('Cancel & Switch Employee ID', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
