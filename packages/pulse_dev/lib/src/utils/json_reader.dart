/// Internal helpers for reading the JSON maps produced by the `toJson`
/// methods of Pulse models back into typed values.
///
/// Not exported. Every reader throws a [FormatException] naming the
/// offending key when a required value is missing or has the wrong type, so
/// `fromJson` factories fail with a clear message instead of a `TypeError`.
library;

/// Reads typed values out of a JSON map for the model named [owner].
final class JsonReader {
  /// Creates a reader over [json]; [owner] names the model in error messages.
  JsonReader(this.json, this.owner);

  /// The map being read.
  final Map<String, dynamic> json;

  /// The model name used in error messages, e.g. `'ErrorEvent'`.
  final String owner;

  /// Converts [value] to a `Map<String, dynamic>`, or throws.
  ///
  /// Accepts any `Map` (keys are converted with `toString`), so maps built
  /// in code as `Map<dynamic, dynamic>` are read like decoded JSON.
  static Map<String, dynamic> asMap(Object? value, String what) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return {for (final e in value.entries) e.key.toString(): e.value};
    }
    throw FormatException('$what: expected a JSON object', value);
  }

  FormatException _invalid(String key, String expected) => FormatException(
        '$owner: "$key" must be $expected',
        json[key],
      );

  /// A required string.
  String string(String key) {
    final value = json[key];
    if (value is String) return value;
    throw _invalid(key, 'a string');
  }

  /// An optional string; `null` when absent.
  String? optString(String key) {
    final value = json[key];
    if (value == null || value is String) return value as String?;
    throw _invalid(key, 'a string');
  }

  /// A required boolean.
  bool boolean(String key) {
    final value = json[key];
    if (value is bool) return value;
    throw _invalid(key, 'a boolean');
  }

  /// An optional boolean; [fallback] when absent.
  bool optBoolean(String key, {required bool fallback}) {
    final value = json[key];
    if (value == null) return fallback;
    if (value is bool) return value;
    throw _invalid(key, 'a boolean');
  }

  /// An optional integer; `null` when absent. Whole-number doubles are
  /// accepted, since some JSON encoders write `5` as `5.0`.
  int? optInt(String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is int) return value;
    if (value is double && value == value.truncateToDouble()) {
      return value.toInt();
    }
    throw _invalid(key, 'an integer');
  }

  /// A required integer.
  int integer(String key) => optInt(key) ?? (throw _invalid(key, 'an integer'));

  /// A required ISO-8601 timestamp.
  DateTime dateTime(String key) {
    final value = optDateTime(key);
    if (value != null) return value;
    throw _invalid(key, 'an ISO-8601 timestamp');
  }

  /// An optional ISO-8601 timestamp; `null` when absent.
  DateTime? optDateTime(String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw _invalid(key, 'an ISO-8601 timestamp');
  }

  /// A required duration stored in whole milliseconds.
  Duration milliseconds(String key) => Duration(milliseconds: integer(key));

  /// An optional duration stored in whole milliseconds.
  Duration? optMilliseconds(String key) {
    final ms = optInt(key);
    return ms == null ? null : Duration(milliseconds: ms);
  }

  /// An optional stack trace stored as its `toString()` text.
  StackTrace? optStackTrace(String key) {
    final text = optString(key);
    return text == null ? null : StackTrace.fromString(text);
  }

  /// An optional JSON object; `null` when absent.
  Map<String, dynamic>? optMap(String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! Map) throw _invalid(key, 'a JSON object');
    return Map<String, dynamic>.unmodifiable(asMap(value, '$owner.$key'));
  }

  /// An optional object of string values; `null` when absent.
  Map<String, String>? optStringMap(String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! Map) throw _invalid(key, 'a JSON object of strings');
    final result = <String, String>{};
    for (final entry in value.entries) {
      final v = entry.value;
      if (v is! String) throw _invalid(key, 'a JSON object of strings');
      result[entry.key.toString()] = v;
    }
    return Map.unmodifiable(result);
  }

  /// An optional list whose items are read with [read]; empty when absent.
  List<T> list<T>(String key, T Function(Map<String, dynamic>) read) {
    final value = json[key];
    if (value == null) return List<T>.unmodifiable(const []);
    if (value is! List) throw _invalid(key, 'a JSON array');
    return List<T>.unmodifiable([
      for (final item in value) read(asMap(item, '$owner.$key[]')),
    ]);
  }

  /// An optional enum value matched by `name`.
  ///
  /// Returns [fallback] when the key is absent or the name is not one of
  /// [values], so data written by a newer SDK with an added enum value
  /// still reads.
  T? optEnum<T extends Enum>(String key, List<T> values, {T? fallback}) {
    final value = json[key];
    if (value == null) return fallback;
    if (value is! String) throw _invalid(key, 'a string');
    for (final v in values) {
      if (v.name == value) return v;
    }
    return fallback;
  }
}
