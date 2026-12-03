import 'package:flutter/widgets.dart';
import 'package:pulse_dev/pulse_dev.dart';

import '../pulse_client.dart';

/// Records app lifecycle changes as `app.lifecycle` breadcrumbs.
///
/// Installed automatically when `PulseConfig.captureAppLifecycle` is `true`
/// (the default). Requires the widgets binding to exist, i.e.
/// `WidgetsFlutterBinding.ensureInitialized()` must run before
/// `Pulse.initialize`; otherwise installation is skipped and a warning is
/// logged — it never throws into the host app.
///
/// Consecutive duplicate states are collapsed into a single breadcrumb.
final class AppLifecycleIntegration with WidgetsBindingObserver {
  /// Creates an integration that reports through [_client].
  AppLifecycleIntegration(this._client,
      {PulseLogger logger = const NoOpLogger()})
      : _logger = logger;

  final PulseClient _client;
  final PulseLogger _logger;
  WidgetsBinding? _binding;
  AppLifecycleState? _last;

  /// Whether the integration is currently registered with the binding.
  bool get isInstalled => _binding != null;

  /// Registers with the widgets binding. Idempotent and never throws.
  void install() {
    if (_binding != null) return;
    try {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      _binding = binding;
      _last = binding.lifecycleState;
    } catch (e, st) {
      _logger.log(
        PulseLogLevel.warning,
        'App lifecycle breadcrumbs disabled: the widgets binding is not '
        'initialized. Call WidgetsFlutterBinding.ensureInitialized() before '
        'Pulse.initialize().',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Unregisters from the widgets binding. Idempotent.
  void uninstall() {
    _binding?.removeObserver(this);
    _binding = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == _last) return;
    final previous = _last;
    _last = state;
    _client.addBreadcrumb(
      'App ${state.name}',
      category: 'app.lifecycle',
      data: {
        'state': state.name,
        if (previous != null) 'previous': previous.name,
      },
    );
  }
}
