import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers/page_cache_provider.dart';
import '../../../core/storage/secure_storage.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';

part 'auth_provider.g.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

class AuthState {
  final AuthStatus status;
  final UserModel? user;
  final bool isFirstLogin;
  final String? error;
  final bool isLoading;

  const AuthState({
    this.status = AuthStatus.unknown,
    this.user,
    this.isFirstLogin = false,
    this.error,
    this.isLoading = false,
  });

  AuthState copyWith({
    AuthStatus? status,
    UserModel? user,
    bool? isFirstLogin,
    String? error,
    bool clearError = false,
    bool? isLoading,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      isFirstLogin: isFirstLogin ?? this.isFirstLogin,
      error: clearError ? null : (error ?? this.error),
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

@Riverpod(keepAlive: true)
class AuthNotifier extends _$AuthNotifier {
  bool _hasExplicitAuthAction = false;
  bool _isLoggingOut = false;

  @override
  AuthState build() {
    _checkAuthStatus();
    return const AuthState();
  }

  Future<void> _checkAuthStatus() async {
    final storage = ref.read(secureStorageProvider);
    final isLoggedIn = await storage.isLoggedIn();
    if (_hasExplicitAuthAction) return;

    if (isLoggedIn) {
      final cachedUser = await storage.getUser();
      if (_hasExplicitAuthAction) return;

      if (cachedUser['id'] != null) {
        final user = UserModel(
          id: cachedUser['id']!,
          employeeId: cachedUser['employeeId'] ?? '',
          name: cachedUser['name'] ?? '',
          role: cachedUser['role'] ?? 'employee',
          email: '',
          mobile: '',
          status: 'active',
          isFirstLogin: false,
        );
        state = AuthState(
          status: AuthStatus.authenticated,
          user: user,
          isFirstLogin: false,
        );

        _updateUserFromServerQuietly();
        return;
      }
    }

    if (!_hasExplicitAuthAction) {
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  Future<void> refreshUser() => _updateUserFromServerQuietly();

  Future<void> _updateUserFromServerQuietly() async {
    try {
      final user = await ref.read(authRepositoryProvider).getMe();
      if (state.status == AuthStatus.authenticated) {
        state = AuthState(
          status: AuthStatus.authenticated,
          user: user,
          isFirstLogin: user.isFirstLogin,
        );
      }
    } catch (_) {
      // On network errors keep cached user; true session expiry (401) is
      // handled cleanly through unauthenticatedEventProvider -> handleSessionExpired().
    }
  }

  String _formatError(Object e) {
    if (e is ApiException) {
      return e.message;
    }
    if (e is DioException) {
      if (e.error is ApiException) {
        return (e.error as ApiException).message;
      }
      final data = e.response?.data;
      if (data is Map && data['message'] != null) {
        return data['message'].toString();
      }
      return e.message ?? 'Network error. Please try again.';
    }
    final text = e.toString().replaceFirst('Exception: ', '').trim();
    return text.isNotEmpty ? text : 'Login failed. Please try again.';
  }

  Future<bool> login(String employeeId, String password) async {
    _hasExplicitAuthAction = true;
    ref.read(unauthenticatedEventProvider.notifier).state = false;
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final result = await ref
          .read(authRepositoryProvider)
          .login(employeeId, password);
      try {
        await ref.read(secureStorageProvider).clearPendingResetRequest();
      } catch (_) {}
      ref.read(unauthenticatedEventProvider.notifier).state = false;
      state = AuthState(
        status: AuthStatus.authenticated,
        user: result.user,
        isFirstLogin: result.isFirstLogin,
        isLoading: false,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        isLoading: false,
        error: _formatError(e),
      );
      return false;
    }
  }

  void clearError() {
    if (state.error != null) {
      state = state.copyWith(clearError: true);
    }
  }

  Future<bool> changePassword(
      String currentPassword, String newPassword) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await ref
          .read(authRepositoryProvider)
          .changePassword(currentPassword, newPassword);
      state = state.copyWith(isLoading: false, isFirstLogin: false, clearError: true);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: _formatError(e));
      return false;
    }
  }

  Future<void> handleSessionExpired() async {
    if (_isLoggingOut || state.status != AuthStatus.authenticated) {
      ref.read(unauthenticatedEventProvider.notifier).state = false;
      return;
    }
    await logout(sessionExpiredMessage: 'Your session has expired. Please sign in again.');
  }

  Future<void> logout({String? sessionExpiredMessage}) async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    _hasExplicitAuthAction = true;
    try {
      ref.read(unauthenticatedEventProvider.notifier).state = false;
      await ref.read(authRepositoryProvider).logout();
    } finally {
      clearAllPageCaches(ref);
      ref.read(unauthenticatedEventProvider.notifier).state = false;
      state = AuthState(
        status: AuthStatus.unauthenticated,
        error: sessionExpiredMessage,
      );
      _isLoggingOut = false;
    }
  }
}
