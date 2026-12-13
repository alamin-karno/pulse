import 'pulse_event.dart';

/// Computes the default grouping key for [ErrorEvent]s and
/// [ExceptionEvent]s.
///
/// The pipeline uses it to fill in [ErrorEvent.fingerprint] and
/// [ExceptionEvent.fingerprint] when no fingerprint was set. A transport or a
/// backend written in Dart can call it to group events from older SDK
/// versions that were sent without one.
///
/// The key is `type|where`, where `where` is the first choice available:
///
/// 1. the first stack frame from app code, as `member (location:line)`;
/// 2. the culprit widget's location from [PulseErrorDetails.location];
/// 3. the first line of the message, cut to [maxMessageLength] characters.
///
/// Frames from Dart, Flutter and Pulse are skipped. Column numbers are left
/// out, so a change elsewhere on the same line keeps the group. Absolute
/// `file:` paths are shortened to the part from `lib/` or `test/` onwards, so
/// a path that contains a user name does not end up in the key.
abstract final class PulseFingerprint {
  /// How much of the message the fallback key keeps.
  static const int maxMessageLength = 200;

  /// The default fingerprint of [event], or `null` if it is not an
  /// [ErrorEvent] or an [ExceptionEvent].
  ///
  /// Ignores any fingerprint already set on the event.
  static String? compute(PulseEvent event) {
    final (type, message, stackTrace, details) = switch (event) {
      ExceptionEvent(
        :final exceptionType,
        :final message,
        :final stackTrace,
        :final details,
      ) =>
        (exceptionType, message, stackTrace, details),
      ErrorEvent(
        :final errorType,
        :final message,
        :final stackTrace,
        :final details,
      ) =>
        (errorType, message, stackTrace, details),
      _ => (null, null, null, null),
    };
    if (type == null || message == null) return null;
    final where = topAppFrame(stackTrace?.toString()) ??
        details?.location ??
        _firstLine(message);
    return '$type|$where';
  }

  /// The first frame in [stackTrace] that is not from Dart, Flutter or Pulse,
  /// as `member (location:line)`, or `null` if there is none.
  ///
  /// Reads both the VM format (`#0  Foo.bar (package:app/foo.dart:12:5)`) and
  /// the web format (`package:app/foo.dart 12:5  Foo.bar`).
  static String? topAppFrame(String? stackTrace) {
    if (stackTrace == null) return null;
    for (final raw in stackTrace.split('\n')) {
      final line = raw.trim();
      String member;
      String uri;
      String lineNo;
      final vm = _vmFrame.firstMatch(line);
      if (vm != null) {
        member = vm.group(1)!;
        uri = vm.group(2)!;
        lineNo = vm.group(3)!;
      } else {
        final web = _webFrame.firstMatch(line);
        if (web == null) continue;
        uri = web.group(1)!;
        lineNo = web.group(2)!;
        member = web.group(3)!.trim();
      }
      if (_frameworkPrefixes.any(uri.startsWith)) continue;
      return '$member (${_relativeLocation(uri)}:$lineNo)';
    }
    return null;
  }

  static String _firstLine(String message) {
    final newline = message.indexOf('\n');
    final line = (newline < 0 ? message : message.substring(0, newline)).trim();
    return line.length <= maxMessageLength
        ? line
        : line.substring(0, maxMessageLength);
  }

  /// Shortens a `file:` URI to the part from `lib/` or `test/` onwards.
  /// `package:` and other URIs are kept.
  static String _relativeLocation(String uri) {
    if (!uri.startsWith('file:')) return uri;
    for (final marker in const ['/lib/', '/test/', '/integration_test/']) {
      final index = uri.lastIndexOf(marker);
      if (index >= 0) return uri.substring(index + 1);
    }
    final slash = uri.lastIndexOf('/');
    return slash >= 0 ? uri.substring(slash + 1) : uri;
  }

  static const _frameworkPrefixes = [
    'dart:',
    'package:flutter/',
    'package:flutter_test/',
    'package:pulse_dev/',
    'package:pulse_dev_flutter/',
    'package:pulse_http/',
    'package:pulse_dio/',
    'package:stack_trace/',
    'package:test_api/',
    'package:matcher/',
  ];

  // VM: "#0      Foo.bar (package:app/foo.dart:12:5)"
  static final _vmFrame = RegExp(r'^#\d+\s+(.+?) \((\S+?):(\d+)(?::\d+)?\)$');

  // Web / package:stack_trace: "package:app/foo.dart 12:5  Foo.bar"
  static final _webFrame = RegExp(r'^(\S+) (\d+)(?::\d+)?\s+(.+)$');
}
