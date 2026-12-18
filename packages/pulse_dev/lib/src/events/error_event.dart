part of 'pulse_event.dart';

/// A [PulseEvent] representing a Dart [Error].
///
/// Dart [Error]s (e.g., `AssertionError`, `RangeError`, `StackOverflowError`)
/// indicate programming mistakes that typically should not be caught in
/// production. They are distinguished from [ExceptionEvent] to allow
/// downstream consumers to route and prioritize them differently.
///
/// Captured via `Pulse.captureError` or automatically when
/// [PulseConfig.captureUnhandledErrors] is `true`.
///
/// See also:
/// - [ExceptionEvent] — for [Exception]s and other thrown objects.
@immutable
final class ErrorEvent extends PulseEvent {
  /// The runtime type name of the error (e.g., `'AssertionError'`).
  final String errorType;

  /// A human-readable description of the error.
  final String message;

  /// The stack trace at the point the error was captured.
  ///
  /// May be `null` if a stack trace was not available at capture time.
  final StackTrace? stackTrace;

  /// Breadcrumbs recorded before this error was captured.
  ///
  /// Contains the most recent breadcrumbs up to [PulseConfig.maxBreadcrumbs].
  final List<BreadcrumbEvent> breadcrumbs;

  /// Optional detail set by automatic integrations (for Flutter framework
  /// errors: library, context, culprit widget and its location).
  final PulseErrorDetails? details;

  /// The key that groups this event with others caused by the same problem.
  ///
  /// The pipeline fills it in after sanitization when it is `null`, using
  /// `PulseFingerprint.compute`: the type plus the first stack frame from app
  /// code, the culprit widget's location, or the message's first line.
  ///
  /// To group differently, set it before the pipeline runs, either with the
  /// `fingerprint` argument of `Pulse.captureException` and
  /// `Pulse.captureError` or from an [EventProcessor] with
  /// [copyWithFingerprint]. A value set that way is kept as given, apart from
  /// sanitization.
  final String? fingerprint;

  /// Creates an [ErrorEvent].
  const ErrorEvent({
    required super.id,
    required super.timestamp,
    required super.sdkVersion,
    required super.appVersion,
    required super.environment,
    required super.platform,
    required super.context,
    required this.errorType,
    required this.message,
    required this.breadcrumbs,
    this.stackTrace,
    this.details,
    this.fingerprint,
    super.schemaVersion,
  }) : super(type: PulseEventType.error);

  /// Reads a [ErrorEvent] from the map produced by [toJson].
  ///
  /// Throws a [FormatException] if a required field is missing or has the
  /// wrong type. See [PulseEvent.fromJson].
  factory ErrorEvent.fromJson(Map<String, dynamic> json) {
    final b = _BaseFields.read(json, 'ErrorEvent', PulseEventType.error);
    final r = b.reader;
    return ErrorEvent(
      id: b.id,
      timestamp: b.timestamp,
      sdkVersion: b.sdkVersion,
      appVersion: b.appVersion,
      environment: b.environment,
      platform: b.platform,
      context: b.context,
      schemaVersion: b.schemaVersion,
      errorType: r.string('error_type'),
      message: r.string('message'),
      stackTrace: r.optStackTrace('stack_trace'),
      breadcrumbs: r.list('breadcrumbs', BreadcrumbEvent.fromJson),
      details: _readDetails(r),
      fingerprint: r.optString('fingerprint'),
    );
  }

  @override
  ErrorEvent copyWithContext(PulseContext context) => ErrorEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        errorType: errorType,
        message: message,
        breadcrumbs: breadcrumbs,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  /// Returns a copy of this event with [breadcrumbs] replaced.
  ///
  /// Used by sanitizers to redact the attached breadcrumb trail.
  ErrorEvent copyWithBreadcrumbs(List<BreadcrumbEvent> breadcrumbs) =>
      ErrorEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        errorType: errorType,
        message: message,
        breadcrumbs: breadcrumbs,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  @override
  Map<String, dynamic> toJson() => {
        ...baseJson(),
        'error_type': errorType,
        'message': message,
        if (stackTrace != null) 'stack_trace': stackTrace.toString(),
        'breadcrumbs': breadcrumbs.map((b) => b.toJson()).toList(),
        if (details != null) 'details': details!.toJson(),
        if (fingerprint != null) 'fingerprint': fingerprint,
      };

  /// Returns a copy of this event with [details] replaced.
  ///
  /// Used by sanitizers to redact free text in the details.
  ErrorEvent copyWithDetails(PulseErrorDetails? details) => ErrorEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        errorType: errorType,
        message: message,
        breadcrumbs: breadcrumbs,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  /// Returns a copy of this event with [fingerprint] replaced.
  ///
  /// Use it from an [EventProcessor] to choose how this event is grouped.
  /// Passing `null` lets the pipeline compute the default again.
  ErrorEvent copyWithFingerprint(String? fingerprint) => ErrorEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        errorType: errorType,
        message: message,
        breadcrumbs: breadcrumbs,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ErrorEvent &&
          id == other.id &&
          errorType == other.errorType &&
          message == other.message;

  @override
  int get hashCode => Object.hash(id, errorType, message);

  @override
  String toString() =>
      'ErrorEvent(id: $id, type: $errorType, message: $message)';
}
