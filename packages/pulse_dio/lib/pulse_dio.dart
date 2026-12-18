import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pulse_dev/pulse_dev.dart';

/// A [Interceptor] for [Dio] that automatically captures network requests
/// and sends them to the Pulse pipeline as [NetworkEvent]s.
///
/// Ensure that Pulse is initialized and [observer] is provided.
///
/// Add it **first**, before interceptors that retry, refresh tokens or
/// resolve requests from a cache, so the time it reports covers the whole
/// request. The start time travels with the request in
/// [RequestOptions.extra], so it survives `options.copyWith(...)`.
///
/// Request and response bodies are passed on only when they are plain JSON
/// values (strings, numbers, booleans, lists and string-keyed maps of them).
/// Anything else, such as `FormData`, a stream or raw bytes, is replaced with
/// a short placeholder like `<FormData>`, so the event can still be sent.
/// Bodies are only recorded at all when `PulseNetworkConfig.captureBody` is
/// on.
///
/// ```dart
/// final dio = Dio();
/// final observer = Pulse.network;
/// if (observer != null) {
///   dio.interceptors.add(PulseDioInterceptor(observer: observer));
/// }
/// ```
class PulseDioInterceptor extends Interceptor {
  /// The network observer that constructs and dispatches [NetworkEvent]s.
  final PulseNetworkObserver observer;

  /// The [RequestOptions.extra] key that holds a request's start time.
  static const String startTimeKey = 'pulse.start_time';

  /// Creates a [PulseDioInterceptor] that reports requests to [observer].
  PulseDioInterceptor({required this.observer});

  /// Records the start time for [options] before the request is sent.
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[startTimeKey] = DateTime.now();
    super.onRequest(options, handler);
  }

  /// Captures a successful [response] as a [NetworkEvent].
  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    _capture(
      options: response.requestOptions,
      response: response,
    );
    super.onResponse(response, handler);
  }

  /// Captures a failed request ([err]) as a [NetworkEvent].
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _capture(
      options: err.requestOptions,
      response: err.response,
      error: err,
    );
    super.onError(err, handler);
  }

  void _capture({
    required RequestOptions options,
    Response? response,
    DioException? error,
  }) {
    // Reporting must never change the outcome of the app's request.
    try {
      _report(options: options, response: response, error: error);
    } catch (_) {
      // Swallowed on purpose: see above.
    }
  }

  void _report({
    required RequestOptions options,
    Response? response,
    DioException? error,
  }) {
    final startTime = options.extra.remove(startTimeKey);
    if (startTime is! DateTime) return;

    final duration = DateTime.now().difference(startTime);

    final method = options.method.toUpperCase();
    final url = options.uri.toString();
    final statusCode = response?.statusCode;

    // Convert headers safely
    Map<String, String>? reqHeaders;
    if (options.headers.isNotEmpty) {
      reqHeaders = options.headers
          .map((key, value) => MapEntry(key, _headerValue(value)));
    }

    Map<String, String>? resHeaders;
    if (response?.headers != null) {
      resHeaders = {};
      response!.headers.forEach((key, values) {
        resHeaders![key] = values.join(', ');
      });
    }

    // Attempt to guess request/response sizes (approximate, since Dio doesn't give raw bytes easily)
    int? requestSize;
    if (options.data is String) {
      requestSize = (options.data as String).length;
    } else if (options.data is List<int>) {
      requestSize = (options.data as List<int>).length;
    }

    int? responseSize;
    if (response?.data is String) {
      responseSize = (response?.data as String).length;
    } else if (response?.data is List<int>) {
      responseSize = (response?.data as List<int>).length;
    }

    bool success = statusCode != null && statusCode >= 200 && statusCode < 400;
    if (error != null) {
      success = false;
    }

    String? errorCategory;
    if (error != null) {
      errorCategory = _mapDioErrorType(error.type);
    } else if (!success && statusCode != null) {
      if (statusCode >= 500) {
        errorCategory = 'server_error';
      } else if (statusCode >= 400) {
        errorCategory = 'client_error';
      }
    }

    observer.capture(
      method: method,
      url: url,
      duration: duration,
      success: success,
      statusCode: statusCode,
      requestSize: requestSize,
      responseSize: responseSize,
      errorCategory: errorCategory,
      requestHeaders: reqHeaders,
      responseHeaders: resHeaders,
      requestBody: _jsonBody(options.data),
      responseBody: _jsonBody(response?.data),
    );
  }

  static String _headerValue(Object? value) =>
      value is Iterable ? value.join(', ') : value.toString();

  /// [data] if it is a plain JSON value, otherwise a placeholder naming its
  /// type, so a body that can't be encoded doesn't get the event dropped.
  static Object? _jsonBody(Object? data) {
    if (data == null) return null;
    if (data is TypedData) return '<${data.lengthInBytes} bytes>';
    return _isJson(data) ? data : '<${data.runtimeType}>';
  }

  static bool _isJson(Object? value) => switch (value) {
        null || bool() || String() => true,
        num() => value.isFinite, // NaN and Infinity aren't valid JSON
        List<Object?>() => value.every(_isJson),
        Map<Object?, Object?>() =>
          value.entries.every((e) => e.key is String && _isJson(e.value)),
        _ => false,
      };

  String _mapDioErrorType(DioExceptionType type) {
    switch (type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'timeout';
      case DioExceptionType.badCertificate:
        return 'security';
      case DioExceptionType.badResponse:
        return 'server';
      case DioExceptionType.cancel:
        return 'cancelled';
      case DioExceptionType.connectionError:
        return 'connection';
      case DioExceptionType.unknown:
      default:
        return 'unknown';
    }
  }
}
