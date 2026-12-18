part of 'pulse_event.dart';

/// Represents a single performance measurement span.
///
/// Spans are nested within a transaction to measure specific operations.
@immutable
class PulseSpan {
  /// The name of the operation being measured (e.g., 'db.query', 'ui.render').
  final String name;

  /// The start time of the span.
  final DateTime startTime;

  /// The end time of the span, if finished.
  final DateTime? endTime;

  /// The duration of the span, if finished.
  final Duration? duration;

  /// The status of the span (e.g., 'ok', 'error', 'cancelled').
  final String status;

  /// Creates a [PulseSpan].
  const PulseSpan({
    required this.name,
    required this.startTime,
    this.endTime,
    this.duration,
    this.status = 'ok',
  });

  /// Reads a span from the map produced by [toJson].
  ///
  /// Throws a [FormatException] if a required field is missing or has the
  /// wrong type.
  factory PulseSpan.fromJson(Map<String, dynamic> json) {
    final r = JsonReader(JsonReader.asMap(json, 'PulseSpan'), 'PulseSpan');
    return PulseSpan(
      name: r.string('name'),
      startTime: r.dateTime('start_timestamp'),
      endTime: r.optDateTime('end_timestamp'),
      duration: r.optMilliseconds('duration_ms'),
      status: r.optString('status') ?? 'ok',
    );
  }

  /// Serializes the span to JSON.
  Map<String, dynamic> toJson() => {
        'name': name,
        'start_timestamp': startTime.toIso8601String(),
        if (endTime != null) 'end_timestamp': endTime!.toIso8601String(),
        if (duration != null) 'duration_ms': duration!.inMilliseconds,
        'status': status,
      };
}

/// Represents a complete transaction consisting of multiple spans.
///
/// A transaction is a top-level performance event (e.g., a screen load).
@immutable
class TransactionEvent extends PulseEvent {
  /// The name of the transaction (e.g., 'load_dashboard').
  final String name;

  /// The overall duration of the transaction.
  final Duration duration;

  /// The status of the transaction (e.g., 'ok', 'error', 'cancelled').
  final String status;

  /// A list of spans that occurred within this transaction.
  final List<PulseSpan> spans;

  /// Creates a [TransactionEvent].
  const TransactionEvent({
    required super.id,
    required super.timestamp,
    required super.sdkVersion,
    required super.appVersion,
    required super.environment,
    required super.platform,
    required super.context,
    required this.name,
    required this.duration,
    super.schemaVersion,
    this.status = 'ok',
    this.spans = const [],
  }) : super(type: PulseEventType.transaction);

  /// Reads a [TransactionEvent] from the map produced by [toJson].
  ///
  /// Throws a [FormatException] if a required field is missing or has the
  /// wrong type. See [PulseEvent.fromJson].
  factory TransactionEvent.fromJson(Map<String, dynamic> json) {
    final b =
        _BaseFields.read(json, 'TransactionEvent', PulseEventType.transaction);
    final r = b.reader;
    return TransactionEvent(
      id: b.id,
      timestamp: b.timestamp,
      sdkVersion: b.sdkVersion,
      appVersion: b.appVersion,
      environment: b.environment,
      platform: b.platform,
      context: b.context,
      schemaVersion: b.schemaVersion,
      name: r.string('transaction'),
      duration: r.milliseconds('duration_ms'),
      status: r.optString('status') ?? 'ok',
      spans: r.list('spans', PulseSpan.fromJson),
    );
  }

  @override
  TransactionEvent copyWithContext(PulseContext context) => TransactionEvent(
        id: id,
        timestamp: timestamp,
        sdkVersion: sdkVersion,
        appVersion: appVersion,
        environment: environment,
        platform: platform,
        context: context,
        name: name,
        duration: duration,
        schemaVersion: schemaVersion,
        status: status,
        spans: spans,
      );

  @override
  Map<String, dynamic> toJson() {
    final json = baseJson();
    json.addAll({
      'transaction': name,
      'duration_ms': duration.inMilliseconds,
      'status': status,
      'spans': spans.map((s) => s.toJson()).toList(growable: false),
    });
    return json;
  }
}
