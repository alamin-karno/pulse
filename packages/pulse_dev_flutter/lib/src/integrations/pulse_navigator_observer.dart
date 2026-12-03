import 'package:flutter/widgets.dart';
import 'package:pulse_dev/pulse_dev.dart';

import '../pulse.dart';

/// Extracts a display name for a [Route], or `null` to use the default.
typedef PulseRouteNameExtractor = String? Function(Route<dynamic> route);

/// A [NavigatorObserver] that records navigation as breadcrumbs and keeps
/// track of the current screen.
///
/// - Every push, pop, replace and remove becomes a `navigation` breadcrumb
///   titled after the route acted on (`push Cart`, `pop Cart`), with
///   `action`, `from` and `to` in its data.
/// - The name of the top-most [PageRoute] is set as the current route
///   (`Pulse.setCurrentRoute`), so every subsequent event — errors included —
///   carries `context.route`. Dialogs, bottom sheets and other popup routes
///   get breadcrumbs but don't change the current route.
///
/// ```dart
/// MaterialApp(
///   navigatorObservers: [PulseNavigatorObserver()],
/// )
/// ```
///
/// With `go_router`, pass it to `GoRouter(observers: [...])`.
///
/// Route names come from [RouteSettings.name]. Unnamed routes fall back to
/// their runtime type (e.g. `MaterialPageRoute<void>`); give routes a name,
/// or pass [routeNameExtractor], for readable breadcrumbs. Route
/// **arguments are never recorded**, as they often carry user data.
///
/// Calls before `Pulse.initialize` are no-ops, and the observer never throws.
class PulseNavigatorObserver extends NavigatorObserver {
  /// Creates a [PulseNavigatorObserver].
  ///
  /// [routeNameExtractor] can map a route to a custom name; returning `null`
  /// falls back to [RouteSettings.name], then the route's runtime type.
  PulseNavigatorObserver({this.routeNameExtractor});

  /// Optional custom route naming. See [PulseRouteNameExtractor].
  final PulseRouteNameExtractor? routeNameExtractor;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record('push', route, from: previousRoute, to: route);
    if (route is PageRoute) _setCurrent(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record('pop', route, from: route, to: previousRoute);
    if (route is PageRoute && previousRoute is PageRoute) {
      _setCurrent(previousRoute);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _record('replace', newRoute ?? oldRoute, from: oldRoute, to: newRoute);
    if (newRoute is PageRoute && (oldRoute == null || _isCurrent(oldRoute))) {
      _setCurrent(newRoute);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record('remove', route, from: route, to: previousRoute);
    if (route is PageRoute && previousRoute is PageRoute && _isCurrent(route)) {
      _setCurrent(previousRoute);
    }
  }

  /// The name used for [route] in breadcrumbs and as the current route.
  String nameOf(Route<dynamic> route) {
    try {
      return routeNameExtractor?.call(route) ??
          route.settings.name ??
          route.runtimeType.toString();
    } catch (_) {
      return route.runtimeType.toString();
    }
  }

  bool _isCurrent(Route<dynamic> route) => Pulse.currentRoute == nameOf(route);

  void _setCurrent(Route<dynamic> route) {
    try {
      Pulse.setCurrentRoute(nameOf(route));
    } catch (_) {
      // Never destabilize navigation.
    }
  }

  void _record(
    String action,
    Route<dynamic>? subject, {
    required Route<dynamic>? from,
    required Route<dynamic>? to,
  }) {
    try {
      final fromName = from == null ? null : nameOf(from);
      final toName = to == null ? null : nameOf(to);
      // Title names the route acted on: `push Cart`, `pop Cart`,
      // `replace Home`, `remove Login`. `from`/`to` carry the direction.
      final subjectName = subject == null ? null : nameOf(subject);
      Pulse.addBreadcrumb(
        '$action ${subjectName ?? toName ?? fromName ?? ''}'.trim(),
        category: 'navigation',
        data: {
          'action': action,
          if (fromName != null) 'from': fromName,
          if (toName != null) 'to': toName,
          if (subject != null && subject is! PageRoute) 'popup': true,
        },
        level: BreadcrumbLevel.info,
      );
    } catch (_) {
      // Never destabilize navigation.
    }
  }
}
