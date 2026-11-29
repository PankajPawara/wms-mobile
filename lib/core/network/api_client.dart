import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../constants/app_strings.dart';
import '../storage/secure_storage.dart';
import 'api_endpoints.dart';

part 'api_client.g.dart';

class ApiException implements Exception {
  final String message;
  final String errorCode;
  final int statusCode;
  final List<String> errors;
  final int? retryAfterSeconds;

  ApiException({
    required this.message,
    required this.errorCode,
    required this.statusCode,
    this.errors = const [],
    this.retryAfterSeconds,
  });

  @override
  String toString() => message;
}

class ApiClient {
  final Dio _dio;
  final SecureStorage _storage;
  final void Function()? onUnauthenticated;
  DateTime _lastApiActivityAt = DateTime.fromMillisecondsSinceEpoch(0);

  DateTime get lastApiActivityAt => _lastApiActivityAt;

  ApiClient(this._storage, {this.onUnauthenticated})
      : _dio = Dio(
          BaseOptions(
            baseUrl: ApiEndpoints.baseUrl,
            connectTimeout: const Duration(seconds: 60),
            receiveTimeout: const Duration(seconds: 120),
            sendTimeout: const Duration(seconds: 120),
          ),
        ) {
    _dio.interceptors.add(_authInterceptor());
    _dio.interceptors.add(_errorInterceptor());
  }

  InterceptorsWrapper _authInterceptor() {
    return InterceptorsWrapper(
      onRequest: (options, handler) async {
        _lastApiActivityAt = DateTime.now();
        final token = await _storage.getToken();
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        options.headers['X-Client-Platform'] = Platform.isAndroid ? 'Android' : 'iOS';
        if (options.data is FormData) {
          options.headers.remove('Content-Type');
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        _lastApiActivityAt = DateTime.now();
        handler.next(response);
      },
    );
  }

  InterceptorsWrapper _errorInterceptor() {
    return InterceptorsWrapper(
      onError: (error, handler) {
        if (error.response != null) {
          final status = error.response!.statusCode ?? 500;
          final data = error.response!.data;
          if (status == 401 && onUnauthenticated != null) {
            onUnauthenticated!();
          }

          int? retryAfter;
          final headerVal = error.response!.headers.value('retry-after');
          if (headerVal != null) {
            retryAfter = int.tryParse(headerVal.trim());
          }

          handler.reject(error.copyWith(
            error: ApiException(
              message: data is Map<String, dynamic> ? (data['message'] ?? AppStrings.error) : 'Unauthorized or Invalid Token',
              errorCode: data is Map<String, dynamic> ? (data['error_code'] ?? 'INTERNAL_ERROR') : 'UNAUTHORIZED',
              statusCode: status,
              errors: data is Map<String, dynamic> ? List<String>.from(data['errors'] ?? []) : [],
              retryAfterSeconds: retryAfter,
            ),
          ));
          return;
        }

        String message = 'Unable to connect to server. Please check your internet connection.';
        String code = 'NETWORK_ERROR';

        if (error.type == DioExceptionType.connectionTimeout) {
          message = 'Server is waking up (cold start). Please wait a moment and retry.';
          code = 'CONNECTION_TIMEOUT';
        } else if (error.type == DioExceptionType.sendTimeout) {
          message = 'Upload timed out. Please check your internet speed and retry.';
          code = 'SEND_TIMEOUT';
        } else if (error.type == DioExceptionType.receiveTimeout) {
          message = 'Server took too long to process the data. Please try again.';
          code = 'RECEIVE_TIMEOUT';
        } else if (error.type == DioExceptionType.connectionError) {
          message = 'Cannot connect to server. Working offline cleanly.';
          code = 'CONNECTION_ERROR';
        }

        handler.reject(error.copyWith(
          error: ApiException(
            message: message,
            errorCode: code,
            statusCode: 0,
          ),
        ));
      },
    );
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? queryParams}) async {
    try {
      final response = await _dio.get(path, queryParameters: queryParams);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.error is ApiException) throw e.error!;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> post(String path, {dynamic data, ProgressCallback? onSendProgress}) async {
    try {
      final response = await _dio.post(path, data: data, onSendProgress: onSendProgress);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.error is ApiException) throw e.error!;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> patch(String path, {dynamic data}) async {
    try {
      final response = await _dio.patch(path, data: data);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.error is ApiException) throw e.error!;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> put(String path, {dynamic data}) async {
    try {
      final response = await _dio.put(path, data: data);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.error is ApiException) throw e.error!;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> delete(String path, {dynamic data}) async {
    try {
      final response = await _dio.delete(path, data: data);
      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.error is ApiException) throw e.error!;
      rethrow;
    }
  }
}

final unauthenticatedEventProvider = StateProvider<bool>((ref) => false);

@riverpod
ApiClient apiClient(Ref ref) {
  final storage = ref.watch(secureStorageProvider);
  return ApiClient(storage, onUnauthenticated: () {
    ref.read(unauthenticatedEventProvider.notifier).state = true;
  });
}
