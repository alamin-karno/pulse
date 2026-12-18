import 'package:flutter/widgets.dart';
import 'package:pulse_dev/pulse_dev.dart';

import 'integrations/zone_error_integration.dart';
import 'pulse_client.dart';

/// The primary developer-facing interface to the Pulse SDK.
///
/// All methods are static. Initialize the SDK once at application startup
/// using [Pulse.initialize], then call capture methods from anywhere in
/// your app.
///
/// ## Initialization
///
/// ```dart
/// void main() async {
///   WidgetsFlutterBinding.ensureInitialized();
///
///   await Pulse.initialize(
///     const PulseConfig(
///       dsn: 'https://your-key@ingest.example.com/1',
///       environment: 'production',
///       release: '1.0.0+1',
///     ),
///   );
///
///   Pulse.run(() => runApp(const MyApp()));
/// }
/// ```
///
/// ## Safety guarantees
///
/// - Calling any method before [initialize] is a **safe no-op** — no
///   exception is thrown, no crash occurs.
/// - [initialize] is **idempotent** — calling it twice logs a warning and
///   returns without re-initializing.
/// - No method on [Pulse] throws or propagates internal SDK errors.
abstract final class Pulse {
  static PulseClient? _client;

  /// Whether the SDK has been initialized.
  ///
  /// `true` after [initialize] completes successfully.
  static bool get isInitialized => _client != null;

  /// Initializes the Pulse SDK with the given [config].
  ///
  /// Call it once at the start of your `main` function, **after**
  /// [WidgetsFlutterBinding.ensureInitialized]. Never throws: if setup fails,
  /// the failure is logged and the SDK stays uninitialized, and an
  /// integration that can't be installed is logged and left out.
  ///
  /// Calling [initialize] when [isInitialized] is `true` logs a warning
  /// and returns immediately without re-initializing.
  static Future<void> initialize(PulseConfig config) async {
    if (_client != null) {
      config.logger.log(
        PulseLogLevel.warning,
        'Pulse.initialize() called more than once. '
        'The SDK is already initialized. Ignoring.',
      );
      return;
    }

    if (!config.enabled) {
      config.logger.log(
        PulseLogLevel.info,
        'Pulse SDK is disabled via PulseConfig.enabled = false.',
      );
      return;
    }

    try {
      _client = PulseClient.create(config);
    } catch (error, stackTrace) {
      config.logger.log(
        PulseLogLevel.error,
        'Pulse.initialize() failed; the SDK stays uninitialized.',
        error: error,
        stackTrace: stackTrace,
      );
      return;
    }

    config.logger.log(
      PulseLogLevel.info,
      'Pulse SDK initialized. '
      'Environment: ${config.environment}, '
      'Release: ${config.release ?? "unset"}.',
    );
  }

  /// Captures an exception and sends it through the event pipeline.
  ///
  /// [exception] may be any [Object] — [Exception], [Error], or custom type.
  /// [stackTrace] is strongly recommended; use `StackTrace.current` if the
  /// natural stack trace is unavailable.
  ///
  /// ```dart
  /// try {
  ///   await loadUserProfile();
  /// } catch (e, st) {
  ///   Pulse.captureException(e, stackTrace: st);
  /// }
  /// ```
  ///
  /// Events are grouped by type and the first stack frame from app code. Pass
  /// [fingerprint] to group them another way, for example every failure of
  /// one API call together:
  ///
  /// ```dart
  /// Pulse.captureException(e, stackTrace: st, fingerprint: 'profile-load');
  /// ```
  ///
  /// See [ExceptionEvent.fingerprint].
  static void captureException(
    Object exception, {
    StackTrace? stackTrace,
    String? fingerprint,
  }) {
    _client?.captureException(
      exception,
      stackTrace: stackTrace,
      fingerprint: fingerprint,
    );
  }

  /// Captures a Dart [Error] and sends it through the event pipeline.
  ///
  /// Use this method for [Error] subclasses (e.g., `AssertionError`,
  /// `RangeError`). For [Exception]s and general thrown objects, prefer
  /// [captureException].
  ///
  /// ```dart
  /// try {
  ///   riskyOperation();
  /// } on Error catch (e, st) {
  ///   Pulse.captureError(e, stackTrace: st);
  /// }
  /// ```
  ///
  /// Pass [fingerprint] to replace the default grouping key; see
  /// [ErrorEvent.fingerprint].
  static void captureError(
    Object error, {
    StackTrace? stackTrace,
    String? fingerprint,
  }) {
    _client?.captureError(
      error,
      stackTrace: stackTrace,
      fingerprint: fingerprint,
    );
  }

  /// Adds a breadcrumb to the in-memory buffer.
  ///
  /// Breadcrumbs are attached to subsequent [ErrorEvent]s and
  /// [ExceptionEvent]s to provide context about what happened before
  /// the error.
  ///
  /// ```dart
  /// Pulse.addBreadcrumb(
  ///   'User tapped checkout',
  ///   category: 'ui.action',
  ///   data: {'screen': 'CartScreen', 'item_count': 3},
  /// );
  /// ```
  static void addBreadcrumb(
    String message, {
    String? category,
    BreadcrumbLevel level = BreadcrumbLevel.info,
    Map<String, dynamic>? data,
  }) {
    _client?.addBreadcrumb(
      message,
      category: category,
      level: level,
      data: data,
    );
  }

  /// Records an application log line as a `log` breadcrumb.
  ///
  /// The [message] closure is evaluated only when the SDK is initialized and
  /// [level] is at least `PulseConfig.minLogLevel` (default `info`), so
  /// expensive messages cost nothing when they would be dropped. Messages,
  /// error text and stack traces are each capped at 1000 characters.
  ///
  /// Logs are breadcrumbs: they are sanitized like any other breadcrumb
  /// (only `stringRedactionPatterns` apply to the message text), appear in
  /// the Debug Inspector, and are attached to later errors.
  ///
  /// ```dart
  /// Pulse.log(() => 'Loaded ${items.length} items', name: 'cart');
  /// Pulse.log(
  ///   () => 'Payment failed',
  ///   level: BreadcrumbLevel.error,
  ///   error: e,
  ///   stackTrace: st,
  /// );
  /// ```
  static void log(
    Object? Function() message, {
    BreadcrumbLevel level = BreadcrumbLevel.info,
    String? name,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _client?.log(
      message,
      level: level,
      name: name,
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Captures a custom analytics-style event.
  ///
  /// Use [track] to record business-level events such as user actions,
  /// feature usage, or conversion funnels.
  ///
  /// [name] should be lowercase with underscores (e.g., `'payment_initiated'`).
  /// [properties] must contain JSON-serializable values. Sensitive keys are
  /// automatically redacted by the configured [PulseSanitizer].
  ///
  /// ```dart
  /// Pulse.track(
  ///   'payment_initiated',
  ///   properties: {'amount': 99.99, 'currency': 'USD'},
  /// );
  /// ```
  static void track(
    String name, {
    Map<String, dynamic>? properties,
  }) {
    _client?.track(name, properties: properties);
  }

  /// Sets a tag that is attached to every subsequent event's
  /// `context.tags` (e.g. build flavor, tenant, experiment group).
  ///
  /// Setting an existing [key] overwrites it. Keys matching sensitive
  /// patterns (`token`, `password`, …) are redacted by the sanitizer.
  ///
  /// ```dart
  /// Pulse.setTag('flavor', 'staging');
  /// ```
  static void setTag(String key, String value) {
    _client?.setTag(key, value);
  }

  /// Removes a tag previously set with [setTag]. No-op if absent.
  static void removeTag(String key) {
    _client?.removeTag(key);
  }

  /// Sets the user attached to every subsequent event's `context.user`.
  ///
  /// Pass `null` (e.g. on sign-out) to clear it. Pulse never collects user
  /// data by itself; prefer an opaque [PulseUser.id] over personal data.
  ///
  /// ```dart
  /// Pulse.setUser(const PulseUser(id: 'u_42', data: {'plan': 'pro'}));
  /// ```
  static void setUser(PulseUser? user) {
    _client?.setUser(user);
  }

  /// Sets the name of the screen currently shown; attached to every
  /// subsequent event as `context.route`.
  ///
  /// `PulseNavigatorObserver` calls this automatically. Call it yourself for
  /// navigation the observer can't see (tabs, page views, custom routers).
  /// Pass `null` to clear it.
  static void setCurrentRoute(String? route) {
    _client?.setCurrentRoute(route);
  }

  /// The current route name, or `null` if none is set or the SDK is not
  /// initialized.
  static String? get currentRoute => _client?.currentRoute;

  /// Tracks a custom performance transaction.
  ///
  /// ```dart
  /// final tx = Pulse.startTransaction('load_dashboard');
  /// try {
  ///   await loadData();
  ///   tx.finish();
  /// } catch (e) {
  ///   tx.finish(error: e);
  /// }
  /// ```
  ///
  /// Returns a No-Op transaction if the SDK is uninitialized, disabled,
  /// or if the transaction is dropped due to sampling configuration.
  static PulseTransaction startTransaction(String name) {
    return _client?.startTransaction(name) ?? PulseTransaction.noOp(name);
  }

  /// Runs [body] inside a zone that captures unhandled errors.
  ///
  /// Wrap your `runApp` call with this method to automatically capture
  /// errors that escape the Flutter framework:
  ///
  /// ```dart
  /// Pulse.run(() => runApp(const MyApp()));
  /// ```
  ///
  /// Each error is sent to the client that is current when it happens, so
  /// errors are captured once [initialize] has completed, even if [run] was
  /// called first, and go to the new client after [close] and a new
  /// [initialize]. After capturing, the error is passed on to the
  /// surrounding zone, so it is still printed and reaches any other handler,
  /// as it would without Pulse.
  static void run(void Function() body) {
    ZoneErrorIntegration.run(body, () => _client);
  }

  /// The network observer, used by adapters to dispatch [NetworkEvent]s.
  ///
  /// Returns `null` if the SDK is not initialized.
  static PulseNetworkObserver? get network => _client?.networkObserver;

  /// Adds an observer to receive processed events.
  ///
  /// Primarily used by developer tooling like the Pulse Debug Inspector.
  static void addEventObserver(PulseEventObserver observer) {
    _client?.addEventObserver(observer);
  }

  /// Removes an event observer.
  static void removeEventObserver(PulseEventObserver observer) {
    _client?.removeEventObserver(observer);
  }

  /// Flushes pending events and shuts down the SDK.
  ///
  /// After calling [close], [isInitialized] returns `false` and all
  /// capture methods become no-ops. You may re-initialize by calling
  /// [initialize] again.
  static Future<void> close() async {
    final client = _client;
    _client = null;
    await client?.close();
  }

  /// The underlying [PulseClient], exposed for advanced testing only.
  ///
  /// Do not use this in production code.
  @visibleForTesting
  static PulseClient? get testClient => _client;

  /// Resets the SDK to an uninitialized state.
  ///
  /// For use in tests only. Equivalent to calling [close] but synchronous.
  @visibleForTesting
  static void reset() {
    _client?.uninstallIntegrations();
    _client = null;
  }
}
