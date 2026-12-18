part of 'pulse_event.dart';

/// Where an [ErrorEvent] or [ExceptionEvent] was captured automatically.
enum PulseErrorSource {
  /// Reported by the Flutter framework through `FlutterError.onError`.
  flutter,

  /// An unhandled error that reached the `runZonedGuarded` zone boundary.
  zone,
}

/// Extra, optional detail about how and where an error happened.
///
/// Set by automatic integrations: `pulse_dev_flutter` fills it from
/// `FlutterErrorDetails` for framework errors, and sets [source] for errors
/// caught at the zone boundary. Errors captured manually through
/// `Pulse.captureException` / `Pulse.captureError` have no details.
///
/// Every field is optional and serialized only when set. [context] and
/// [widget] can contain app text (a widget's `toString`), so the sanitizer
/// runs `PulseSanitizationConfig.stringRedactionPatterns` over them.
@immutable
final class PulseErrorDetails {
  /// Creates a [PulseErrorDetails].
  const PulseErrorDetails({
    this.source,
    this.library,
    this.context,
    this.widget,
    this.location,
    this.silent = false,
  });

  /// How the error was captured, if automatically.
  final PulseErrorSource? source;

  /// The library that reported the error, e.g. `'widgets library'`.
  final String? library;

  /// What the framework was doing, e.g. `'building CartPage(dirty)'`.
  final String? context;

  /// The widget that caused the error, e.g. `'CartPage'`.
  final String? widget;

  /// Where that widget was created, relative to the project, e.g.
  /// `'lib/cart_page.dart:42:7'`. Only available in debug builds, where
  /// Flutter tracks widget creation locations.
  final String? location;

  /// Whether the framework marked the error as silent (expected to be
  /// noisy and usually harmless, such as some image loading errors).
  final bool silent;

  /// Reads details from the map produced by [toJson].
  ///
  /// An unknown `source` (written by a newer SDK) reads as `null`. Throws a
  /// [FormatException] if a field has the wrong type.
  factory PulseErrorDetails.fromJson(Map<String, dynamic> json) {
    final r = JsonReader(
      JsonReader.asMap(json, 'PulseErrorDetails'),
      'PulseErrorDetails',
    );
    return PulseErrorDetails(
      source: r.optEnum('source', PulseErrorSource.values),
      library: r.optString('library'),
      context: r.optString('context'),
      widget: r.optString('widget'),
      location: r.optString('location'),
      silent: r.optBoolean('silent', fallback: false),
    );
  }

  /// Returns a copy with [context] and [widget] replaced; used by
  /// sanitizers.
  PulseErrorDetails copyWithText({String? context, String? widget}) =>
      PulseErrorDetails(
        source: source,
        library: library,
        context: context,
        widget: widget,
        location: location,
        silent: silent,
      );

  /// Serializes to JSON, omitting unset fields.
  Map<String, dynamic> toJson() => {
        if (source != null) 'source': source!.name,
        if (library != null) 'library': library,
        if (context != null) 'context': context,
        if (widget != null) 'widget': widget,
        if (location != null) 'location': location,
        if (silent) 'silent': true,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PulseErrorDetails &&
          source == other.source &&
          library == other.library &&
          context == other.context &&
          widget == other.widget &&
          location == other.location &&
          silent == other.silent;

  @override
  int get hashCode =>
      Object.hash(source, library, context, widget, location, silent);

  @override
  String toString() => 'PulseErrorDetails(${toJson()})';
}

/// Reads the optional `details` object of a serialized error or exception.
PulseErrorDetails? _readDetails(JsonReader reader) {
  final details = reader.optMap('details');
  return details == null ? null : PulseErrorDetails.fromJson(details);
}
