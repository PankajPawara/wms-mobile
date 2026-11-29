import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../features/auth/providers/auth_provider.dart';

/// A [ChangeNotifier] that listens to [AuthNotifier] and notifies GoRouter's
/// [refreshListenable] only on navigation-relevant auth state changes.
class AuthListenable extends ChangeNotifier {
  AuthListenable(Ref ref) {
    ref.listen<AuthState>(
      authNotifierProvider,
      (previous, next) {
        if (previous?.status != next.status ||
            previous?.isFirstLogin != next.isFirstLogin) {
          notifyListeners();
        }
      },
    );

    // Handle mid-session 401 outside GoRouter.redirect so redirect stays pure.
    ref.listen<bool>(
      unauthenticatedEventProvider,
      (previous, next) {
        if (next == true) {
          ref.read(unauthenticatedEventProvider.notifier).state = false;
          Future.microtask(
            () => ref.read(authNotifierProvider.notifier).handleSessionExpired(),
          );
        }
      },
    );
  }
}
