class ApiEndpoints {
  ApiEndpoints._();

  static const bool isProduction = true;

  static const String _productionUrl = 'https://wms-backend-sb54.onrender.com/api';
  static const String _localUrl = 'http://127.0.0.1:5000/api';

  static const String baseUrl = isProduction ? _productionUrl : _localUrl;

  // Auth
  static const String login = '/auth/login';
  static const String changePassword = '/auth/change-password';
  static const String me = '/auth/me';
  static const String heartbeat = '/auth/heartbeat';
  static const String logout = '/auth/logout';

  // Users (Admin)
  static const String users = '/users';
  static const String usersPresence = '/users/presence';
  static String userById(String id) => '/users/$id';
  static String userStatus(String id) => '/users/$id/status';
  static String userResetPassword(String id) => '/users/$id/reset-password';

  // Inventory & File Upload / Download
  static const String inventory = '/inventory';
  static const String inventoryVersion = '/inventory/version';
  static const String inventoryDownload = '/inventory/download';
  static const String inventoryImport = '/inventory/import';
  static const String inventoryImportValidate = '/inventory/import/validate';
  static const String inventoryImportConfirm = '/inventory/import/confirm';
  static const String inventoryImports = '/inventory/imports';
  static String inventoryItem(String id) => '/inventory/$id';
  static String inventoryBarcode(String barcode) => '/inventory/barcode/$barcode';
  static const String inventorySearch = '/inventory/search';

  // Scans & Analytics
  static const String scanEvents = '/scans/events';
  static const String scanSync = '/scans/sync';
  static const String scanMySummary = '/scans/my-summary';
  static const String scanReport = '/scans/report';

  // Announcements & Unified Communications
  static const String announcements = '/announcements';
  static String announcementById(String id) => '/announcements/$id';
  static String announcementRead(String id) => '/announcements/$id/read';
  static const String announcementsAdminAll = '/announcements/admin/all';
  static String announcementPublish(String id) => '/announcements/$id/publish';
  static String announcementCancel(String id) => '/announcements/$id/cancel';
  static String announcementArchive(String id) => '/announcements/$id/archive';
  static String announcementResendPush(String id) => '/announcements/$id/resend-push';

  static const String communications = '/communications';
  static String communicationRead(String source, String id) => '/communications/$source/$id/read';
  static String communicationDelete(String source, String id) => '/communications/$source/$id';
  static const String communicationsReadBatch = '/communications/read-batch';
  static const String communicationsReadAll = '/communications/read-all';

  // Employee Requests (Admins only recipient)
  static const String requests = '/requests';
  static const String requestsMy = '/requests/my';
  static String requestById(String id) => '/requests/$id';
  static String requestRespond(String id) => '/requests/$id/respond';
  static String requestRead(String id) => '/requests/$id/read';

  // Personal Attendance Tracker
  static const String attendanceMy = '/attendance/my';

  // Sync & Parts Master
  static const String syncStatus = '/sync/status';
  static const String syncPartsMaster = '/sync/parts-master';
  static String syncPartsMasterItem(String partNo) => '/sync/parts-master/${Uri.encodeComponent(partNo)}';

  // Notifications & Password Reset
  static const String notifications = '/notifications';
  static const String resetRequest = '/notifications/reset-request';
  static String resetRequestStatus(String id) => '/notifications/reset-request/$id/status';

  // System
  static const String systemHealth = '/system/health';
  static const String systemAppConfig = '/system/app-config';
  static const String systemInfo = '/system/info';
  static const String systemDiagnostics = '/system/diagnostics';
}
