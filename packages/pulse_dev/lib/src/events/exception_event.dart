part of 'pulse_event.dart';

/// A [PulseEvent] representing a caught or uncaught [Exception] or thrown
/// [Object].
///
/// In Dart, [Exception]s represent expected failure modes that applications
/// may catch and handle. They are distinguished from [ErrorEvent] (which
/// represents programming mistakes) to allow different routing and
/// prioritization downstream.
///
/// This event type also handles arbitrary thrown objects that are neither
/// [Error] nor [Exception] — any `throw` expression is captured as an
/// [ExceptionEvent].
///
/// Captured via `Pulse.captureException` or automatically when
/// [PulseConfig.captureUnhandledErrors] or [PulseConfig.captureFlutterErrors]
/// is `true`.
///
/// See also:
/// - [ErrorEvent] — for Dart [Error]s.
@immutable
final class ExceptionEvent extends PulseEvent {
  /// The runtime type name of the exception (e.g., `'FormatException'`).
  final String exceptionType;

  /// A human-readable description of the exception.
  final String message;

  /// The stack trace at the point the exception was captured.
  ///
  /// May be `null` if a stack trace was not available.
  final StackTrace? stackTrace;

  /// Breadcrumbs recorded before this exception was captured.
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

  /// Whether this exception was explicitly caught by application code.
  ///
  /// `true` if captured via `Pulse.captureException` (handled).
  /// `false` if captured via an unhandled error integration.
  final bool handled;

  /// Creates an [ExceptionEvent].
  const ExceptionEvent({
    required super.id,
    required super.timestamp,
    required super.sdkVersion,
    required super.appVersion,
    required super.environment,
    required super.platform,
    required super.context,
    required this.exceptionType,
    required this.message,
    required this.breadcrumbs,
    required this.handled,
    this.stackTrace,
    this.details,
    this.fingerprint,
    super.schemaVersion,
  }) : super(type: PulseEventType.exception);

  /// Reads a [ExceptionEvent] from the map produced by [toJson].
  ///
  /// Throws a [FormatException] if a required field is missing or has the
  /// wrong type. See [PulseEvent.fromJson].
  factory ExceptionEvent.fromJson(Map<String, dynamic> json) {
    final b =
        _BaseFields.read(json, 'ExceptionEvent', PulseEventType.exception);
    final r = b.reader;
    return ExceptionEvent(
      id: b.id,
      timestamp: b.timestamp,
      sdkVersion: b.sdkVersion,
      appVersion: b.appVersion,
      environment: b.environment,
      platform: b.platform,
      context: b.context,
      schemaVersion: b.schemaVersion,
      exceptionType: r.string('exception_type'),
      message: r.string('message'),
      handled: r.boolean('handled'),
      stackTrace: r.optStackTrace('stack_trace'),
      breadcrumbs: r.list('breadcrumbs', BreadcrumbEvent.fromJson),
      details: _readDetails(r),
      fingerprint: r.optString('fingerprint'),
    );
  }

  @override
  ExceptionEvent copyWithContext(PulseContext context) => ExceptionEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        exceptionType: exceptionType,
        message: message,
        breadcrumbs: breadcrumbs,
        handled: handled,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  /// Returns a copy of this event with [breadcrumbs] replaced.
  ///
  /// Used by sanitizers to redact the attached breadcrumb trail.
  ExceptionEvent copyWithBreadcrumbs(List<BreadcrumbEvent> breadcrumbs) =>
      ExceptionEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        exceptionType: exceptionType,
        message: message,
        breadcrumbs: breadcrumbs,
        handled: handled,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  @override
  Map<String, dynamic> toJson() => {
        ...baseJson(),
        'exception_type': exceptionType,
        'message': message,
        'handled': handled,
        if (stackTrace != null) 'stack_trace': stackTrace.toString(),
        'breadcrumbs': breadcrumbs.map((b) => b.toJson()).toList(),
        if (details != null) 'details': details!.toJson(),
        if (fingerprint != null) 'fingerprint': fingerprint,
      };

  /// Returns a copy of this event with [details] replaced.
  ///
  /// Used by sanitizers to redact free text in the details.
  ExceptionEvent copyWithDetails(PulseErrorDetails? details) => ExceptionEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        exceptionType: exceptionType,
        message: message,
        breadcrumbs: breadcrumbs,
        handled: handled,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  /// Returns a copy of this event with [fingerprint] replaced.
  ///
  /// Use it from an [EventProcessor] to choose how this event is grouped.
  /// Passing `null` lets the pipeline compute the default again.
  ExceptionEvent copyWithFingerprint(String? fingerprint) => ExceptionEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        exceptionType: exceptionType,
        message: message,
        breadcrumbs: breadcrumbs,
        handled: handled,
        stackTrace: stackTrace,
        details: details,
        fingerprint: fingerprint,
        schemaVersion: schemaVersion,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExceptionEvent &&
          id == other.id &&
          exceptionType == other.exceptionType &&
          message == other.message;

  @override
  int get hashCode => Object.hash(id, exceptionType, message);

  @override
  String toString() =>
      'ExceptionEvent(id: $id, type: $exceptionType, handled: $handled)';
}
