import 'dart:convert';

import 'package:pulse_dev/pulse_dev.dart';

/// Builds a `curl` command that reproduces [event]'s request.
///
/// Uses only what Pulse captured, after sanitization: headers and body are
/// included only when `PulseNetworkConfig.captureHeaders` /
/// `captureBody` were enabled, and redacted values stay redacted. All
/// arguments are single-quoted for POSIX shells.
String buildCurlCommand(NetworkEvent event) {
  final method = event.method.toUpperCase();
  final body = _bodyString(event.requestBody);
  final parts = <String>['curl'];

  if (method != 'GET' || body != null) {
    parts.add('-X $method');
  }
  parts.add(_quote(event.url));

  final headers = event.requestHeaders;
  if (headers != null) {
    final keys = headers.keys.toList()..sort();
    for (final key in keys) {
      parts.add('-H ${_quote('$key: ${headers[key]}')}');
    }
  }

  if (body != null) {
    parts.add('--data-raw ${_quote(body)}');
  }

  return parts.join(' \\\n  ');
}

String? _bodyString(Object? body) {
  if (body == null) return null;
  if (body is String) return body.isEmpty ? null : body;
  if (body is Map || body is List) {
    try {
      return jsonEncode(body);
    } catch (_) {
      return body.toString();
    }
  }
  return body.toString();
}

/// Single-quotes [value] for a POSIX shell (`'` becomes `'\''`).
String _quote(String value) => "'${value.replaceAll("'", r"'\''")}'";
