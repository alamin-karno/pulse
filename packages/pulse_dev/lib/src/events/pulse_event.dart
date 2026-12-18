import 'package:meta/meta.dart';

import '../context/pulse_context.dart';
import '../pipeline/event_processor.dart' show EventProcessor;
import '../utils/json_reader.dart';
import 'pulse_event_type.dart';

part 'error_event.dart';
part 'exception_event.dart';
part 'pulse_error_details.dart';
part 'breadcrumb_event.dart';
part 'custom_event.dart';
part 'network_event.dart';
part 'transaction_event.dart';

/// The current schema version embedded in every serialized event.
///
/// Increment this when the serialization format changes in a
/// backwards-incompatible way.
const String kPulseEventSchemaVersion = '1';

/// The current version of the Pulse SDK.
///
/// Embedded in every event for diagnostics and compatibility checking.
const String kPulseSdkVersion = '0.2.0';

/// Base class for all Pulse SDK events.
///
/// `PulseEvent` is `sealed` — all concrete implementations are defined within
/// `pulse_dev`. This guarantees:
///
/// - Exhaustive pattern matching in `switch` statements.
/// - Stable serialization contracts across all event types.
/// - No external code can introduce new subtypes that bypass the pipeline.
///
/// ## Event types
///
/// | Type | Class | Captured via |
/// |------|-------|--------------|
/// | `error` | [ErrorEvent] | `Pulse.captureError` |
/// | `exception` | [ExceptionEvent] | `Pulse.captureException` |
/// | `breadcrumb` | [BreadcrumbEvent] | `Pulse.addBreadcrumb` |
/// | `custom` | [CustomEvent] | `Pulse.track` |
/// | `network` | [NetworkEvent] | `PulseHttpClient`, `PulseDioInterceptor` |
/// | `transaction` | [TransactionEvent] | `Pulse.startTransaction` |
///
/// ## Serialization
///
/// Every event implements [toJson], which returns a JSON-compatible
/// `Map<String, dynamic>`. The schema is versioned via [schemaVersion]
/// for forward-compatibility.
///
/// [PulseEvent.fromJson] reads a map produced by [toJson] back into the
/// matching subtype, and [PulseEvent.tryFromJson] does the same without
/// throwing. A round trip keeps every field, except that durations keep
/// whole milliseconds and a stack trace comes back as
/// `StackTrace.fromString` of its original text.
///
/// ## Immutability
///
/// All events are `@immutable`. Fields are `final`. Events are write-once
/// value objects that flow through the [EventPipeline].
@immutable
sealed class PulseEvent {
  /// Unique identifier for this event (UUID v4).
  final String id;

  /// When the event was captured, in UTC.
  final DateTime timestamp;

  /// The category of this event.
  final PulseEventType type;

  /// The version of the Pulse SDK that captured this event.
  ///
  /// Defaults to [kPulseSdkVersion].
  final String sdkVersion;

  /// The version of the application, if configured via [PulseConfig.release].
  final String? appVersion;

  /// The deployment environment (e.g., `'production'`, `'staging'`).
  final String environment;

  /// The platform on which this event was captured.
  ///
  /// See [PulsePlatform] for standard values.
  final String platform;

  /// Device and application context at the time of capture.
  final PulseContext context;

  /// Serialization schema version for forward-compatibility.
  ///
  /// Always [kPulseEventSchemaVersion] for events created by this SDK version.
  final String schemaVersion;

  /// Creates a [PulseEvent].
  const PulseEvent({
    required this.id,
    required this.timestamp,
    required this.type,
    required this.sdkVersion,
    required this.appVersion,
    required this.environment,
    required this.platform,
    required this.context,
    this.schemaVersion = kPulseEventSchemaVersion,
  });

  /// Reads an event from the map produced by [toJson], returning the
  /// subtype named by its `type` field.
  ///
  /// [json] is usually the result of `jsonDecode`; any `Map` is accepted.
  /// Missing optional fields take their defaults, and an unknown
  /// [BreadcrumbLevel] or [PulseErrorSource] name (written by a newer SDK)
  /// falls back to `info` / `null`.
  ///
  /// Throws a [FormatException] if [json] is not a JSON object, the `type`
  /// is unknown, or a required field is missing or has the wrong type. Use
  /// [tryFromJson] where bad input should be skipped instead, such as
  /// events read back from storage.
  factory PulseEvent.fromJson(Map<String, dynamic> json) {
    final map = JsonReader.asMap(json, 'PulseEvent');
    final type =
        JsonReader(map, 'PulseEvent').optEnum('type', PulseEventType.values);
    return switch (type) {
      PulseEventType.error => ErrorEvent.fromJson(map),
      PulseEventType.exception => ExceptionEvent.fromJson(map),
      PulseEventType.breadcrumb => BreadcrumbEvent.fromJson(map),
      PulseEventType.custom => CustomEvent.fromJson(map),
      PulseEventType.network => NetworkEvent.fromJson(map),
      PulseEventType.transaction => TransactionEvent.fromJson(map),
      null => throw FormatException(
          'PulseEvent: unknown or missing "type"',
          map['type'],
        ),
    };
  }

  /// Like [fromJson], but returns `null` instead of throwing when [json]
  /// is not a valid serialized event.
  ///
  /// Accepts any value, so the result of `jsonDecode` can be passed
  /// directly. Never throws.
  static PulseEvent? tryFromJson(Object? json) {
    if (json is! Map) return null;
    try {
      return PulseEvent.fromJson(JsonReader.asMap(json, 'PulseEvent'));
    } on Object {
      return null;
    }
  }

  /// Serializes this event to a JSON-compatible map.
  ///
  /// The returned map contains all base fields plus type-specific fields.
  /// It can be passed directly to `jsonEncode`.
  Map<String, dynamic> toJson();

  /// Returns a copy of this event with [context] replaced.
  ///
  /// Used by sanitizers to redact scope data (tags, user) carried in the
  /// context without modifying the original event.
  PulseEvent copyWithContext(PulseContext context);

  /// Returns a map containing the fields common to all [PulseEvent] subtypes.
  ///
  /// Subclasses call this from their [toJson] implementation and merge in
  /// their own type-specific fields.
  @protected
  Map<String, dynamic> baseJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'type': type.name,
        'sdk_version': sdkVersion,
        if (appVersion != null) 'app_version': appVersion,
        'environment': environment,
        'platform': platform,
        'schema_version': schemaVersion,
        'context': context.toJson(),
      };
}

/// The fields common to every [PulseEvent], read from a serialized event.
///
/// Each subtype's `fromJson` reads these first, then its own fields.
final class _BaseFields {
  _BaseFields(this.reader, PulseEventType expected)
      : id = reader.string('id'),
        timestamp = reader.dateTime('timestamp'),
        sdkVersion = reader.string('sdk_version'),
        appVersion = reader.optString('app_version'),
        environment = reader.string('environment'),
        platform = reader.string('platform'),
        schemaVersion =
            reader.optString('schema_version') ?? kPulseEventSchemaVersion,
        context = PulseContext.fromJson(
          reader.optMap('context') ?? const <String, dynamic>{},
        ) {
    final type = reader.optEnum('type', PulseEventType.values);
    if (type != null && type != expected) {
      throw FormatException(
        '${reader.owner}: "type" is "${type.name}", expected '
        '"${expected.name}"',
      );
    }
  }

  /// Reads the base fields of a [expected] event from [json].
  factory _BaseFields.read(
    Map<String, dynamic> json,
    String owner,
    PulseEventType expected,
  ) =>
      _BaseFields(JsonReader(JsonReader.asMap(json, owner), owner), expected);

  final JsonReader reader;
  final String id;
  final DateTime timestamp;
  final String sdkVersion;
  final String? appVersion;
  final String environment;
  final String platform;
  final String schemaVersion;
  final PulseContext context;
}
