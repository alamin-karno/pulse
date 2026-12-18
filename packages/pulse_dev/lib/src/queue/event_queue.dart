import 'dart:async';
import 'dart:math';

import '../events/pulse_event.dart';
import '../logging/pulse_logger.dart';
import '../storage/file_pulse_storage.dart' show FilePulseStorage;
import '../storage/pulse_storage.dart';
import '../transport/pulse_transport.dart';
import '../utils/clock.dart';

/// Manages offline queuing, persistence, and delivery of events.
///
/// Ensures events are saved locally and dispatched to the transport when
/// available. Applies exponential backoff on retryable transport failures,
/// and tries again by itself when the backoff ends.
///
/// When the queue is over `maxQueueSize`, standalone breadcrumbs are dropped
/// before other events (oldest first), so a burst of breadcrumbs while
/// offline cannot push out an error.
final class EventQueue {
  final PulseStorage _storage;
  final PulseTransport _transport;
  final PulseLogger _logger;
  final Clock _clock;
  final int _maxQueueSize;

  bool _isClosed = false;

  /// The flush in progress, if any.
  Future<void>? _running;

  /// Set when a flush was asked for while one was running, so that events
  /// stored after the running flush took its snapshot are not left behind.
  bool _flushAgain = false;

  /// Fires when the current backoff ends, to retry without waiting for the
  /// next captured event.
  Timer? _retryTimer;

  int _consecutiveFailures = 0;
  DateTime? _nextFlushAllowed;

  /// Creates an [EventQueue].
  EventQueue({
    required PulseStorage storage,
    required PulseTransport transport,
    required PulseLogger logger,
    required Clock clock,
    int maxQueueSize = 100,
  })  : _storage = storage,
        _transport = transport,
        _logger = logger,
        _clock = clock,
        _maxQueueSize = maxQueueSize;

  /// Adds [event] to storage and attempts to flush the queue.
  Future<void> enqueue(PulseEvent event) async {
    if (_isClosed) return;

    try {
      await _storage.store(event);

      // Enforce max queue size: drop breadcrumbs first, then the oldest
      // other events.
      final allEvents = await _storage.retrieveAll();
      if (allEvents.length > _maxQueueSize) {
        final excess = allEvents.length - _maxQueueSize;
        final victims = [
          ...allEvents.whereType<BreadcrumbEvent>(),
          ...allEvents.where((e) => e is! BreadcrumbEvent),
        ].take(excess);
        for (final victim in victims) {
          await _storage.delete(victim.id);
        }
        _logger.log(
          PulseLogLevel.warning,
          'Queue capacity exceeded. Dropped $excess events.',
        );
      }
    } catch (e, st) {
      _logger.log(
        PulseLogLevel.error,
        'Failed to store event in queue.',
        error: e,
        stackTrace: st,
      );
      return; // If we can't store, we just lose the event.
    }

    _triggerFlush();
  }

  /// Starts sending events already in storage, such as those a
  /// [FilePulseStorage] kept from a previous run.
  ///
  /// Returns immediately; sending happens in the background, as after
  /// [enqueue]. If a flush is already running, another one follows it. Does
  /// nothing if the queue is closed or backing off after a failure (the queue
  /// retries by itself when the backoff ends). Never throws.
  void flushStored() => _triggerFlush();

  void _triggerFlush() {
    if (_isClosed) return;
    if (_running != null) {
      _flushAgain = true;
      return;
    }

    // Check if we are currently backing off; the retry timer will flush.
    if (_isBackingOff) return;

    // Process asynchronously without blocking the caller
    unawaited(_startFlush());
  }

  bool get _isBackingOff =>
      _nextFlushAllowed != null && _clock.now().isBefore(_nextFlushAllowed!);

  Future<void> _startFlush({bool isClosing = false}) {
    final running = _flush(isClosing: isClosing);
    _running = running;
    return running.whenComplete(() {
      _running = null;
      if (_flushAgain) {
        _flushAgain = false;
        _triggerFlush();
      }
    });
  }

  Future<void> _flush({bool isClosing = false}) async {
    try {
      final events = await _storage.retrieveAll();
      if (events.isEmpty) {
        return;
      }

      for (final event in events) {
        if (_isClosed && !isClosing) break;

        PulseTransportResult result;
        try {
          result = await _transport.send(event);
        } catch (e, st) {
          // Transport violated contract and threw
          _logger.log(
            PulseLogLevel.error,
            'Transport threw an exception. Treating as retryable failure.',
            error: e,
            stackTrace: st,
          );
          result = PulseTransportResult.retryableFailure;
        }

        if (result == PulseTransportResult.success) {
          await _storage.delete(event.id);
          _consecutiveFailures = 0;
          _nextFlushAllowed = null;
        } else if (result == PulseTransportResult.permanentFailure) {
          _logger.log(
            PulseLogLevel.warning,
            'Permanent transport failure for event ${event.id}. Dropping.',
          );
          await _storage.delete(event.id);
        } else if (result == PulseTransportResult.retryableFailure) {
          _consecutiveFailures++;
          _applyBackoff();
          // Stop flushing this batch and wait for backoff
          break;
        }
      }
    } catch (e, st) {
      _logger.log(
        PulseLogLevel.error,
        'Internal queue flush error.',
        error: e,
        stackTrace: st,
      );
    }
  }

  void _applyBackoff() {
    // Base delay: 1 second. Max delay: 60 seconds.
    final delaySeconds = min(60, pow(2, _consecutiveFailures - 1)).toInt();
    final delay = Duration(seconds: delaySeconds);
    _nextFlushAllowed = _clock.now().add(delay);
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      _triggerFlush();
    });
    _logger.log(
      PulseLogLevel.debug,
      'Transport retryable failure. Backing off for $delaySeconds seconds.',
    );
  }

  /// Flushes pending events and closes the underlying transport.
  ///
  /// Waits for a flush already in progress first, so no event is sent twice.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    _flushAgain = false;

    // The running flush stops after its current send once it sees the queue
    // is closed; wait for it so the final flush does not resend that event.
    final running = _running;
    if (running != null) await running;

    // Attempt one last flush if not currently backing off
    if (!_isBackingOff) {
      await _startFlush(isClosing: true);
    }

    try {
      await _transport.close();
    } catch (e, st) {
      _logger.log(
        PulseLogLevel.error,
        'Transport threw while closing.',
        error: e,
        stackTrace: st,
      );
    }
  }
}
