import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/keep_alive_service.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../shared/utils/local_notification_helper.dart';
import '../../notifications/providers/notification_provider.dart';
import '../providers/auth_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _employeeIdController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _showValidationErrors = false;
  Timer? _errorDismissTimer;
  Timer? _validationDismissTimer;
  Map<String, dynamic>? _approvedResetNotification;
  String? _transientResetWarning;
  Timer? _resetWarningTimer;

  @override
  void initState() {
    super.initState();
    // Silent Render warm-up while the user types credentials
    Future.microtask(() {
      if (!mounted) return;
      ref.read(keepAliveServiceProvider).preWarm();
      _scheduleErrorAutoDismiss(ref.read(authNotifierProvider).error);
      _checkPendingResetDecision();
    });
  }

  @override
  void dispose() {
    _errorDismissTimer?.cancel();
    _validationDismissTimer?.cancel();
    _resetWarningTimer?.cancel();
    _employeeIdController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _scheduleErrorAutoDismiss(String? error) {
    _errorDismissTimer?.cancel();
    if (error == null || error.isEmpty) return;
    _errorDismissTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        ref.read(authNotifierProvider.notifier).clearError();
      }
    });
  }

  void _showTransientWarning(String message) {
    _resetWarningTimer?.cancel();
    if (!mounted) return;
    setState(() => _transientResetWarning = message);
    _resetWarningTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _transientResetWarning = null);
    });
  }

  Future<void> _checkPendingResetDecision() async {
    try {
      final storage = ref.read(secureStorageProvider);
      final saved = await storage.getPendingResetRequest();
      if (saved == null || !mounted) return;

      final status = await ref.read(notificationNotifierProvider.notifier).checkPendingResetStatus();
      if (!mounted || status == null) return;

      final state = status['status']?.toString() ?? '';
      final prevNotified = saved['notifiedStatus'] ?? '';

      if (state == 'APPROVED') {
        final empId = status['employee_id']?.toString() ?? saved['employeeId'] ?? '';
        if (_employeeIdController.text.isEmpty && empId.isNotEmpty) {
          _employeeIdController.text = empId;
        }
        setState(() => _approvedResetNotification = status);

        if (prevNotified != 'APPROVED') {
          await storage.setPendingResetNotifiedStatus('APPROVED');
          await showLocalRouteNotification(
            id: (saved['requestId'] ?? 'approved').hashCode,
            title: status['title']?.toString() ?? 'Password Reset Approved',
            body: status['message']?.toString() ??
                'Your password was reset to temporary default (Pass@1234). Sign in to set a new password.',
            routePayload: '/login',
          );
        }
      } else if (state == 'REJECTED') {
        await storage.clearPendingResetRequest();
        setState(() => _approvedResetNotification = null);
        _showTransientWarning(
          status['message']?.toString() ?? 'Your password reset request was rejected by the administrator.',
        );
      }
    } catch (_) {}
  }

  Future<void> _handleLogin() async {
    setState(() => _showValidationErrors = true);
    if (!_formKey.currentState!.validate()) {
      _validationDismissTimer?.cancel();
      _validationDismissTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        setState(() => _showValidationErrors = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _formKey.currentState?.validate();
        });
      });
      return;
    }

    FocusScope.of(context).unfocus();
    await ref.read(authNotifierProvider.notifier).login(
          _employeeIdController.text.trim(),
          _passwordController.text,
        );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(
      authNotifierProvider.select((s) => s.error),
      (_, next) => _scheduleErrorAutoDismiss(next),
    );
    final authState = ref.watch(authNotifierProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final isWide = media.size.width >= 600;
    final horizontalPad = isWide ? 32.0 : 24.0;

    final pageBg = isDark ? AppColors.loginDarkBg : AppColors.loginPageTint;
    final titleColor = isDark ? colorScheme.onSurface : AppColors.loginTitleText;
    final subtitleColor = isDark ? AppColors.loginDarkSubtitleText : AppColors.loginSubtitleText;
    final accentColor = isDark ? AppColors.darkPrimaryAccent : AppColors.loginPrimaryPurple;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
      backgroundColor: pageBg,
      body: SafeArea(
        top: false,
        bottom: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ── Curved Purple Warehouse Hero ────────────────────────
                      _LoginHero(topInset: media.padding.top),

                      // ── Centered Responsive Login Form ──────────────────────
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(horizontalPad, 10, horizontalPad, 8),
                            child: Form(
                              key: _formKey,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Employee Login',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Sign in to access Tulsi Spare',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: subtitleColor,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                  const SizedBox(height: 16),

                                  if (authState.error != null) ...[
                                    Semantics(
                                      liveRegion: true,
                                      child: Container(
                                        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                                        decoration: BoxDecoration(
                                          color: colorScheme.errorContainer,
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: colorScheme.error.withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.error_outline_rounded,
                                              color: colorScheme.onErrorContainer,
                                              size: 19,
                                            ),
                                            const SizedBox(width: 9),
                                            Expanded(
                                              child: Text(
                                                authState.error!,
                                                style: TextStyle(
                                                  color: colorScheme.onErrorContainer,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Dismiss error',
                                              icon: Icon(
                                                Icons.close_rounded,
                                                size: 18,
                                                color: colorScheme.onErrorContainer,
                                              ),
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                              onPressed: () =>
                                                  ref.read(authNotifierProvider.notifier).clearError(),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                  ],

                                  if (_approvedResetNotification != null) ...[
                                    Container(
                                      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                                      decoration: BoxDecoration(
                                        color: AppColors.adaptiveTint(
                                          context,
                                          const Color(0xFFDCFCE7),
                                          AppColors.success,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: AppColors.success.withValues(alpha: 0.45),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.notifications_active_rounded,
                                            color: AppColors.success,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _approvedResetNotification?['title']?.toString() ??
                                                      'Password Reset Approved',
                                                  style: TextStyle(
                                                    color: titleColor,
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  _approvedResetNotification?['message']?.toString() ??
                                                      'Sign in with your temporary password to set a new password.',
                                                  style: const TextStyle(
                                                    color: AppColors.success,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Dismiss notification',
                                            icon: Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                              color: titleColor,
                                            ),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                            onPressed: () async {
                                              await ref.read(secureStorageProvider).clearPendingResetRequest();
                                              if (mounted) {
                                                setState(() => _approvedResetNotification = null);
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                  ],

                                  if (_transientResetWarning != null) ...[
                                    Container(
                                      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                                      decoration: BoxDecoration(
                                        color: colorScheme.errorContainer,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: colorScheme.error.withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.warning_amber_rounded,
                                            color: colorScheme.onErrorContainer,
                                            size: 19,
                                          ),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Text(
                                              _transientResetWarning!,
                                              style: TextStyle(
                                                color: colorScheme.onErrorContainer,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Dismiss warning',
                                            icon: Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                              color: colorScheme.onErrorContainer,
                                            ),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                            onPressed: () {
                                              _resetWarningTimer?.cancel();
                                              setState(() => _transientResetWarning = null);
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                  ],

                                  // Employee ID Label + Input
                                  _FieldLabel(
                                    icon: Icons.person_outline_rounded,
                                    label: 'Username',
                                    iconColor: accentColor,
                                    textColor: titleColor,
                                  ),
                                  const SizedBox(height: 8),
                                  _StyledLoginField(
                                    controller: _employeeIdController,
                                    hint: 'Email or Phone number',
                                    icon: Icons.person_outline_rounded,
                                    textInputAction: TextInputAction.next,
                                    onChanged: (_) =>
                                        ref.read(authNotifierProvider.notifier).clearError(),
                                    validator: (v) {
                                      if (!_showValidationErrors) return null;
                                      return v == null || v.trim().isEmpty ? 'Employee ID is required' : null;
                                    },
                                  ),
                                  const SizedBox(height: 16),

                                  // Password Label + Input
                                  _FieldLabel(
                                    icon: Icons.lock_outline_rounded,
                                    label: 'Password',
                                    iconColor: accentColor,
                                    textColor: titleColor,
                                  ),
                                  const SizedBox(height: 8),
                                  _StyledLoginField(
                                    controller: _passwordController,
                                    hint: 'Enter your password',
                                    icon: Icons.lock_outline_rounded,
                                    obscureText: _obscurePassword,
                                    textInputAction: TextInputAction.done,
                                    onChanged: (_) =>
                                        ref.read(authNotifierProvider.notifier).clearError(),
                                    onFieldSubmitted: (_) => authState.isLoading ? null : _handleLogin(),
                                    suffixIcon: IconButton(
                                      tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        color: subtitleColor,
                                        size: 20,
                                      ),
                                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                    ),
                                    validator: (v) {
                                      if (!_showValidationErrors) return null;
                                      return v == null || v.isEmpty ? 'Password is required' : null;
                                    },
                                  ),
                                  const SizedBox(height: 14),

                                  // Remember me & Forgot Password
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 12,
                                    runSpacing: 6,
                                    children: [
                                      Semantics(
                                        checked: _rememberMe,
                                        label: 'Remember me',
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(8),
                                          onTap: () => setState(() => _rememberMe = !_rememberMe),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  width: 21,
                                                  height: 21,
                                                  decoration: BoxDecoration(
                                                    color: _rememberMe
                                                        ? AppColors.loginPrimaryPurple
                                                        : Colors.transparent,
                                                    borderRadius: BorderRadius.circular(5.5),
                                                    border: Border.all(
                                                      color: _rememberMe
                                                          ? AppColors.loginPrimaryPurple
                                                          : (isDark
                                                              ? AppColors.loginDarkInputBorder
                                                              : AppColors.loginInputBorder),
                                                      width: 1.6,
                                                    ),
                                                  ),
                                                  child: _rememberMe
                                                      ? const Icon(Icons.check, color: Colors.white, size: 15)
                                                      : null,
                                                ),
                                                const SizedBox(width: 9),
                                                Text(
                                                  'Remember me',
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w500,
                                                    color: titleColor,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () async {
                                          await context.push('/forgot-password');
                                          if (mounted) _checkPendingResetDecision();
                                        },
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        child: Text(
                                          'Forgot Password?',
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: accentColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 22),

                                  // Primary Login Button
                                  Container(
                                    height: 58,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      boxShadow: isDark
                                          ? null
                                          : [
                                              BoxShadow(
                                                color: AppColors.loginPrimaryPurple.withValues(alpha: 0.28),
                                                blurRadius: 16,
                                                offset: const Offset(0, 6),
                                              ),
                                            ],
                                    ),
                                    child: FilledButton.icon(
                                      onPressed: authState.isLoading ? null : _handleLogin,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: AppColors.loginPrimaryPurple,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                      ),
                                      icon: authState.isLoading
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                color: Colors.white,
                                                strokeWidth: 2.2,
                                              ),
                                            )
                                          : const Icon(Icons.login_rounded, size: 22),
                                      label: Text(
                                        authState.isLoading ? 'Signing in...' : 'Login',
                                        style: const TextStyle(
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      const Spacer(),
                      const SizedBox(height: 4),

                      // ── Warehouse Illustration & Security Footer ────────────
                      _LoginWarehouseFooter(
                        isDark: isDark,
                        subtitleColor: subtitleColor,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
      ),
    );
  }
}

class _LoginHero extends StatelessWidget {
  final double topInset;

  const _LoginHero({required this.topInset});

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: _HeaderCurveClipper(),
      child: SizedBox(
        width: double.infinity,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Real warehouse background photo behind translucent purple tint
            Positioned.fill(
              child: Image.asset(
                'assets/images/login-bg.png',
                fit: BoxFit.cover,
                alignment: Alignment.center,
              ),
            ),
            // Translucent deep purple overlay preserving subtle aisle depth
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppColors.loginBrightPurple.withValues(alpha: AppColors.loginBgOverlayOpacity),
                      AppColors.loginPrimaryPurple.withValues(alpha: AppColors.loginBgOverlayOpacity + 0.04),
                      AppColors.loginDeepPurple.withValues(alpha: AppColors.loginBgOverlayOpacity + 0.08),
                    ],
                  ),
                ),
              ),
            ),
            // Brand emblem, title & tagline
            Padding(
              padding: EdgeInsets.fromLTRB(24, topInset + 26, 24, 34),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 74,
                    height: 74,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.loginCardSurface,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.22),
                          blurRadius: 16,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/images/honda_logo.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'TULSI SPARE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 28,
                        height: 1.2,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                      const Flexible(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            'Warehouse Scanner',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: 28,
                        height: 1.2,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                    ],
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

class _LoginWarehouseFooter extends StatelessWidget {
  final bool isDark;
  final Color subtitleColor;

  const _LoginWarehouseFooter({
    required this.isDark,
    required this.subtitleColor,
  });

  @override
  Widget build(BuildContext context) {
    final silhouetteTint = isDark
        ? AppColors.darkPrimaryAccent.withValues(alpha: 0.28)
        : const Color(0xFFB394E2).withValues(alpha: 0.48);
    final bandWash = isDark
        ? AppColors.darkPrimaryAccent.withValues(alpha: 0.08)
        : AppColors.loginInputBorder.withValues(alpha: 0.30);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.bottomCenter,
          children: [
            // Soft bottom wash echoing the gentle slope behind the illustration
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 52,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      bandWash,
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 158,
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.hardEdge,
                child: Image.asset(
                  'assets/images/warehouse-bg-loginpage.png',
                  color: silhouetteTint,
                  colorBlendMode: BlendMode.srcIn,
                  width: 480,
                  height: 230,
                ),
              ),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          color: bandWash,
          padding: const EdgeInsets.only(top: 6, bottom: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 17,
                color: subtitleColor,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  'Secure employee access',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: subtitleColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color iconColor;
  final Color textColor;

  const _FieldLabel({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

class _StyledLoginField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final Widget? suffixIcon;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final String? Function(String?)? validator;

  const _StyledLoginField({
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.suffixIcon,
    this.textInputAction = TextInputAction.next,
    this.onChanged,
    this.onFieldSubmitted,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? AppColors.loginDarkInputBorder : AppColors.loginInputBorder;
    final iconTint = isDark ? AppColors.darkPrimaryAccent : AppColors.loginPrimaryPurple;
    final hintColor = isDark ? AppColors.loginDarkSubtitleText.withValues(alpha: 0.72) : AppColors.loginSubtitleText.withValues(alpha: 0.8);

    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      validator: validator,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      style: TextStyle(
        fontSize: 14.5,
        color: isDark ? colorScheme.onSurface : AppColors.loginTitleText,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: hintColor, fontSize: 14.5),
        prefixIcon: Icon(icon, color: iconTint, size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: isDark ? AppColors.loginDarkInputFill : AppColors.loginInputFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: borderColor, width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: borderColor, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: iconTint, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: colorScheme.error, width: 1.3),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: colorScheme.error, width: 1.6),
        ),
      ),
    );
  }
}

class _HeaderCurveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path()..lineTo(0, size.height - 32);
    path.quadraticBezierTo(size.width * 0.5, size.height + 16, size.width, size.height - 32);
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_) => false;
}
