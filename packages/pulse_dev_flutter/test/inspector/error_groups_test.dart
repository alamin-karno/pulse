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
  String? fingerprint,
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
      fingerprint: fingerprint,
    );

void main() {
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

    test("uses the event's fingerprint when it has one", () {
      final groups = groupErrors([
        _exception(type: 'A', fingerprint: 'checkout', second: 1),
        _exception(type: 'B', fingerprint: 'checkout', second: 2),
        _exception(type: 'A', second: 3),
      ]);

      expect(groups.map((g) => (g.fingerprint, g.count)), [
        ('A|CartPage.build (package:shop/cart_page.dart:42)', 1),
        ('checkout', 2),
      ]);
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
