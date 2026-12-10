import 'package:meta/meta.dart';
import 'package:pulse_dev/pulse_dev.dart';

/// A parsed network search query for the Debug Inspector.
///
/// Space-separated terms, all of which must match (AND):
///
/// | Term            | Matches                                              |
/// |-----------------|------------------------------------------------------|
/// | `word`          | method, URL or status contains `word` (any case)     |
/// | `status:4xx`    | status class (`2xx`, `3xx`, `4xx`, `5xx`)            |
/// | `status:404`    | exact status code                                    |
/// | `status:>=400`  | status comparison (`>`, `>=`, `<`, `<=`)             |
/// | `status:error`  | failed requests (no response, or not successful)     |
/// | `method:post`   | HTTP method                                          |
/// | `host:api`      | host contains `api`                                  |
/// | `ms:>500`       | duration comparison in milliseconds                  |
/// | `-term`         | negates any of the above                             |
///
/// Unknown `key:value` terms, or terms with an invalid value, are treated as
/// plain text so a typo never hides everything unexpectedly.
@immutable
final class NetworkFilter {
  const NetworkFilter._(this._terms);

  /// Parses [query]. An empty or blank query matches every event.
  factory NetworkFilter.parse(String query) {
    final terms = <_Term>[];
    for (final raw in query.trim().split(RegExp(r'\s+'))) {
      if (raw.isEmpty) continue;
      var token = raw;
      var negate = false;
      if (token.length > 1 && token.startsWith('-')) {
        negate = true;
        token = token.substring(1);
      }
      terms.add(_Term(_predicateFor(token), negate: negate));
    }
    return NetworkFilter._(terms);
  }

  final List<_Term> _terms;

  /// Whether this filter has no terms (matches everything).
  bool get isEmpty => _terms.isEmpty;

  /// Whether [event] satisfies every term.
  bool matches(NetworkEvent event) =>
      _terms.every((t) => t.predicate(event) != t.negate);

  /// Returns the events in [events] that match, preserving order.
  List<NetworkEvent> apply(List<NetworkEvent> events) =>
      isEmpty ? events : events.where(matches).toList(growable: false);

  static bool Function(NetworkEvent) _predicateFor(String token) {
    final colon = token.indexOf(':');
    if (colon > 0 && colon < token.length - 1) {
      final key = token.substring(0, colon).toLowerCase();
      final value = token.substring(colon + 1).toLowerCase();
      final keyed = switch (key) {
        'status' => _statusPredicate(value),
        'method' => (NetworkEvent e) => e.method.toLowerCase() == value,
        'host' => (NetworkEvent e) =>
            (Uri.tryParse(e.url)?.host.toLowerCase() ?? '').contains(value),
        'ms' => _compare(value, (e) => e.duration.inMilliseconds),
        _ => null,
      };
      if (keyed != null) return keyed;
    }
    final needle = token.toLowerCase();
    return (e) => '${e.method} ${e.url} ${e.statusCode ?? ''}'
        .toLowerCase()
        .contains(needle);
  }

  static bool Function(NetworkEvent)? _statusPredicate(String value) {
    if (value == 'error' || value == 'failed') {
      return (e) => !e.success || (e.statusCode ?? 0) >= 400;
    }
    final cls = RegExp(r'^([1-5])xx$').firstMatch(value);
    if (cls != null) {
      final hundreds = int.parse(cls.group(1)!);
      return (e) => e.statusCode != null && e.statusCode! ~/ 100 == hundreds;
    }
    final exact = int.tryParse(value);
    if (exact != null) return (e) => e.statusCode == exact;
    final cmp = _compare(value, (e) => e.statusCode);
    return cmp;
  }

  /// Builds a numeric comparison (`>N`, `>=N`, `<N`, `<=N`, `=N`, `N`).
  static bool Function(NetworkEvent)? _compare(
    String value,
    int? Function(NetworkEvent) read,
  ) {
    final m = RegExp(r'^(>=|<=|>|<|=)?(\d+)$').firstMatch(value);
    if (m == null) return null;
    final op = m.group(1) ?? '=';
    final n = int.parse(m.group(2)!);
    return (e) {
      final v = read(e);
      if (v == null) return false;
      return switch (op) {
        '>' => v > n,
        '>=' => v >= n,
        '<' => v < n,
        '<=' => v <= n,
        _ => v == n,
      };
    };
  }
}

final class _Term {
  const _Term(this.predicate, {required this.negate});
  final bool Function(NetworkEvent) predicate;
  final bool negate;
}
