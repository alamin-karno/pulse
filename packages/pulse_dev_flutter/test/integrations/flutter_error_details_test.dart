import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_dev_flutter/pulse_dev_flutter.dart';
import 'package:pulse_dev_flutter/src/integrations/flutter_error_integration.dart';
import 'package:pulse_dev_flutter/src/integrations/zone_error_integration.dart';
import 'package:pulse_dev_flutter/src/pulse_client.dart';

import '../helpers/test_helpers.dart';

class _Boom extends StatelessWidget {
  const _Boom();

  @override
  Widget build(BuildContext context) => throw StateError('build failed');
}

class _BadToString {
  @override
  String toString() => throw StateError('toString failed');
}

void main() {
  late CapturingTransport transport;
  late PulseClient client;

  PulseClient newClient() => PulseClient(
        config: PulseConfig(
          dsn: 'https://k@h.com/p',
          transport: transport,
          captureFlutterErrors: false,
          captureUnhandledErrors: false,
          captureAppLifecycle: false,
        ),
        context: const PulseContext(),
      );

  List<ExceptionEvent> exceptions() =>
      transport.captured.whereType<ExceptionEvent>().toList(growable: false);

  setUp(() {
    transport = CapturingTransport();
    client = newClient();
  });

  group('parseCulprit', () {
    test('splits widget and named location', () {
      final culprit = FlutterErrorIntegration.parseCulprit(
        'CartPage CartPage:file:///Users/jo/app/lib/cart_page.dart:42:7',
      );
      expect(culprit.widget, 'CartPage');
      expect(culprit.location, 'lib/cart_page.dart:42:7');
    });

    test('handles a location without a name and a keyed widget', () {
      final culprit = FlutterErrorIntegration.parseCulprit(
        "Row-[<'row'>] package:app/widgets/row.dart:3:9",
      );
      expect(culprit.widget, "Row-[<'row'>]");
      expect(culprit.location, 'package:app/widgets/row.dart:3:9');
    });

    test('keeps the text as the widget when there is no location', () {
      final culprit = FlutterErrorIntegration.parseCulprit('Column');
      expect(culprit.widget, 'Column');
      expect(culprit.location, isNull);
    });
  });

  group('relativeLocation', () {
    test('drops the absolute path before lib/ or test/', () {
      expect(
        FlutterErrorIntegration.relativeLocation(
            'file:///Users/jo/app/lib/a/b.dart:1:2'),
        'lib/a/b.dart:1:2',
      );
      expect(
        FlutterErrorIntegration.relativeLocation(
            'file:///home/ci/app/test/x_test.dart:5:1'),
        'test/x_test.dart:5:1',
      );
    });

    test('keeps package: URIs and shortens other file URIs', () {
      expect(
        FlutterErrorIntegration.relativeLocation('package:app/a.dart:1:2'),
        'package:app/a.dart:1:2',
      );
      expect(
        FlutterErrorIntegration.relativeLocation('file:///tmp/gen.dart:1:2'),
        'gen.dart:1:2',
      );
    });
  });

  group('describe', () {
    test('takes library and context, and marks the source', () {
      final details = FlutterErrorIntegration.describe(FlutterErrorDetails(
        exception: StateError('x'),
        library: 'widgets library',
        context: ErrorDescription('building CartPage(dirty)'),
      ));
      expect(details.source, PulseErrorSource.flutter);
      expect(details.library, 'widgets library');
      expect(details.context, 'building CartPage(dirty)');
      expect(details.widget, isNull);
      expect(details.silent, isFalse);
    });

    test('caps long context text', () {
      final details = FlutterErrorIntegration.describe(FlutterErrorDetails(
        exception: StateError('x'),
        context: ErrorDescription('building ${'W' * 500}'),
      ));
      expect(
          details.context!.length, FlutterErrorIntegration.maxTextLength + 1);
      expect(details.context, endsWith('…'));
    });
  });

  group('captured Flutter errors', () {
    testWidgets('a build error names the widget and its project location',
        (tester) async {
      final integration = FlutterErrorIntegration(client)..install();
      addTearDown(integration.uninstall);

      await tester.pumpWidget(const _Boom());
      expect(tester.takeException(), isA<StateError>());
      await tester.pump();

      final details = exceptions().single.details!;
      expect(details.source, PulseErrorSource.flutter);
      expect(details.library, 'widgets library');
      expect(details.context, startsWith('building _Boom'));
      expect(details.widget, '_Boom');
      expect(
        details.location,
        matches(RegExp(
            r'^test/integrations/flutter_error_details_test\.dart:\d+:\d+$')),
      );
      expect(exceptions().single.handled, isFalse);
    });

    test('a failing description still captures the error', () async {
      // Flutter's own reporter would also choke on the bad node; isolate ours.
      final original = FlutterError.onError;
      FlutterError.onError = (_) {};
      addTearDown(() => FlutterError.onError = original);
      final integration = FlutterErrorIntegration(client)..install();
      addTearDown(integration.uninstall);

      FlutterError.onError!(FlutterErrorDetails(
        exception: StateError('x'),
        context: DiagnosticsProperty<Object>('bad', _BadToString()),
      ));
      await Future<void>.delayed(Duration.zero);

      expect(
        exceptions().single.details,
        const PulseErrorDetails(source: PulseErrorSource.flutter),
      );
    });
  });

  group('silent errors', () {
    FlutterErrorDetails silentError() => const FlutterErrorDetails(
          exception: FormatException('bad image'),
          library: 'image resource service',
          silent: true,
        );

    test('become a warning breadcrumb by default', () async {
      final integration = FlutterErrorIntegration(client)..install();
      FlutterError.onError!(silentError());
      integration.uninstall();
      await Future<void>.delayed(Duration.zero);

      expect(exceptions(), isEmpty);
      final crumb = transport.captured.whereType<BreadcrumbEvent>().single;
      expect(crumb.category, 'flutter.error');
      expect(crumb.level, BreadcrumbLevel.warning);
      expect(crumb.message, 'Silent Flutter error: FormatException');
      expect(crumb.data, {
        'exception_type': 'FormatException',
        'message': 'FormatException: bad image',
        'library': 'image resource service',
      });
    });

    test('are captured with details.silent when configured', () async {
      final integration = FlutterErrorIntegration(
        client,
        silentErrors: PulseSilentErrorHandling.capture,
      )..install();
      FlutterError.onError!(silentError());
      integration.uninstall();
      await Future<void>.delayed(Duration.zero);

      expect(exceptions().single.details!.silent, isTrue);
    });

    test('are dropped when ignored', () async {
      final integration = FlutterErrorIntegration(
        client,
        silentErrors: PulseSilentErrorHandling.ignore,
      )..install();
      FlutterError.onError!(silentError());
      integration.uninstall();
      await Future<void>.delayed(Duration.zero);

      expect(transport.captured, isEmpty);
    });
  });

  test('zone errors carry source zone', () async {
    final done = Completer<void>();
    ZoneErrorIntegration.run(() {
      scheduleMicrotask(() {
        done.complete();
        throw StateError('async');
      });
    }, client);
    await done.future;
    await Future<void>.delayed(Duration.zero);

    expect(
      exceptions().single.details,
      const PulseErrorDetails(source: PulseErrorSource.zone),
    );
  });
}
