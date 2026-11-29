import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

bool _isRequestingPermissions = false;

/// Requests essential runtime permissions (Notifications, Camera, Media/Storage)
/// sequentially via a single OS batch so prompts are never dropped or overlapped.
Future<void> requestAppPermissions() async {
  if (_isRequestingPermissions) return;
  _isRequestingPermissions = true;

  try {
    final candidates = <Permission>[
      Permission.notification,
      Permission.camera,
      if (Platform.isAndroid || Platform.isIOS) Permission.photos,
      if (Platform.isAndroid) Permission.storage,
    ];

    final toRequest = <Permission>[];
    for (final perm in candidates) {
      final status = await perm.status;
      if (status.isDenied) {
        toRequest.add(perm);
      }
    }

    if (toRequest.isNotEmpty) {
      await toRequest.request();
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('[Permissions] Error requesting app permissions: $e');
    }
  } finally {
    _isRequestingPermissions = false;
  }
}
