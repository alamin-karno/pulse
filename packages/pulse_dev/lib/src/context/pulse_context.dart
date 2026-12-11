import 'package:meta/meta.dart';

import '../utils/json_reader.dart';
import 'pulse_user.dart';

/// An immutable snapshot of device and application metadata at the time
/// an event was captured.
///
/// [PulseContext] is a pure data class defined in `pulse_dev`. It is
/// populated by `pulse_dev_flutter`'s `FlutterContextCollector` for Flutter
/// applications, and may be constructed manually for pure Dart usage.
///
/// Use [PulseContext.empty] when no context is available.
@immutable
final class PulseContext {
  /// The device model identifier (e.g., `'iPhone 15'`, `'Pixel 8'`).
  final String? deviceModel;

  /// The device manufacturer (e.g., `'Apple'`, `'Google'`).
  final String? deviceManufacturer;

  /// The operating system name (e.g., `'iOS'`, `'Android'`, `'web'`).
  final String? osName;

  /// The operating system version string (e.g., `'17.0'`, `'14'`).
  final String? osVersion;

  /// The application bundle or package identifier.
  final String? appId;

  /// The human-readable application name.
  final String? appName;

  /// The application version string (e.g., `'1.2.3'`).
  final String? appVersion;

  /// The device locale (e.g., `'en_US'`, `'fr_FR'`).
  final String? locale;

  /// Additional platform-specific or application-specific metadata.
  ///
  /// Keys should be lowercase with underscores. Values must be JSON-serializable.
  final Map<String, dynamic> extra;

  /// Application-defined tags attached to every event (e.g.
  /// `{'flavor': 'staging'}`).
  ///
  /// Set via `Pulse.setTag`. Keys matching sensitive patterns are redacted
  /// by the sanitizer.
  final Map<String, String> tags;

  /// The current user, if the application has set one via `Pulse.setUser`.
  final PulseUser? user;

  /// The name of the screen/route visible when the event was captured.
  ///
  /// Populated by `PulseNavigatorObserver` or `Pulse.setCurrentRoute`.
  final String? route;

  /// Creates a [PulseContext] with the given metadata.
  const PulseContext({
    this.deviceModel,
    this.deviceManufacturer,
    this.osName,
    this.osVersion,
    this.appId,
    this.appName,
    this.appVersion,
    this.locale,
    this.extra = const {},
    this.tags = const {},
    this.user,
    this.route,
  });

  /// An empty [PulseContext] with no metadata.
  ///
  /// Used as a default when context cannot be collected (e.g., in pure Dart
  /// environments without access to device APIs).
  static const empty = PulseContext();

  /// Reads a context from the map produced by [toJson].
  ///
  /// Throws a [FormatException] if [json] is not a JSON object or a field
  /// has the wrong type.
  factory PulseContext.fromJson(Map<String, dynamic> json) {
    final r = JsonReader(
      JsonReader.asMap(json, 'PulseContext'),
      'PulseContext',
    );
    final user = r.optMap('user');
    return PulseContext(
      deviceModel: r.optString('device_model'),
      deviceManufacturer: r.optString('device_manufacturer'),
      osName: r.optString('os_name'),
      osVersion: r.optString('os_version'),
      appId: r.optString('app_id'),
      appName: r.optString('app_name'),
      appVersion: r.optString('app_version'),
      locale: r.optString('locale'),
      extra: r.optMap('extra') ?? const {},
      tags: r.optStringMap('tags') ?? const {},
      user: user == null ? null : PulseUser.fromJson(user),
      route: r.optString('route'),
    );
  }

  /// Returns a copy of this context with its scope — [tags], [user] and
  /// [route] — replaced by the given values (`null` clears [user]/[route]).
  ///
  /// Device and application fields are kept unchanged.
  PulseContext copyWithScope({
    required Map<String, String> tags,
    required PulseUser? user,
    required String? route,
  }) =>
      PulseContext(
        deviceModel: deviceModel,
        deviceManufacturer: deviceManufacturer,
        osName: osName,
        osVersion: osVersion,
        appId: appId,
        appName: appName,
        appVersion: appVersion,
        locale: locale,
        extra: extra,
        tags: tags,
        user: user,
        route: route,
      );

  /// Serializes this context to a JSON-compatible map.
  Map<String, dynamic> toJson() => {
        if (deviceModel != null) 'device_model': deviceModel,
        if (deviceManufacturer != null)
          'device_manufacturer': deviceManufacturer,
        if (osName != null) 'os_name': osName,
        if (osVersion != null) 'os_version': osVersion,
        if (appId != null) 'app_id': appId,
        if (appName != null) 'app_name': appName,
        if (appVersion != null) 'app_version': appVersion,
        if (locale != null) 'locale': locale,
        if (extra.isNotEmpty) 'extra': extra,
        if (tags.isNotEmpty) 'tags': tags,
        if (user != null) 'user': user!.toJson(),
        if (route != null) 'route': route,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PulseContext &&
          runtimeType == other.runtimeType &&
          deviceModel == other.deviceModel &&
          deviceManufacturer == other.deviceManufacturer &&
          osName == other.osName &&
          osVersion == other.osVersion &&
          appId == other.appId &&
          appName == other.appName &&
          appVersion == other.appVersion &&
          locale == other.locale &&
          user == other.user &&
          route == other.route;

  @override
  int get hashCode => Object.hash(
        deviceModel,
        deviceManufacturer,
        osName,
        osVersion,
        appId,
        appName,
        appVersion,
        locale,
        user,
        route,
      );

  @override
  String toString() => 'PulseContext('
      'osName: $osName, '
      'osVersion: $osVersion, '
      'deviceModel: $deviceModel, '
      'route: $route'
      ')';
}
