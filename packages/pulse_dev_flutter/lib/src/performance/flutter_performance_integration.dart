import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:pulse_dev/pulse_dev.dart';

import '../pulse_client.dart';

/// Integrates Flutter-specific performance monitoring.
///
/// Automatically captures application startup time and slow frames: frames
/// whose build or raster time exceeds
/// `PulsePerformanceConfig.slowOperationThreshold`, reported as throttled
/// `ui.performance` breadcrumbs.
class FlutterPerformanceIntegration {
  /// Creates a [FlutterPerformanceIntegration].
  ///
  /// [reportInterval] is the minimum time between two slow-frame
  /// breadcrumbs; see [handleFrameTimings].
  FlutterPerformanceIntegration(
    this._config,
    this._client, {
    this.reportInterval = defaultReportInterval,
  }) : _initTime = DateTime.now();

  /// Default minimum time between two slow-frame breadcrumbs.
  static const Duration defaultReportInterval = Duration(seconds: 1);

  /// Minimum time between two slow-frame breadcrumbs.
  final Duration reportInterval;

  final PulseConfig _config;
  final PulseClient _client;
  final DateTime _initTime;

  TimingsCallback? _timingsCallback;
  Timer? _reportTimer;
  _SlowFrameStats? _pending;

  bool _startupCaptured = false;

  /// Installs the performance hooks if enabled in the configuration.
  void install() {
    if (!_config.performance.enabled) return;

    if (_config.performance.captureStartupTime) {
      _captureStartupTime();
    }

    if (_config.performance.detectSlowOperations) {
      _captureSlowFrames();
    }
  }

  void _captureStartupTime() {
    // We use addPostFrameCallback to detect when the first frame has rendered.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_startupCaptured) return;
      _startupCaptured = true;

      final endTime = DateTime.now();
      final duration = endTime.difference(_initTime);

      final transaction = _client.startTransaction('app_startup');
      // For a startup transaction, the duration is effectively from _initTime
      // to endTime, but RealPulseTransaction takes time from startSpan.
      // A simple way is to log a custom event or a span.
      // For simplicity, we just use the transaction and finish it immediately.
      // But it will record duration as 0 if we start and finish instantly.
      // Let's add a breadcrumb or custom event for the actual startup metric since
      // transactions compute their own duration.

      _client.track('app_startup', properties: {
        'duration_ms': duration.inMilliseconds,
      });

      transaction.finish();
    });
  }

  void _captureSlowFrames() {
    if (_timingsCallback != null) return;
    final callback = handleFrameTimings;
    SchedulerBinding.instance.addTimingsCallback(callback);
    _timingsCallback = callback;
  }

  /// Removes the frame-timings hook and drops any pending slow-frame report.
  /// Idempotent.
  void uninstall() {
    final callback = _timingsCallback;
    if (callback != null) {
      SchedulerBinding.instance.removeTimingsCallback(callback);
      _timingsCallback = null;
    }
    _reportTimer?.cancel();
    _reportTimer = null;
    _pending = null;
  }

  /// Whether a frame with these timings is slow for [budget].
  ///
  /// A frame is slow when its UI-thread work ([build]) or raster-thread work
  /// ([raster]) exceeds the budget. The frame's total span is deliberately
  /// not used: it includes time spent waiting for vsync, so on a display or
  /// simulator that refreshes slightly below 60 Hz every frame would exceed
  /// 16 ms and be reported.
  @visibleForTesting
  static bool isSlowFrame({
    required Duration build,
    required Duration raster,
    required Duration budget,
  }) =>
      build > budget || raster > budget;

  /// Processes a batch of frame timings (the `addTimingsCallback` hook).
  ///
  /// Slow frames are reported as at most one `ui.performance` breadcrumb per
  /// [reportInterval]: the first slow frame of a burst is reported at once,
  /// later ones in the same interval are aggregated into a single breadcrumb
  /// sent when the interval ends. This keeps continuous jank from flooding
  /// the breadcrumb buffer and evicting navigation, lifecycle and user
  /// breadcrumbs. Never throws.
  @visibleForTesting
  void handleFrameTimings(List<FrameTiming> timings) {
    try {
      final budget = _config.performance.slowOperationThreshold;
      for (final timing in timings) {
        if (isSlowFrame(
          build: timing.buildDuration,
          raster: timing.rasterDuration,
          budget: budget,
        )) {
          (_pending ??= _SlowFrameStats()).add(timing);
        }
      }
      if (_pending != null && _reportTimer == null) {
        _report();
        _reportTimer = Timer(reportInterval, _onIntervalEnd);
      }
    } catch (_) {
      // Performance monitoring must never destabilize the host app.
    }
  }

  void _onIntervalEnd() {
    _reportTimer = null;
    if (_pending == null) return;
    _report();
    _reportTimer = Timer(reportInterval, _onIntervalEnd);
  }

  void _report() {
    final stats = _pending;
    _pending = null;
    if (stats == null) return;
    try {
      _client.addBreadcrumb(
        stats.count == 1
            ? 'Slow frame detected'
            : 'Slow frames detected (${stats.count})',
        category: 'ui.performance',
        data: {
          'frames': stats.count,
          'duration_ms': stats.worstTotal.inMilliseconds,
          'build_ms': stats.worstBuild.inMilliseconds,
          'raster_ms': stats.worstRaster.inMilliseconds,
          'budget_ms':
              _config.performance.slowOperationThreshold.inMilliseconds,
        },
        level: BreadcrumbLevel.warning,
      );
    } catch (_) {
      // Never destabilize the host app.
    }
  }
}

/// Running totals for the slow frames of one report interval.
final class _SlowFrameStats {
  int count = 0;
  Duration worstBuild = Duration.zero;
  Duration worstRaster = Duration.zero;
  Duration worstTotal = Duration.zero;

  void add(FrameTiming timing) {
    count++;
    if (timing.buildDuration > worstBuild) worstBuild = timing.buildDuration;
    if (timing.rasterDuration > worstRaster) {
      worstRaster = timing.rasterDuration;
    }
    if (timing.totalSpan > worstTotal) worstTotal = timing.totalSpan;
  }
}
