import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/keep_alive_service.dart';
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
  bool _isWakingServer = false;
  Timer? _coldStartTimer;

  @override
  void initState() {
    super.initState();
    // Silent Render warm-up while the user types credentials
    Future.microtask(() => ref.read(keepAliveServiceProvider).preWarm());
  }

  @override
  void dispose() {
    _coldStartTimer?.cancel();
    _employeeIdController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;
    _coldStartTimer?.cancel();
    _coldStartTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _isWakingServer = true);
    });

    try {
      await ref.read(authNotifierProvider.notifier).login(
            _employeeIdController.text.trim(),
            _passwordController.text,
          );
    } finally {
      _coldStartTimer?.cancel();
      if (mounted) setState(() => _isWakingServer = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? colorScheme.surface : const Color(0xFFF6F5FA),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Curved Purple Warehouse Header ────────────────────
                    ClipPath(
                      clipper: _HeaderCurveClipper(),
                      child: Container(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          MediaQuery.of(context).padding.top + 28,
                          24,
                          44,
                        ),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF6D28D9), Color(0xFF5B21B6), Color(0xFF4C1D95)],
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(painter: _WarehouseShelvesPainter()),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 78,
                                  height: 78,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(18),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.2),
                                        blurRadius: 14,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Image.asset(
                                    'assets/images/honda_logo.png',
                                    fit: BoxFit.contain,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                const Text(
                                  'TULSI SPARE',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 27,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 28,
                                      height: 1,
                                      color: Colors.white.withValues(alpha: 0.45),
                                    ),
                                    const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 10),
                                      child: Text(
                                        'Warehouse Scanner',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 28,
                                      height: 1,
                                      color: Colors.white.withValues(alpha: 0.45),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // ── Login Form Body ──────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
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
                                color: colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Sign in to access Tulsi Spare',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 22),

                            if (authState.error != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.error_outline, color: colorScheme.onErrorContainer, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        authState.error!,
                                        style: TextStyle(color: colorScheme.onErrorContainer, fontSize: 13),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],

                            if (_isWakingServer && authState.isLoading) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryLight.withValues(alpha: isDark ? 0.15 : 1),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Row(
                                  children: [
                                    SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Connecting to server (waking up)...',
                                        style: TextStyle(color: AppColors.primary, fontSize: 12.5, fontWeight: FontWeight.w500),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],

                            // Employee ID Label + Input
                            Row(
                              children: [
                                const Icon(Icons.person_outline_rounded, size: 18, color: AppColors.primary),
                                const SizedBox(width: 6),
                                Text(
                                  'Employee ID',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _StyledLoginField(
                              controller: _employeeIdController,
                              hint: 'Enter your employee ID',
                              icon: Icons.person_outline_rounded,
                              validator: (v) => v == null || v.trim().isEmpty ? 'Employee ID is required' : null,
                            ),
                            const SizedBox(height: 16),

                            // Password Label + Input
                            Row(
                              children: [
                                const Icon(Icons.lock_outline_rounded, size: 18, color: AppColors.primary),
                                const SizedBox(width: 6),
                                Text(
                                  'Password',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _StyledLoginField(
                              controller: _passwordController,
                              hint: 'Enter your password',
                              icon: Icons.lock_outline_rounded,
                              obscureText: _obscurePassword,
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                  color: colorScheme.onSurfaceVariant,
                                  size: 20,
                                ),
                                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                              ),
                              validator: (v) => v == null || v.isEmpty ? 'Password is required' : null,
                            ),
                            const SizedBox(height: 14),

                            // Remember me & Forgot Password
                            Row(
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => setState(() => _rememberMe = !_rememberMe),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: _rememberMe ? AppColors.primary : Colors.transparent,
                                          borderRadius: BorderRadius.circular(5),
                                          border: Border.all(
                                            color: _rememberMe ? AppColors.primary : colorScheme.outline,
                                            width: 1.5,
                                          ),
                                        ),
                                        child: _rememberMe
                                            ? const Icon(Icons.check, color: Colors.white, size: 14)
                                            : null,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Remember me',
                                        style: TextStyle(fontSize: 13, color: colorScheme.onSurface),
                                      ),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: () => context.push('/forgot-password'),
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Forgot Password?',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),

                            // Primary Login Button
                            SizedBox(
                              height: 52,
                              child: FilledButton.icon(
                                onPressed: authState.isLoading ? null : _handleLogin,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                icon: authState.isLoading
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                                      )
                                    : const Icon(Icons.login_rounded, size: 22),
                                label: Text(
                                  authState.isLoading ? 'Signing in...' : 'Login',
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const Spacer(),

                    // ── Warehouse & Forklift Footer Illustration ──────────
                    SizedBox(
                      height: 112,
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _WarehouseFooterPainter(
                                tint: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : AppColors.primary.withValues(alpha: 0.14),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.verified_user_outlined,
                                  size: 16,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Secure employee access',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StyledLoginField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final Widget? suffixIcon;
  final String? Function(String?)? validator;

  const _StyledLoginField({
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.suffixIcon,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      validator: validator,
      style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75), fontSize: 14),
        prefixIcon: Icon(icon, color: AppColors.primary.withValues(alpha: 0.8), size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: isDark ? colorScheme.surfaceContainerHighest : const Color(0xFFEDEAF6),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.primary.withValues(alpha: 0.15)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.primary.withValues(alpha: 0.15)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
    );
  }
}

class _HeaderCurveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path()..lineTo(0, size.height - 28);
    path.quadraticBezierTo(size.width / 2, size.height + 14, size.width, size.height - 28);
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_) => false;
}

class _WarehouseShelvesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (double x = 16; x < 90; x += 28) {
      canvas.drawRect(Rect.fromLTWH(x, 20, 22, size.height - 35), p);
    }
    for (double x = size.width - 106; x < size.width - 16; x += 28) {
      canvas.drawRect(Rect.fromLTWH(x, 20, 22, size.height - 35), p);
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

class _WarehouseFooterPainter extends CustomPainter {
  final Color tint;
  _WarehouseFooterPainter({required this.tint});

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = tint;

    // Forklift body & mast (left)
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(28, size.height - 58, 42, 24), const Radius.circular(6)), fill);
    canvas.drawRect(Rect.fromLTWH(74, size.height - 82, 6, 52), fill);
    canvas.drawRect(Rect.fromLTWH(80, size.height - 38, 22, 5), fill);
    canvas.drawCircle(Offset(38, size.height - 32), 7, fill);
    canvas.drawCircle(Offset(62, size.height - 32), 7, fill);

    // Stacked spare boxes
    canvas.drawRect(Rect.fromLTWH(98, size.height - 52, 18, 18), fill);
    canvas.drawRect(Rect.fromLTWH(118, size.height - 52, 18, 18), fill);
    canvas.drawRect(Rect.fromLTWH(108, size.height - 72, 18, 18), fill);

    // Warehouse shutter silhouette (right)
    final wx = size.width - 132;
    canvas.drawRect(Rect.fromLTWH(wx, size.height - 74, 110, 44), fill);
    canvas.drawPath(
      Path()
        ..moveTo(wx - 8, size.height - 74)
        ..lineTo(wx + 55, size.height - 96)
        ..lineTo(wx + 118, size.height - 74)
        ..close(),
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant _WarehouseFooterPainter oldDelegate) => oldDelegate.tint != tint;
}
