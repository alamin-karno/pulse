import 'package:pulse_dev/pulse_dev.dart';

import '../../integrations/flutter_error_integration.dart';

/// Errors and exceptions that share a fingerprint, newest first.
///
/// Grouping is local to the inspector on this device. It is not the
/// server-side issue grouping planned for the cloud backend.
final class ErrorGroup {
  /// Creates a group from [events], which must be newest first.
  ErrorGroup(this.fingerprint, List<PulseEvent> events)
      : events = List.unmodifiable(events);

  /// The key shared by every event in the group.
  final String fingerprint;

  /// The events in the group, newest first.
  final List<PulseEvent> events;

  /// The newest event.
  PulseEvent get latest => events.first;

  /// How many times the error happened.
  int get count => events.length;

  /// The exception or error type of the group.
  String get type => errorType(latest);

  /// The newest event's message.
  String get message => switch (latest) {
        ExceptionEvent(:final message) => message,
        ErrorEvent(:final message) => message,
        _ => '',
      };

  /// The newest event's details, if any.
  PulseErrorDetails? get details => errorDetails(latest);

  /// The first frame from app code in the newest stack trace, if any.
  String? get topUserFrame => topUserFrameOf(_stackOf(latest));
}

/// Groups [events] (errors and exceptions) by [errorFingerprint].
///
/// Groups are ordered by their newest occurrence, newest first.
List<ErrorGroup> groupErrors(Iterable<PulseEvent> events) {
  final sorted = events
      .where((e) => e is ErrorEvent || e is ExceptionEvent)
      .toList()
    ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  final groups = <String, List<PulseEvent>>{}; // insertion-ordered
  for (final event in sorted) {
    groups.putIfAbsent(errorFingerprint(event), () => []).add(event);
  }
  return [
    for (final entry in groups.entries) ErrorGroup(entry.key, entry.value),
  ];
}

/// The grouping key for an error: its type plus where it happened.
///
/// "Where" is the first stack frame from app code; failing that, the culprit
/// widget's location; failing that, the message.
String errorFingerprint(PulseEvent event) {
  final where = topUserFrameOf(_stackOf(event)) ??
      errorDetails(event)?.location ??
      switch (event) {
        ExceptionEvent(:final message) => message,
        ErrorEvent(:final message) => message,
        _ => '',
      };
  return '${errorType(event)}|$where';
}

/// The exception or error type name of [event].
String errorType(PulseEvent event) => switch (event) {
      ExceptionEvent(:final exceptionType) => exceptionType,
      ErrorEvent(:final errorType) => errorType,
      _ => event.type.name,
    };

/// The [PulseErrorDetails] of [event], if any.
PulseErrorDetails? errorDetails(PulseEvent event) => switch (event) {
      ExceptionEvent(:final details) => details,
      ErrorEvent(:final details) => details,
      _ => null,
    };

String? _stackOf(PulseEvent event) => switch (event) {
      ExceptionEvent(:final stackTrace) => stackTrace?.toString(),
      ErrorEvent(:final stackTrace) => stackTrace?.toString(),
      _ => null,
    };

const _frameworkPrefixes = [
  'dart:',
  'package:flutter/',
  'package:flutter_test/',
  'package:pulse_dev/',
  'package:pulse_dev_flutter/',
  'package:stack_trace/',
  'package:test_api/',
  'package:matcher/',
];

// VM: "#0      Foo.bar (package:app/foo.dart:12:5)"
final _vmFrame = RegExp(r'^#\d+\s+(.+?) \((\S+?):(\d+)(?::\d+)?\)$');
// Web / package:stack_trace: "package:app/foo.dart 12:5  Foo.bar"
final _webFrame = RegExp(r'^(\S+) (\d+)(?::\d+)?\s+(.+)$');

/// The first frame in [stackTrace] that is not from Dart, Flutter or Pulse,
/// as `member (location:line)`, or `null` if there is none.
String? topUserFrameOf(String? stackTrace) {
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
    return '$member (${FlutterErrorIntegration.relativeLocation(uri)}:$lineNo)';
  }
  return null;
}
