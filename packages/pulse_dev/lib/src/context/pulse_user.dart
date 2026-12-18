import 'package:meta/meta.dart';

import '../utils/json_reader.dart';

/// Identifies the user of the application at the time an event was captured.
///
/// Pulse never collects user information on its own. A [PulseUser] is only
/// attached to events after the application explicitly sets one (for
/// example via `Pulse.setUser` in `pulse_dev_flutter`).
///
/// Prefer an opaque, stable [id] over personal data. Only set [email] or
/// [username] when your privacy policy allows sending them to your
/// configured transport. Values in [data] pass through the sanitizer like
/// any other structured payload.
@immutable
final class PulseUser {
  /// An opaque, stable identifier for the user (e.g. a database id).
  final String? id;

  /// The user's email address. Personal data — set only if permitted.
  final String? email;

  /// The user's display or login name. Personal data — set only if permitted.
  final String? username;

  /// Additional application-defined attributes (e.g. `{'plan': 'pro'}`).
  ///
  /// Values must be JSON-serializable. Keys matching sensitive patterns are
  /// redacted by the sanitizer.
  final Map<String, dynamic> data;

  /// Creates a [PulseUser]. At least one field should be set.
  const PulseUser({
    this.id,
    this.email,
    this.username,
    this.data = const {},
  });

  /// Reads a user from the map produced by [toJson].
  ///
  /// Throws a [FormatException] if [json] is not a JSON object or a field
  /// has the wrong type.
  factory PulseUser.fromJson(Map<String, dynamic> json) {
    final r = JsonReader(JsonReader.asMap(json, 'PulseUser'), 'PulseUser');
    return PulseUser(
      id: r.optString('id'),
      email: r.optString('email'),
      username: r.optString('username'),
      data: r.optMap('data') ?? const {},
    );
  }

  /// Returns a copy of this user with [data] replaced.
  ///
  /// Used by sanitizers to produce a redacted copy.
  PulseUser copyWithData(Map<String, dynamic> data) => PulseUser(
        id: id,
        email: email,
        username: username,
        data: data,
      );

  /// Serializes this user to a JSON-compatible map.
  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        if (email != null) 'email': email,
        if (username != null) 'username': username,
        if (data.isNotEmpty) 'data': data,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PulseUser &&
          id == other.id &&
          email == other.email &&
          username == other.username;

  @override
  int get hashCode => Object.hash(id, email, username);

  @override
  String toString() => 'PulseUser(id: $id)';
}
