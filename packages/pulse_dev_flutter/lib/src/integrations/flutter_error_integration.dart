import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show DebugCreator;
import 'package:pulse_dev/pulse_dev.dart';

import '../pulse_client.dart';

/// Captures Flutter framework errors by hooking into [FlutterError.onError].
///
/// When installed, this integration replaces [FlutterError.onError] with
/// its own handler. The **previous handler is always called** first, so no
/// existing error reporting is disrupted.
///
/// Each error is captured with [PulseErrorDetails] taken from the
/// [FlutterErrorDetails]: the reporting library, what the framework was
/// doing, and (when Flutter can tell) the widget that caused it and where
/// that widget was created. Errors the framework marks as silent are
/// handled according to [PulseConfig.silentFlutterErrors].
///
/// Install via [install] and remove via [uninstall]. Both are idempotent.
///
/// This integration is installed automatically when
/// [PulseConfig.captureFlutterErrors] is `true` (the default).
final class FlutterErrorIntegration {
  /// Creates a [FlutterErrorIntegration] that reports errors via [_client].
  FlutterErrorIntegration(
    this._client, {
    PulseSilentErrorHandling silentErrors = PulseSilentErrorHandling.breadcrumb,
    PulseLogger logger = const NoOpLogger(),
  })  : _silentErrors = silentErrors,
        _logger = logger;

  final PulseClient _client;
  final PulseSilentErrorHandling _silentErrors;
  final PulseLogger _logger;
  FlutterExceptionHandler? _previousHandler;
  bool _installed = false;

  /// The longest text kept for [PulseErrorDetails.context] and
  /// [PulseErrorDetails.widget], and for silent-error breadcrumb messages.
  static const int maxTextLength = 300;

  /// Name of the block Flutter adds (debug builds, with widget creation
  /// tracking) that names the widget that caused an error.
  static const String _culpritBlockName =
      'The relevant error-causing widget was';

  /// Installs this integration by replacing [FlutterError.onError].
  ///
  /// Safe to call multiple times — subsequent calls are no-ops.
  void install() {
    if (_installed) return;
    _previousHandler = FlutterError.onError;
    FlutterError.onError = _handleError;
    _installed = true;
  }

  /// Uninstalls this integration and restores the previous error handler.
  ///
  /// The previous handler is restored only if `FlutterError.onError` is still
  /// this integration's: a handler installed after Pulse (by a crash reporter,
  /// for example) is left in place.
  ///
  /// Safe to call multiple times — subsequent calls are no-ops.
  void uninstall() {
    if (!_installed) return;
    if (FlutterError.onError == _handleError) {
      FlutterError.onError = _previousHandler;
    }
    _previousHandler = null;
    _installed = false;
  }

  void _handleError(FlutterErrorDetails details) {
    // Call the previous handler first, without suppressing it; capture even
    // if it throws.
    try {
      _previousHandler?.call(details);
    } finally {
      try {
        _capture(details);
      } catch (error, stackTrace) {
        _logger.log(
          PulseLogLevel.error,
          'Failed to capture a Flutter error.',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  void _capture(FlutterErrorDetails details) {
    if (details.silent) {
      switch (_silentErrors) {
        case PulseSilentErrorHandling.ignore:
          return;
        case PulseSilentErrorHandling.breadcrumb:
          _recordSilent(details);
          return;
        case PulseSilentErrorHandling.capture:
          break;
      }
    }

    _client.captureException(
      details.exception,
      stackTrace: details.stack,
      handled: false,
      details: _describe(details),
    );
  }

  void _recordSilent(FlutterErrorDetails details) {
    try {
      final exception = details.exception;
      _client.addBreadcrumb(
        'Silent Flutter error: ${exception.runtimeType}',
        category: 'flutter.error',
        level: BreadcrumbLevel.warning,
        data: {
          'exception_type': exception.runtimeType.toString(),
          'message': truncate('$exception'),
          if (details.library != null) 'library': details.library,
        },
      );
    } catch (e, st) {
      _logger.log(
        PulseLogLevel.warning,
        'Could not record a silent Flutter error',
        error: e,
        stackTrace: st,
      );
    }
  }

  PulseErrorDetails? _describe(FlutterErrorDetails details) {
    try {
      return describe(details);
    } catch (e, st) {
      _logger.log(
        PulseLogLevel.warning,
        'Could not describe a Flutter error; capturing without details',
        error: e,
        stackTrace: st,
      );
      return const PulseErrorDetails(source: PulseErrorSource.flutter);
    }
  }

  /// Builds [PulseErrorDetails] from Flutter's [details].
  ///
  /// May throw (a widget's `toString` can); callers must guard it.
  @visibleForTesting
  static PulseErrorDetails describe(FlutterErrorDetails details) {
    final contextText = details.context?.toDescription();
    final culprit = _findCulprit(details);
    return PulseErrorDetails(
      source: PulseErrorSource.flutter,
      library: details.library,
      context: contextText == null || contextText.isEmpty
          ? null
          : truncate(contextText),
      widget: culprit?.widget == null ? null : truncate(culprit!.widget!),
      location: culprit?.location,
      silent: details.silent,
    );
  }

  static ({String? widget, String? location})? _findCulprit(
    FlutterErrorDetails details,
  ) {
    // Debug builds: Flutter's properties transformer turns the debug creator
    // into a block like "CartPage CartPage:file:///…/lib/cart.dart:42:7".
    if (kDebugMode) {
      for (final node in details.toDiagnosticsNode().getProperties()) {
        if (node.name != _culpritBlockName) continue;
        for (final child in node.getChildren()) {
          final text = child.toDescription().trim();
          if (text.isNotEmpty) return parseCulprit(text);
        }
      }
    }
    // Otherwise the raw debug creator still names the widget (no location).
    final collector = details.informationCollector;
    if (collector == null) return null;
    for (final node in collector()) {
      final value = node.value;
      if (value is DebugCreator) {
        return (widget: value.element.widget.toStringShort(), location: null);
      }
    }
    return null;
  }

  static final RegExp _locationPattern = RegExp(
    r'^(?:(?<name>[^\s:]+):)?(?<uri>(?:file|package|dart|org-dartlang-[\w-]+):\S*?:\d+:\d+)$',
  );

  /// Splits Flutter's culprit text (`Widget [name:]uri:line:col`) into the
  /// widget and a project-relative location.
  @visibleForTesting
  static ({String? widget, String? location}) parseCulprit(String text) {
    final space = text.lastIndexOf(' ');
    if (space > 0) {
      final match = _locationPattern.firstMatch(text.substring(space + 1));
      if (match != null) {
        return (
          widget: text.substring(0, space).trim(),
          location: relativeLocation(match.namedGroup('uri')!),
        );
      }
    }
    return (widget: text, location: null);
  }

  /// Shortens a `file:` URI to the part from `lib/` or `test/` onwards, so
  /// absolute paths (which can contain a user name) never leave the device.
  /// `package:` and other URIs are kept.
  static String relativeLocation(String uri) {
    if (!uri.startsWith('file:')) return uri;
    for (final marker in const ['/lib/', '/test/', '/integration_test/']) {
      final index = uri.lastIndexOf(marker);
      if (index >= 0) return uri.substring(index + 1);
    }
    final slash = uri.lastIndexOf('/');
    return slash >= 0 ? uri.substring(slash + 1) : uri;
  }

  /// Caps [text] at [maxTextLength] characters.
  @visibleForTesting
  static String truncate(String text) => text.length <= maxTextLength
      ? text
      : '${text.substring(0, maxTextLength)}…';
}
