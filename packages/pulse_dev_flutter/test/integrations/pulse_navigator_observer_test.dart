import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';

import '../helpers/test_helpers.dart';

void main() {
  late CapturingTransport transport;

  setUp(() async {
    Pulse.reset();
    transport = CapturingTransport();
    await Pulse.initialize(testConfig(transport: transport));
  });
  tearDown(Pulse.reset);

  List<BreadcrumbEvent> navCrumbs() => transport.captured
      .whereType<BreadcrumbEvent>()
      .where((b) => b.category == 'navigation')
      .toList();

  Future<GlobalKey<NavigatorState>> pumpApp(
    WidgetTester tester, {
    PulseNavigatorObserver? observer,
  }) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      navigatorObservers: [observer ?? PulseNavigatorObserver()],
      initialRoute: '/',
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => Text('page ${settings.name}'),
      ),
    ));
    return key;
  }

  testWidgets('push and pop record breadcrumbs and track current route',
      (tester) async {
    final nav = await pumpApp(tester);
    expect(Pulse.currentRoute, '/');

    nav.currentState!.pushNamed('/cart');
    await tester.pumpAndSettle();
    expect(Pulse.currentRoute, '/cart');

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump();
    expect(Pulse.currentRoute, '/');

    final crumbs = navCrumbs();
    final push = crumbs.firstWhere((b) => b.data!['to'] == '/cart');
    expect(push.data, {'action': 'push', 'from': '/', 'to': '/cart'});
    expect(push.message, 'push /cart');
    final pop = crumbs.last;
    expect(pop.data, {'action': 'pop', 'from': '/cart', 'to': '/'});
    expect(pop.message, 'pop /cart');
  });

  testWidgets('pushReplacement updates the current route', (tester) async {
    final nav = await pumpApp(tester);
    nav.currentState!.pushReplacementNamed('/home');
    await tester.pumpAndSettle();
    expect(Pulse.currentRoute, '/home');
    final replace = navCrumbs().last;
    expect(replace.message, 'replace /home');
    expect(replace.data, {'action': 'replace', 'from': '/', 'to': '/home'});
  });

  testWidgets('dialogs are marked popup and keep the current route',
      (tester) async {
    final nav = await pumpApp(tester);
    unawaited(showDialog<void>(
      context: nav.currentContext!,
      routeSettings: const RouteSettings(name: 'confirm'),
      builder: (_) => const Text('dialog'),
    ));
    await tester.pumpAndSettle();
    await tester.pump();

    expect(Pulse.currentRoute, '/');
    final crumb = navCrumbs().last;
    expect(crumb.data!['to'], 'confirm');
    expect(crumb.data!['popup'], isTrue);
  });

  testWidgets('errors carry the current route', (tester) async {
    final nav = await pumpApp(tester);
    nav.currentState!.pushNamed('/checkout');
    await tester.pumpAndSettle();

    Pulse.captureException(Exception('boom'));
    await tester.pump();

    final error = transport.captured.whereType<ExceptionEvent>().single;
    expect(error.context.route, '/checkout');
    expect(error.toJson()['context']['route'], '/checkout');
  });

  testWidgets('routeNameExtractor overrides the name', (tester) async {
    await pumpApp(
      tester,
      observer: PulseNavigatorObserver(
        routeNameExtractor: (r) => 'Screen(${r.settings.name})',
      ),
    );
    expect(Pulse.currentRoute, 'Screen(/)');
  });

  testWidgets('is a safe no-op before initialize', (tester) async {
    Pulse.reset();
    final nav = await pumpApp(tester);
    nav.currentState!.pushNamed('/x');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(Pulse.currentRoute, isNull);
  });
}
