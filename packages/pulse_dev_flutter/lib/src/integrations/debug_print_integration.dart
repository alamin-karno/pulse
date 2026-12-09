import 'package:flutter/foundation.dart';

import '../pulse_client.dart';

/// Records each `debugPrint` call as a `log` breadcrumb.
///
/// Installed when `PulseConfig.captureDebugPrint` is `true`. It replaces the
/// global [debugPrint] with a wrapper that calls the original first, so
/// console output is never lost, and then records the line through
/// [PulseClient.log] with logger name `debugPrint`.
///
/// [uninstall] restores the original only if [debugPrint] still points at
/// this wrapper; if something wrapped it afterwards, the wrapper stays in
/// place but just forwards, so the other wrapper keeps working.
final class DebugPrintIntegration {
  /// Creates an integration that reports through [_client].
  DebugPrintIntegration(this._client);

  final PulseClient _client;
  DebugPrintCallback? _original;
  DebugPrintCallback? _wrapper;
  bool _recording = false;

  /// Whether the wrapper is currently recording.
  bool get isInstalled => _original != null;

  /// Wraps [debugPrint]. Idempotent.
  void install() {
    if (_original != null) return;
    final original = debugPrint;
    _original = original;
    void wrapper(String? message, {int? wrapWidth}) {
      original(message, wrapWidth: wrapWidth);
      if (identical(_original, original)) _record(message);
    }

    _wrapper = wrapper;
    debugPrint = wrapper;
  }

  /// Stops recording and restores the original [debugPrint]. Idempotent.
  void uninstall() {
    final original = _original;
    if (original == null) return;
    if (identical(debugPrint, _wrapper)) debugPrint = original;
    _original = null;
    _wrapper = null;
  }

  void _record(String? message) {
    // Guards against recursion if anything below prints via debugPrint.
    if (_recording || message == null || message.isEmpty) return;
    _recording = true;
    try {
      _client.log(() => message, name: 'debugPrint');
    } finally {
      _recording = false;
    }
  }
}
