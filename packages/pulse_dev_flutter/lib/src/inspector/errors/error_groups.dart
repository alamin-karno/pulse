import 'package:pulse_dev/pulse_dev.dart';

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
  String? get topUserFrame => PulseFingerprint.topAppFrame(_stackOf(latest));
}

/// Groups [events] (errors and exceptions) by their fingerprint.
///
/// Uses the event's own fingerprint, which the pipeline fills in, and falls
/// back to [PulseFingerprint.compute] for an event that has none.
///
/// Groups are ordered by their newest occurrence, newest first.
List<ErrorGroup> groupErrors(Iterable<PulseEvent> events) {
  final sorted = events
      .where((e) => e is ErrorEvent || e is ExceptionEvent)
      .toList()
    ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  final groups = <String, List<PulseEvent>>{}; // insertion-ordered
  for (final event in sorted) {
    groups.putIfAbsent(fingerprintOf(event), () => []).add(event);
  }
  return [
    for (final entry in groups.entries) ErrorGroup(entry.key, entry.value),
  ];
}

/// The grouping key of [event]: its fingerprint, or the default one.
String fingerprintOf(PulseEvent event) =>
    switch (event) {
      ErrorEvent(:final fingerprint?) => fingerprint,
      ExceptionEvent(:final fingerprint?) => fingerprint,
      _ => null,
    } ??
    PulseFingerprint.compute(event) ??
    '';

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
