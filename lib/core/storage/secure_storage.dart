import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'secure_storage.g.dart';

class SecureStorage {
  static const _tokenKey = 'wms_auth_token';
  static const _userIdKey = 'wms_user_id';
  static const _employeeIdKey = 'wms_employee_id';
  static const _roleKey = 'wms_role';
  static const _userNameKey = 'wms_user_name';
  static const _pendingResetIdKey = 'wms_pending_reset_id';
  static const _pendingResetSecretKey = 'wms_pending_reset_secret';
  static const _pendingResetEmpKey = 'wms_pending_reset_emp';
  static const _pendingResetNotifiedStatusKey = 'wms_pending_reset_notified_status';

  final FlutterSecureStorage _storage;

  SecureStorage()
      : _storage = const FlutterSecureStorage(
          aOptions: AndroidOptions(encryptedSharedPreferences: true),
        );

  Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  Future<String?> getToken() => _storage.read(key: _tokenKey);

  Future<void> saveUser({
    required String id,
    required String employeeId,
    required String name,
    required String role,
  }) async {
    await Future.wait([
      _storage.write(key: _userIdKey, value: id),
      _storage.write(key: _employeeIdKey, value: employeeId),
      _storage.write(key: _userNameKey, value: name),
      _storage.write(key: _roleKey, value: role),
      _storage.write(key: 'wms_login_time', value: DateTime.now().toIso8601String()),
    ]);
  }

  Future<Map<String, String?>> getUser() async {
    final results = await Future.wait([
      _storage.read(key: _userIdKey),
      _storage.read(key: _employeeIdKey),
      _storage.read(key: _userNameKey),
      _storage.read(key: _roleKey),
      _storage.read(key: 'wms_login_time'),
    ]);
    return {
      'id': results[0],
      'employeeId': results[1],
      'name': results[2],
      'role': results[3],
      'loginTime': results[4],
    };
  }

  Future<void> saveLocalInventoryVersion(String version) async {
    await _storage.write(key: 'wms_local_inventory_version', value: version);
  }

  Future<String> getLocalInventoryVersion() async {
    return await _storage.read(key: 'wms_local_inventory_version') ?? 'v0';
  }

  Future<void> savePendingResetRequest({
    required String requestId,
    required String requestSecret,
    required String employeeId,
    String notifiedStatus = '',
  }) async {
    await Future.wait([
      _storage.write(key: _pendingResetIdKey, value: requestId),
      _storage.write(key: _pendingResetSecretKey, value: requestSecret),
      _storage.write(key: _pendingResetEmpKey, value: employeeId),
      _storage.write(key: _pendingResetNotifiedStatusKey, value: notifiedStatus),
    ]);
  }

  Future<Map<String, String>?> getPendingResetRequest() async {
    final results = await Future.wait([
      _storage.read(key: _pendingResetIdKey),
      _storage.read(key: _pendingResetSecretKey),
      _storage.read(key: _pendingResetEmpKey),
      _storage.read(key: _pendingResetNotifiedStatusKey),
    ]);
    final id = results[0];
    final secret = results[1];
    final emp = results[2];
    if (id == null || id.isEmpty || secret == null || secret.isEmpty) {
      return null;
    }
    return {
      'requestId': id,
      'requestSecret': secret,
      'employeeId': emp ?? '',
      'notifiedStatus': results[3] ?? '',
    };
  }

  Future<void> setPendingResetNotifiedStatus(String status) =>
      _storage.write(key: _pendingResetNotifiedStatusKey, value: status);

  Future<void> clearPendingResetRequest() async {
    await Future.wait([
      _storage.delete(key: _pendingResetIdKey),
      _storage.delete(key: _pendingResetSecretKey),
      _storage.delete(key: _pendingResetEmpKey),
      _storage.delete(key: _pendingResetNotifiedStatusKey),
    ]);
  }

  Future<void> clearAll() async {
    await Future.wait([
      _storage.delete(key: _tokenKey),
      _storage.delete(key: _userIdKey),
      _storage.delete(key: _employeeIdKey),
      _storage.delete(key: _userNameKey),
      _storage.delete(key: _roleKey),
      _storage.delete(key: 'wms_login_time'),
      _storage.delete(key: 'wms_local_inventory_version'),
    ]);
  }

  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }
}

@riverpod
SecureStorage secureStorage(Ref ref) => SecureStorage();
