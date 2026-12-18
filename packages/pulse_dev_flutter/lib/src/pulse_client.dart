import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:pulse_dev/pulse_dev.dart';

import '../pulse_dev_flutter.dart' show Pulse;
import 'context/flutter_context_collector.dart';
import 'integrations/app_lifecycle_integration.dart';
import 'integrations/debug_print_integration.dart';
import 'integrations/flutter_error_integration.dart';
import 'performance/flutter_performance_integration.dart';
import 'pulse.dart' show Pulse;

/// Internal stateful coordinator for the Pulse SDK.
///
/// [PulseClient] owns the [EventPipeline], [BreadcrumbBuffer], and
/// registered integrations. It is created by [Pulse.initialize] and
/// held in a private field.
///
/// Consumer code should not interact with [PulseClient] directly —
/// use the [Pulse] static facade instead. [PulseClient] is exposed
/// for advanced testing via `@visibleForTesting` accessors on [Pulse].
final class PulseClient {
  /// Creates a [PulseClient] from a [PulseConfig].
  ///
  /// Collects Flutter context and installs integrations.
  @visibleForTesting
  PulseClient({
    required PulseConfig config,
    required PulseContext context,
    Clock? clock,
    Random? random,
    IdGenerator? idGenerator,
    FlutterErrorIntegration? flutterErrorIntegration,
    FlutterPerformanceIntegration? flutterPerformanceIntegration,
  })  : _config = config,
        _pipeline = EventPipeline.fromConfig(config),
        _breadcrumbBuffer = BreadcrumbBuffer(
          maxCapacity: config.maxBreadcrumbs,
        ),
        _clock = clock ?? const SystemClock(),
        _idGenerator = idGenerator ?? const UuidGenerator(),
        _context = context,
        _flutterErrorIntegration = flutterErrorIntegration,
        _flutterPerformanceIntegration = flutterPerformanceIntegration,
        _random = random ?? Random() {
    // Network events share this client's pipeline (and therefore its
    // observers, queue and transport) and pick up the current scope.
    _networkObserver = PulseNetworkObserver(
      config: config,
      pipeline: _pipeline,
      platform: _platform,
      context: context,
      contextProvider: () => _scopedContext,
      idGenerator: idGenerator,
      clock: clock,
    );
  }
  final PulseConfig _config;
  final EventPipeline _pipeline;
  final BreadcrumbBuffer _breadcrumbBuffer;
  final Clock _clock;
  final IdGenerator _idGenerator;
  final PulseContext _context;
  FlutterErrorIntegration? _flutterErrorIntegration;
  FlutterPerformanceIntegration? _flutterPerformanceIntegration;
  DebugPrintIntegration? _debugPrintIntegration;
  AppLifecycleIntegration? _appLifecycleIntegration;
  late final PulseNetworkObserver _networkObserver;
  final Random _random;

  // ── Scope (tags, user, current route) ───────────────────────────────────
  final Map<String, String> _tags = {};
  PulseUser? _user;
  String? _route;

  /// The device/app context merged with the current scope.
  PulseContext get _scopedContext => _context.copyWithScope(
        tags: Map.unmodifiable(_tags),
        user: _user,
        route: _route,
      );

  /// The current route name, as last set by [setCurrentRoute].
  String? get currentRoute => _route;

  /// The current tags (unmodifiable snapshot).
  Map<String, String> get tags => Map.unmodifiable(_tags);

  /// The current user, as last set by [setUser].
  PulseUser? get user => _user;

  /// Sets (or overwrites) a tag attached to every subsequent event.
  void setTag(String key, String value) => _tags[key] = value;

  /// Removes a tag. No-op if it was not set.
  void removeTag(String key) => _tags.remove(key);

  /// Sets the user attached to subsequent events; `null` clears it.
  void setUser(PulseUser? user) => _user = user;

  /// Sets the current route/screen name; `null` clears it.
  void setCurrentRoute(String? route) => _route = route;

  /// The active performance integration, if enabled.
  FlutterPerformanceIntegration? get flutterPerformanceIntegration =>
      _flutterPerformanceIntegration;

  /// Creates a [PulseClient] from a [PulseConfig], collecting Flutter context.
  ///
  /// This is the factory used by [Pulse.initialize].
  static PulseClient create(PulseConfig config) {
    final context = FlutterContextCollector.collect(
      appVersion: config.release,
    );

    // Integrations must hold a reference to the *same* client that the
    // facade uses, so its pipeline observers and breadcrumbs apply.
    final client = PulseClient(config: config, context: context);

    // Each integration is installed on its own, so one that fails (for
    // example one that needs the Flutter binding before it exists) is logged
    // and skipped without taking the others down or throwing into the app.
    if (config.captureFlutterErrors) {
      client._flutterErrorIntegration = client._install(
        'Flutter error',
        () => FlutterErrorIntegration(
          client,
          silentErrors: config.silentFlutterErrors,
          logger: config.logger,
        )..install(),
      );
    }

    if (config.performance.enabled) {
      client._flutterPerformanceIntegration = client._install(
        'performance',
        () => FlutterPerformanceIntegration(config, client)..install(),
      );
    }

    if (config.captureAppLifecycle) {
      client._appLifecycleIntegration = client._install(
        'app lifecycle',
        () => AppLifecycleIntegration(client, logger: config.logger)..install(),
      );
    }

    if (config.captureDebugPrint) {
      client._debugPrintIntegration = client._install(
        'debugPrint',
        () => DebugPrintIntegration(client)..install(),
      );
    }

    return client;
  }

  /// Runs [install] and returns its integration, or `null` (logged) if it
  /// threw.
  T? _install<T>(String name, T Function() install) {
    try {
      return install();
    } catch (error, stackTrace) {
      _config.logger.log(
        PulseLogLevel.error,
        'Could not install the $name integration; it is disabled.',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// The resolved platform string for this client.
  String get _platform {
    if (kIsWeb) return PulsePlatform.web;
    return _context.osName?.toLowerCase() ?? PulsePlatform.unknown;
  }

  /// Captures an exception and sends it through the event pipeline.
  ///
  /// [exception] may be any [Object]. [stackTrace] is optional but strongly
  /// recommended.
  ///
  /// Set [handled] to `false` when calling from an error integration to
  /// indicate the exception was not explicitly caught by application code.
  ///
  /// [fingerprint] replaces the default grouping key; see
  /// [ExceptionEvent.fingerprint].
  void captureException(
    Object exception, {
    StackTrace? stackTrace,
    bool handled = true,
    PulseErrorDetails? details,
    String? fingerprint,
  }) {
    if (!_config.enabled) return;

    try {
      final event = ExceptionEvent(
        id: _idGenerator.newId(),
        timestamp: _clock.now(),
        sdkVersion: kPulseSdkVersion,
        appVersion: _config.release,
        environment: _config.environment,
        platform: _platform,
        context: _scopedContext,
        exceptionType: exception.runtimeType.toString(),
        message: exception.toString(),
        stackTrace: stackTrace,
        breadcrumbs: _breadcrumbBuffer.breadcrumbs,
        handled: handled,
        details: details,
        fingerprint: fingerprint,
      );

      _pipeline.process(event);
    } catch (e, st) {
      _config.logger.log(
        PulseLogLevel.error,
        'Internal SDK error during captureException',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Captures a Dart [Error] and sends it through the event pipeline.
  ///
  /// [fingerprint] replaces the default grouping key; see
  /// [ErrorEvent.fingerprint].
  void captureError(
    Object error, {
    StackTrace? stackTrace,
    PulseErrorDetails? details,
    String? fingerprint,
  }) {
    if (!_config.enabled) return;

    try {
      final event = ErrorEvent(
        id: _idGenerator.newId(),
        timestamp: _clock.now(),
        sdkVersion: kPulseSdkVersion,
        appVersion: _config.release,
        environment: _config.environment,
        platform: _platform,
        context: _scopedContext,
        errorType: error.runtimeType.toString(),
        message: error.toString(),
        stackTrace: stackTrace,
        breadcrumbs: _breadcrumbBuffer.breadcrumbs,
        details: details,
        fingerprint: fingerprint,
      );

      _pipeline.process(event);
    } catch (e, st) {
      _config.logger.log(
        PulseLogLevel.error,
        'Internal SDK error during captureError',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Records a breadcrumb and stores it in the buffer.
  void addBreadcrumb(
    String message, {
    String? category,
    BreadcrumbLevel level = BreadcrumbLevel.info,
    Map<String, dynamic>? data,
  }) {
    if (!_config.enabled) return;

    try {
      final event = BreadcrumbEvent(
        id: _idGenerator.newId(),
        timestamp: _clock.now(),
        sdkVersion: kPulseSdkVersion,
        appVersion: _config.release,
        environment: _config.environment,
        platform: _platform,
        context: _scopedContext,
        message: message,
        category: category,
        level: level,
        data: data,
      );

      _breadcrumbBuffer.add(event);
      _pipeline.process(event);
    } catch (e, st) {
      _config.logger.log(
        PulseLogLevel.error,
        'Internal SDK error during addBreadcrumb',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// The longest log message (and error text) kept by [log], in characters.
  /// Longer text is cut and ends with a note of how much was dropped.
  static const int maxLogMessageLength = 1000;

  /// Records an application log line as a `log` breadcrumb.
  ///
  /// [message] is only evaluated when the client is enabled and [level] is at
  /// least `PulseConfig.minLogLevel`. A [message] closure that throws is
  /// reported to the SDK logger and the log is dropped; nothing is rethrown.
  void log(
    Object? Function() message, {
    BreadcrumbLevel level = BreadcrumbLevel.info,
    String? name,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!_config.enabled || level.index < _config.minLogLevel.index) return;

    final String text;
    try {
      text = _truncate('${message()}');
    } catch (e, st) {
      _config.logger.log(
        PulseLogLevel.warning,
        'Pulse.log message closure threw; log dropped',
        error: e,
        stackTrace: st,
      );
      return;
    }

    Map<String, dynamic>? data;
    try {
      data = {
        if (name != null) 'logger': name,
        if (error != null) 'error': _truncate('$error'),
        if (error != null) 'error_type': error.runtimeType.toString(),
        if (stackTrace != null) 'stack_trace': _truncate('$stackTrace'),
      };
    } catch (e, st) {
      // An error whose toString() throws must not lose the log line itself.
      _config.logger.log(
        PulseLogLevel.warning,
        'Pulse.log could not describe the error',
        error: e,
        stackTrace: st,
      );
      data = {if (name != null) 'logger': name};
    }

    addBreadcrumb(
      text,
      category: 'log',
      level: level,
      data: data.isEmpty ? null : data,
    );
  }

  static String _truncate(String text) {
    if (text.length <= maxLogMessageLength) return text;
    final dropped = text.length - maxLogMessageLength;
    return '${text.substring(0, maxLogMessageLength)}… [$dropped more chars]';
  }

  /// Captures a custom analytics-style event.
  void track(String name, {Map<String, dynamic>? properties}) {
    if (!_config.enabled) return;

    try {
      final event = CustomEvent(
        id: _idGenerator.newId(),
        timestamp: _clock.now(),
        sdkVersion: kPulseSdkVersion,
        appVersion: _config.release,
        environment: _config.environment,
        platform: _platform,
        context: _scopedContext,
        name: name,
        properties: properties ?? const {},
      );

      _pipeline.process(event);
    } catch (e, st) {
      _config.logger.log(
        PulseLogLevel.error,
        'Internal SDK error during track',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Uninstalls the Flutter error, lifecycle, frame-timings and `debugPrint`
  /// hooks without flushing.
  void uninstallIntegrations() {
    for (final (name, uninstall) in [
      ('Flutter error', _flutterErrorIntegration?.uninstall),
      ('app lifecycle', _appLifecycleIntegration?.uninstall),
      ('performance', _flutterPerformanceIntegration?.uninstall),
      ('debugPrint', _debugPrintIntegration?.uninstall),
    ]) {
      if (uninstall == null) continue;
      try {
        uninstall();
      } catch (error, stackTrace) {
        _config.logger.log(
          PulseLogLevel.error,
          'Could not uninstall the $name integration.',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  /// Closes the client, flushing the pipeline and uninstalling integrations.
  ///
  /// Never throws.
  Future<void> close() async {
    uninstallIntegrations();
    try {
      await _pipeline.close();
    } catch (error, stackTrace) {
      _config.logger.log(
        PulseLogLevel.error,
        'Error while closing the pipeline.',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _breadcrumbBuffer.clear();
  }

  /// Starts a performance transaction.
  ///
  /// If performance monitoring is disabled or the transaction is dropped
  /// due to sampling, a lightweight No-Op transaction is returned.
  PulseTransaction startTransaction(String name) {
    try {
      return _startTransaction(name);
    } catch (error, stackTrace) {
      _config.logger.log(
        PulseLogLevel.error,
        'Could not start transaction "$name"; using a no-op transaction.',
        error: error,
        stackTrace: stackTrace,
      );
      return PulseTransaction.noOp(name);
    }
  }

  PulseTransaction _startTransaction(String name) {
    if (!_config.performance.enabled) {
      return PulseTransaction.noOp(name);
    }

    // Evaluate sample rate
    final sampleRate = _config.performance.sampleRate;
    if (sampleRate < 1.0) {
      if (sampleRate <= 0.0 || _random.nextDouble() > sampleRate) {
        return PulseTransaction.noOp(name);
      }
    }

    return PulseTransaction.create(
      name: name,
      config: _config,
      pipeline: _pipeline,
      platform: _platform,
      context: _scopedContext,
      idGenerator: _idGenerator,
      clock: _clock,
    );
  }

  /// The network observer, used by HTTP adapters to dispatch network events.
  PulseNetworkObserver get networkObserver => _networkObserver;

  /// Adds an observer to receive processed events.
  void addEventObserver(PulseEventObserver observer) {
    _pipeline.addObserver(observer);
  }

  /// Removes an observer.
  void removeEventObserver(PulseEventObserver observer) {
    _pipeline.removeObserver(observer);
  }

  /// The current breadcrumb count (for testing/inspection).
  @visibleForTesting
  int get breadcrumbCount => _breadcrumbBuffer.length;
}
