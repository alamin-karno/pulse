import 'dart:convert';

import 'package:meta/meta.dart';

import '../context/pulse_context.dart';
import '../context/pulse_user.dart';
import '../events/pulse_event.dart';
import 'pulse_sanitization_config.dart';
import 'pulse_sanitizer.dart';

/// The default [PulseSanitizer] implementation.
///
/// Redacts values in structured event payloads whose keys match known sensitive
/// patterns. Redacted values are replaced with `'[REDACTED]'`. Matching is
/// **case-insensitive** and uses **substring matching** to catch variations
/// such as `auth_token`, `password_hash`, or `my_api_key`.
///
/// Redaction is applied **recursively** to nested [Map] values.
///
/// ## Redacted key patterns
///
/// The following substrings trigger redaction when found in a key name:
///
/// `password` · `passwd` · `pwd` · `secret` · `token` · `authorization` ·
/// `auth` · `api_key` · `apikey` · `private_key` · `private` · `credit_card` ·
/// `card_number` · `card_no` · `cardnumber` · `cvv` · `cvc` · `ssn` ·
/// `social_security` · `pin`
///
/// ## What is sanitized
///
/// Only structured map payloads are sanitized:
/// - [CustomEvent.properties]
/// - [BreadcrumbEvent.data], and [BreadcrumbEvent.message] through
///   [PulseSanitizationConfig.stringRedactionPatterns] only (messages such as
///   `Pulse.log` output are free text, so key-based redaction can't apply)
/// - [PulseContext.tags] and [PulseUser.data] on every event's context
/// - the breadcrumbs attached to [ErrorEvent]s and [ExceptionEvent]s
///   (each sanitized as a [BreadcrumbEvent])
/// - [PulseErrorDetails.context] and [PulseErrorDetails.widget] on errors and
///   exceptions, through [PulseSanitizationConfig.stringRedactionPatterns]
/// - a fingerprint set on an error or exception before the pipeline ran,
///   through the same patterns
/// - [NetworkEvent] headers and bodies (see below)
/// - [TransactionEvent.name] and each [PulseSpan.name], through
///   [PulseSanitizationConfig.stringRedactionPatterns]
///
/// Free-text fields (error messages, stack traces) are **not** modified by
/// this sanitizer. Avoid putting sensitive data in error messages.
///
/// ## Network events
///
/// - **Headers**: a header is redacted when its name is in
///   [PulseSanitizationConfig.redactedHeaders] (case-insensitive), or when it
///   matches a sensitive key pattern (for example `X-Auth-Token`).
/// - **Bodies**: [Map] and [List] bodies are sanitized like any other
///   structured payload. A [String] body that holds JSON is decoded, sanitized
///   and re-encoded; a form-encoded string (`a=1&password=x`) has the values
///   of sensitive keys redacted. Other strings only go through
///   [PulseSanitizationConfig.stringRedactionPatterns]. Any other body type
///   (for example bytes) is kept as captured.
/// - The URL is not changed here: `PulseNetworkObserver` already redacts the
///   query parameters listed in `PulseNetworkConfig.redactQueryParameters`.
///
/// ## Custom sanitization
///
/// [DefaultSanitizer] is `final`. To extend it, wrap it and apply your own
/// redaction to its result:
///
/// ```dart
/// final class MySanitizer implements PulseSanitizer {
///   const MySanitizer({this.base = const DefaultSanitizer()});
///
///   final DefaultSanitizer base;
///
///   @override
///   PulseEvent sanitize(PulseEvent event) {
///     final sanitized = base.sanitize(event);
///     // Apply additional custom redaction to `sanitized`.
///     return sanitized;
///   }
/// }
/// ```
@immutable
final class DefaultSanitizer implements PulseSanitizer {
  /// The placeholder substituted for redacted values.
  static const String redactedValue = '[REDACTED]';

  static const List<String> _sensitivePatterns = [
    'password',
    'passwd',
    'pwd',
    'secret',
    'token',
    'authorization',
    'auth',
    'api_key',
    'apikey',
    'private_key',
    'private',
    'credit_card',
    'card_number',
    'card_no',
    'cardnumber',
    'cvv',
    'cvc',
    'ssn',
    'social_security',
    'pin',
  ];

  /// The configuration providing additional redaction rules.
  final PulseSanitizationConfig config;

  /// Creates a [DefaultSanitizer].
  const DefaultSanitizer({this.config = const PulseSanitizationConfig()});

  @override
  PulseEvent sanitize(PulseEvent event) {
    final sanitized = switch (event) {
      CustomEvent() => event.copyWithSanitizedProperties(
          _sanitizeMap(event.properties),
        ),
      BreadcrumbEvent() => _sanitizeBreadcrumb(event),
      ErrorEvent() => _sanitizeFingerprint(
          _sanitizeErrorDetails(
            event.breadcrumbs.isEmpty
                ? event
                : event.copyWithBreadcrumbs(
                    _sanitizeBreadcrumbs(event.breadcrumbs),
                  ),
          ),
        ),
      ExceptionEvent() => _sanitizeFingerprint(
          _sanitizeErrorDetails(
            event.breadcrumbs.isEmpty
                ? event
                : event.copyWithBreadcrumbs(
                    _sanitizeBreadcrumbs(event.breadcrumbs),
                  ),
          ),
        ),
      NetworkEvent() => _sanitizeNetwork(event),
      TransactionEvent() => _sanitizeTransaction(event),
    };
    return _sanitizeScope(sanitized);
  }

  /// Runs the string patterns over the free text in error details.
  PulseEvent _sanitizeErrorDetails(PulseEvent event) {
    final details = switch (event) {
      ErrorEvent(:final details) => details,
      ExceptionEvent(:final details) => details,
      _ => null,
    };
    if (details == null) return event;
    final context = details.context;
    final widget = details.widget;
    final sanitizedContext = context == null ? null : _sanitizeString(context);
    final sanitizedWidget = widget == null ? null : _sanitizeString(widget);
    if (sanitizedContext == context && sanitizedWidget == widget) return event;
    final sanitized = details.copyWithText(
      context: sanitizedContext,
      widget: sanitizedWidget,
    );
    return switch (event) {
      ErrorEvent() => event.copyWithDetails(sanitized),
      ExceptionEvent() => event.copyWithDetails(sanitized),
      _ => event,
    };
  }

  /// Runs the string patterns over a fingerprint set before the pipeline.
  PulseEvent _sanitizeFingerprint(PulseEvent event) {
    final fingerprint = switch (event) {
      ErrorEvent(:final fingerprint) => fingerprint,
      ExceptionEvent(:final fingerprint) => fingerprint,
      _ => null,
    };
    if (fingerprint == null) return event;
    final sanitized = _sanitizeString(fingerprint);
    if (sanitized == fingerprint) return event;
    return switch (event) {
      ErrorEvent() => event.copyWithFingerprint(sanitized),
      ExceptionEvent() => event.copyWithFingerprint(sanitized),
      _ => event,
    };
  }

  /// Runs the string patterns over transaction and span names, which can
  /// carry ids or paths.
  TransactionEvent _sanitizeTransaction(TransactionEvent event) {
    if (config.stringRedactionPatterns.isEmpty) return event;
    final name = _sanitizeString(event.name);
    var changed = name != event.name;
    final spans = <PulseSpan>[];
    for (final span in event.spans) {
      final spanName = _sanitizeString(span.name);
      if (spanName == span.name) {
        spans.add(span);
        continue;
      }
      changed = true;
      spans.add(
        PulseSpan(
          name: spanName,
          startTime: span.startTime,
          endTime: span.endTime,
          duration: span.duration,
          status: span.status,
        ),
      );
    }
    if (!changed) return event;
    return TransactionEvent(
      id: event.id,
      timestamp: event.timestamp,
      sdkVersion: event.sdkVersion,
      appVersion: event.appVersion,
      environment: event.environment,
      platform: event.platform,
      context: event.context,
      name: name,
      duration: event.duration,
      schemaVersion: event.schemaVersion,
      status: event.status,
      spans: spans,
    );
  }

  BreadcrumbEvent _sanitizeBreadcrumb(BreadcrumbEvent event) {
    final data = event.data;
    final message = _sanitizeString(event.message);
    if (data == null && message == event.message) return event;
    return event.copyWithSanitizedData(
      data == null ? null : _sanitizeMap(data),
      sanitizedMessage: message,
    );
  }

  List<BreadcrumbEvent> _sanitizeBreadcrumbs(List<BreadcrumbEvent> crumbs) =>
      List.unmodifiable([
        for (final crumb in crumbs) sanitize(crumb) as BreadcrumbEvent,
      ]);

  NetworkEvent _sanitizeNetwork(NetworkEvent event) {
    if (event.requestHeaders == null &&
        event.responseHeaders == null &&
        event.requestBody == null &&
        event.responseBody == null) {
      return event;
    }
    final requestHeaders = event.requestHeaders;
    final responseHeaders = event.responseHeaders;
    return event.copyWithSanitizedPayload(
      requestHeaders:
          requestHeaders == null ? null : sanitizeHeaders(requestHeaders),
      responseHeaders:
          responseHeaders == null ? null : sanitizeHeaders(responseHeaders),
      requestBody: _sanitizeBody(event.requestBody),
      responseBody: _sanitizeBody(event.responseBody),
    );
  }

  /// Sanitizes a captured HTTP body.
  Object? _sanitizeBody(Object? body) {
    if (body is String) return _sanitizeBodyString(body);
    return _sanitizeValue(body);
  }

  /// Matches `key=value(&key=value)*` with no whitespace.
  static final RegExp _formEncoded =
      RegExp(r'^[^=&\s]+=[^&\s]*(?:&[^=&\s]+=[^&\s]*)*$');

  String _sanitizeBodyString(String body) {
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException {
        return _sanitizeString(body);
      }
      final sanitized = _sanitizeValue(decoded);
      final reencoded = jsonEncode(sanitized);
      // Keep the original formatting when nothing was redacted.
      return reencoded == jsonEncode(decoded) ? body : reencoded;
    }
    if (_formEncoded.hasMatch(body)) {
      return _sanitizeFormBody(body);
    }
    return _sanitizeString(body);
  }

  /// Redacts the values of sensitive keys in a form-encoded body, keeping
  /// every other pair byte-for-byte.
  String _sanitizeFormBody(String body) {
    return body.split('&').map((pair) {
      final separator = pair.indexOf('=');
      final rawKey = pair.substring(0, separator);
      final rawValue = pair.substring(separator + 1);
      final key = _decodeFormComponent(rawKey);
      final value = _decodeFormComponent(rawValue);
      final sanitized = _sanitizeEntry(key, value);
      if (sanitized == value) return pair;
      final replacement = sanitized?.toString() ?? '';
      return replacement == config.redactedValue
          ? '$rawKey=$replacement'
          : '$rawKey=${Uri.encodeQueryComponent(replacement)}';
    }).join('&');
  }

  static String _decodeFormComponent(String component) {
    try {
      return Uri.decodeQueryComponent(component);
    } on Object {
      return component;
    }
  }

  /// Redacts the application-set scope (tags, user data) in the context.
  PulseEvent _sanitizeScope(PulseEvent event) {
    final context = event.context;
    final user = context.user;
    if (context.tags.isEmpty && (user == null || user.data.isEmpty)) {
      return event;
    }
    return event.copyWithContext(
      context.copyWithScope(
        tags: {
          for (final entry in context.tags.entries)
            entry.key: _sanitizeEntry(entry.key, entry.value).toString(),
        },
        user: user == null || user.data.isEmpty
            ? user
            : user.copyWithData(_sanitizeMap(user.data)),
        route: context.route,
      ),
    );
  }

  /// Recursively sanitizes a map, replacing sensitive values with
  /// [config.redactedValue].
  Map<String, dynamic> _sanitizeMap(Map<String, dynamic> map) {
    return {
      for (final entry in map.entries)
        entry.key: _sanitizeEntry(entry.key, entry.value),
    };
  }

  /// Sanitizes a list by iterating over all items recursively.
  List<dynamic> _sanitizeList(List<dynamic> list) {
    return [
      for (final item in list) _sanitizeValue(item),
    ];
  }

  /// Sanitizes a string using the regex patterns defined in the config.
  String _sanitizeString(String value) {
    if (config.stringRedactionPatterns.isEmpty) return value;
    var sanitized = value;
    for (final pattern in config.stringRedactionPatterns) {
      sanitized = sanitized.replaceAll(pattern, config.redactedValue);
    }
    return sanitized;
  }

  /// Applies custom callbacks and default sanitization logic to a key-value pair.
  Object? _sanitizeEntry(String key, Object? value) {
    for (final callback in config.customCallbacks) {
      final customResult = callback(key, value);
      if (customResult != null) {
        return customResult;
      }
    }

    if (_isSensitiveKey(key)) {
      return config.redactedValue;
    }

    return _sanitizeValue(value);
  }

  Object? _sanitizeValue(Object? value) {
    if (value is Map<String, dynamic>) {
      return _sanitizeMap(value);
    }
    if (value is Map) {
      // e.g. a decoded network body typed Map<dynamic, dynamic>.
      return _sanitizeMap({
        for (final entry in value.entries) '${entry.key}': entry.value,
      });
    }
    if (value is List) {
      return _sanitizeList(value);
    }
    if (value is String) {
      return _sanitizeString(value);
    }
    return value;
  }

  bool _isSensitiveKey(String key) {
    final lower = key.toLowerCase();
    if (_sensitivePatterns.any(lower.contains)) {
      return true;
    }
    return config.additionalRedactedKeys.any(
      (k) => lower.contains(k.toLowerCase()),
    );
  }

  /// Returns a copy of [headers] with sensitive values redacted.
  ///
  /// A header is redacted when its name is in
  /// [PulseSanitizationConfig.redactedHeaders] (case-insensitive) or matches
  /// a sensitive key pattern. Custom callbacks and string redaction patterns
  /// apply as for any other payload. Header names are kept as given.
  ///
  /// Called by [sanitize] for [NetworkEvent] headers; also usable on its own.
  Map<String, String> sanitizeHeaders(Map<String, String> headers) {
    return {
      for (final entry in headers.entries)
        entry.key: _sanitizeHeader(entry.key, entry.value),
    };
  }

  String _sanitizeHeader(String name, String value) {
    final lower = name.toLowerCase();
    if (config.redactedHeaders.any((h) => h.toLowerCase() == lower)) {
      return config.redactedValue;
    }
    return _sanitizeEntry(name, value)?.toString() ?? '';
  }
}
