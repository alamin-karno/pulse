import 'dart:async';

import 'package:pulse_dev/pulse_dev.dart'
    show ExceptionEvent, PulseErrorDetails, PulseErrorSource;

import '../pulse_client.dart';
import 'flutter_error_integration.dart' show FlutterErrorIntegration;

/// Provides a [runZonedGuarded]-based wrapper for capturing unhandled errors.
///
/// Use [ZoneErrorIntegration.run] to wrap your application's entry point.
/// Any error that propagates to the zone boundary is captured as an
/// [ExceptionEvent] with `handled: false`.
///
/// This is equivalent to — and works alongside — [FlutterErrorIntegration].
/// Both integrations can be active simultaneously.
///
/// ## Usage
///
/// ```dart
/// void main() async {
///   await Pulse.initialize(...);
///   Pulse.run(() => runApp(const MyApp()));
/// }
/// ```
abstract final class ZoneErrorIntegration {
  /// Runs [body] inside a `runZonedGuarded` zone that captures unhandled errors.
  ///
  /// Any uncaught [Object] that escapes [body] is sent, as an unhandled
  /// exception, to the client [client] returns at that moment (nothing is
  /// captured while it returns `null`). The error is then passed on to the
  /// surrounding zone, so it is printed and handled as it would be without
  /// Pulse.
  static void run(void Function() body, PulseClient? Function() client) {
    runZonedGuarded(
      body,
      (error, stackTrace) {
        try {
          client()?.captureException(
            error,
            stackTrace: stackTrace,
            handled: false,
            details: const PulseErrorDetails(source: PulseErrorSource.zone),
          );
        } catch (_) {
          // Capturing must not change what happens to the error.
        }
        // This handler runs in the surrounding zone: hand the error back to
        // it instead of swallowing it.
        Zone.current.handleUncaughtError(error, stackTrace);
      },
    );
  }
}
