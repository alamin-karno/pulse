import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';
import 'package:pulse_dev_flutter/src/inspector/errors/error_groups.dart';
import 'package:pulse_dev_flutter/src/inspector/inspector_state.dart';
import 'package:pulse_dev_flutter/src/inspector/views/error_tab.dart';

const _appStack = '''
#0      StatelessElement.build (package:flutter/src/widgets/framework.dart:5799:49)
#1      CartPage.build (package:shop/cart_page.dart:42:7)
#2      main (file:///Users/jo/shop/lib/main.dart:10:3)
''';

var _seq = 0;

ExceptionEvent _exception({
  String type = 'StateError',
  String message = 'Bad state: x',
  String? stack = _appStack,
  PulseErrorDetails? details,
  String? route,
  int second = 0,
}) =>
    ExceptionEvent(
      id: 'x${_seq++}',
      timestamp: DateTime.utc(2026, 1, 1, 12, 0, second),
      sdkVersion: '1',
      appVersion: '1',
      environment: 'test',
      platform: 'test',
      context: PulseContext(route: route),
      exceptionType: type,
      message: message,
      breadcrumbs: const [],
      handled: false,
      stackTrace: stack == null ? null : StackTrace.fromString(stack),
      details: details,
    );

void main() {
  group('topUserFrameOf', () {
    test('skips Flutter and Dart frames', () {
      expect(topUserFrameOf(_appStack),
          'CartPage.build (package:shop/cart_page.dart:42)');
    });

    test('shortens file URIs to the project path', () {
      expect(
        topUserFrameOf(
            '#0      main (file:///Users/jo/shop/lib/main.dart:10:3)'),
        'main (lib/main.dart:10)',
      );
    });

    test('reads package:stack_trace / web style frames', () {
      expect(
        topUserFrameOf(
          'dart:async  zone.dart 12:3  _rootRun\n'
          'package:shop/cart_page.dart 42:7  CartPage.build',
        ),
        'CartPage.build (package:shop/cart_page.dart:42)',
      );
    });

    test('returns null when there is no app frame', () {
      expect(
        topUserFrameOf('#0      foo (dart:async/zone.dart:1:1)'),
        isNull,
      );
      expect(topUserFrameOf(null), isNull);
    });
  });

  group('groupErrors', () {
    test('groups same type and origin, newest first, with counts', () {
      final groups = groupErrors([
        _exception(message: 'Bad state: a', second: 1),
        _exception(type: 'FormatException', second: 2),
        _exception(message: 'Bad state: b', second: 3),
        _exception(second: 4),
      ]);

      expect(groups.map((g) => (g.type, g.count)), [
        ('StateError', 3),
        ('FormatException', 1),
      ]);
      expect(groups.first.latest.timestamp.second, 4);
      expect(groups.first.topUserFrame,
          'CartPage.build (package:shop/cart_page.dart:42)');
    });

    test('falls back to the widget location, then the message', () {
      const at = PulseErrorDetails(location: 'lib/a.dart:1:1');
      final groups = groupErrors([
        _exception(stack: null, details: at),
        _exception(stack: null, details: at),
        _exception(stack: null, message: 'one'),
        _exception(stack: null, message: 'two'),
      ]);

      expect(groups.map((g) => g.count), [2, 1, 1]);
    });

    test('ignores events that are not errors', () {
      expect(groupErrors([]), isEmpty);
    });
  });

  group('ErrorTab', () {
    setUp(() => InspectorState.instance.clear());
    tearDown(() => InspectorState.instance.clear());

    testWidgets('shows one row per group with ×N, widget and route',
        (tester) async {
      const details = PulseErrorDetails(
        source: PulseErrorSource.flutter,
        widget: 'CartPage',
        location: 'lib/cart_page.dart:42:7',
      );
      for (var i = 0; i < 3; i++) {
        InspectorState.instance.onEvent(
          _exception(details: details, route: '/cart', second: i),
        );
      }
      InspectorState.instance.onEvent(
        _exception(type: 'FormatException', stack: null, second: 9),
      );

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ErrorTab())),
      );

      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.text('×3'), findsOneWidget);
      expect(
        find.text('CartPage · lib/cart_page.dart:42:7 · /cart'),
        findsOneWidget,
      );
      expect(find.text('FormatException'), findsOneWidget);
    });
  });
}
