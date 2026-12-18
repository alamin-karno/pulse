import 'dart:convert';

import 'package:meta/meta.dart';

import '../events/pulse_event.dart';
import 'pulse_transport.dart';

/// A [PulseTransport] that writes each event to the console instead of
/// sending it anywhere.
///
/// Useful during development, to see what Pulse captures before a real
/// transport is set up. Every event is reported as delivered.
///
/// Each event is printed as one summary line:
///
/// ```text
/// [Pulse] exception FormatException: Unexpected character (handled)
/// [Pulse] network GET https://api.example.com/cart → 200 (120 ms)
/// [Pulse] breadcrumb [info] navigation: /home → /cart
/// ```
///
/// Set [includeJson] to also print the full serialized event, indented.
///
/// By default lines go to `print`. In Flutter, pass `debugPrint` so long
/// lines aren't dropped by the platform log:
///
/// ```dart
/// PulseConfig(
///   dsn: '...',
///   transport: ConsoleTransport(output: debugPrint),
/// )
/// ```
///
/// Events reach the transport after sanitization, so redacted values are
/// printed as redacted.
@immutable
final class ConsoleTransport implements PulseTransport {
  /// Creates a [ConsoleTransport].
  ///
  /// [output] receives each line (defaults to `print`); [prefix] starts
  /// every summary line.
  const ConsoleTransport({
    this.output = print,
    this.includeJson = false,
    this.prefix = '[Pulse]',
  });

  /// Receives each printed line. Defaults to `print`.
  final void Function(String line) output;

  /// Whether to print the full serialized event after the summary line.
  final bool includeJson;

  /// Text at the start of every summary line.
  final String prefix;

  @override
  Future<PulseTransportResult> send(PulseEvent event) async {
    try {
      output('$prefix ${summarize(event)}');
      if (includeJson) {
        output(const JsonEncoder.withIndent('  ').convert(event.toJson()));
      }
    } on Object {
      // A failing output (or a non-JSON value in the event) must never reach
      // the app. The event is still reported as delivered: retrying would
      // fail the same way.
    }
    return PulseTransportResult.success;
  }

  @override
  Future<void> close() async {}

  /// The one-line summary printed for [event], without the [prefix].
  static String summarize(PulseEvent event) => switch (event) {
        final ErrorEvent e => 'error ${e.errorType}: ${_firstLine(e.message)}',
        final ExceptionEvent e => 'exception ${e.exceptionType}: '
            '${_firstLine(e.message)}${e.handled ? ' (handled)' : ''}',
        final BreadcrumbEvent e => 'breadcrumb [${e.level.name}] '
            '${e.category == null ? '' : '${e.category}: '}'
            '${_firstLine(e.message)}',
        final CustomEvent e => 'custom ${e.name}'
            '${e.properties.isEmpty ? '' : ' ${e.properties}'}',
        final NetworkEvent e => 'network ${e.method} ${e.url} → '
            '${e.statusCode ?? e.errorCategory ?? 'failed'} '
            '(${e.duration.inMilliseconds} ms)',
        final TransactionEvent e => 'transaction ${e.name} ${e.status} '
            '(${e.duration.inMilliseconds} ms, ${e.spans.length} spans)',
      };

  static String _firstLine(String text) {
    final newline = text.indexOf('\n');
    return newline < 0 ? text : '${text.substring(0, newline)} …';
  }
}
