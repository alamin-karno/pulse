import 'dart:convert';

import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import '../helpers/event_factory.dart';

/// Encodes [event] to a JSON string and reads it back, as storage would.
PulseEvent roundTrip(PulseEvent event) => PulseEvent.fromJson(
      jsonDecode(jsonEncode(event.toJson())) as Map<String, dynamic>,
    );

/// Asserts that [event] survives a JSON round trip with every field intact.
void expectRoundTrip(PulseEvent event) {
  final restored = roundTrip(event);
  expect(restored.runtimeType, event.runtimeType);
  expect(restored.toJson(), equals(event.toJson()));
}

const _fullContext = PulseContext(
  deviceModel: 'Pixel 8',
  deviceManufacturer: 'Google',
  osName: 'android',
  osVersion: '14',
  appId: 'com.example.app',
  appName: 'Example',
  appVersion: '1.2.3',
  locale: 'en_US',
  extra: {
    'build': 42,
    'nested': {
      'list': [1, 'two', null],
    },
  },
  tags: {'flavor': 'staging'},
  user: PulseUser(
    id: 'u-1',
    email: 'user@example.com',
    username: 'user',
    data: {'plan': 'pro'},
  ),
  route: '/cart',
);

void main() {
  group('round trip', () {
    test('ErrorEvent keeps every field', () {
      final event = EventFactory.errorEvent(
        appVersion: '1.2.3',
        context: _fullContext,
        stackTrace: StackTrace.current,
        breadcrumbs: [
          EventFactory.breadcrumbEvent(data: {'k': 'v'}),
          EventFactory.breadcrumbEvent(level: BreadcrumbLevel.error),
        ],
        details: const PulseErrorDetails(
          source: PulseErrorSource.flutter,
          library: 'widgets library',
          context: 'building CartPage',
          widget: 'CartPage',
          location: 'lib/cart_page.dart:42:7',
          silent: true,
        ),
      );
      expectRoundTrip(event);

      final restored = roundTrip(event) as ErrorEvent;
      expect(restored.timestamp, event.timestamp);
      expect(restored.timestamp.isUtc, isTrue);
      expect(restored.stackTrace.toString(), event.stackTrace.toString());
      expect(restored.breadcrumbs, hasLength(2));
      expect(restored.breadcrumbs.last.level, BreadcrumbLevel.error);
      expect(restored.details, event.details);
      expect(restored.context, event.context);
      expect(restored.context.user?.data, {'plan': 'pro'});
    });

    test('ErrorEvent without optional fields', () {
      final event = EventFactory.errorEvent();
      expectRoundTrip(event);
      final restored = roundTrip(event) as ErrorEvent;
      expect(restored.stackTrace, isNull);
      expect(restored.details, isNull);
      expect(restored.appVersion, isNull);
      expect(restored.breadcrumbs, isEmpty);
    });

    test('ExceptionEvent keeps handled and details', () {
      final event = EventFactory.exceptionEvent(
        handled: false,
        stackTrace: StackTrace.current,
        breadcrumbs: [EventFactory.breadcrumbEvent()],
        details: const PulseErrorDetails(source: PulseErrorSource.zone),
      );
      expectRoundTrip(event);
      final restored = roundTrip(event) as ExceptionEvent;
      expect(restored.handled, isFalse);
      expect(restored.details?.source, PulseErrorSource.zone);
    });

    test('BreadcrumbEvent keeps level, category and data', () {
      for (final level in BreadcrumbLevel.values) {
        expectRoundTrip(
          EventFactory.breadcrumbEvent(
            level: level,
            data: {
              'n': 1,
              'list': [true, 2.5],
            },
          ),
        );
      }
      expectRoundTrip(EventFactory.breadcrumbEvent(category: null));
    });

    test('CustomEvent keeps properties', () {
      expectRoundTrip(
        EventFactory.customEvent(properties: {'amount': 99.99, 'ok': true}),
      );
      expectRoundTrip(EventFactory.customEvent());
    });

    test('NetworkEvent keeps headers, bodies and sizes', () {
      final event = EventFactory.networkEvent(
        requestHeaders: {'content-type': 'application/json'},
        responseHeaders: {'x-request-id': 'abc'},
        requestBody: {
          'q': 'search',
          'ids': [1, 2],
        },
        responseBody: '{"raw":"string body"}',
      );
      expectRoundTrip(event);
      final restored = roundTrip(event) as NetworkEvent;
      expect(restored, event);
      expect(restored.requestHeaders, {'content-type': 'application/json'});
      expect(restored.responseBody, '{"raw":"string body"}');
      expect(restored.duration, const Duration(milliseconds: 120));
    });

    test('NetworkEvent without a response', () {
      final event = EventFactory.networkEvent(statusCode: null);
      expectRoundTrip(event);
      expect((roundTrip(event) as NetworkEvent).statusCode, isNull);
    });

    test('TransactionEvent keeps spans', () {
      final start = DateTime.utc(2024, 6, 15, 12);
      final event = TransactionEvent(
        id: 'tx-1',
        timestamp: start,
        sdkVersion: kPulseSdkVersion,
        appVersion: null,
        environment: 'test',
        platform: PulsePlatform.dart,
        context: PulseContext.empty,
        name: 'load_dashboard',
        duration: const Duration(milliseconds: 350),
        status: 'error',
        spans: [
          PulseSpan(
            name: 'db.query',
            startTime: start,
            endTime: start.add(const Duration(milliseconds: 40)),
            duration: const Duration(milliseconds: 40),
          ),
          PulseSpan(name: 'ui.render', startTime: start, status: 'cancelled'),
        ],
      );
      expectRoundTrip(event);
      final restored = roundTrip(event) as TransactionEvent;
      expect(restored.spans, hasLength(2));
      expect(restored.spans.last.endTime, isNull);
      expect(restored.spans.last.status, 'cancelled');
    });

    test('keeps the stored sdk and schema versions', () {
      final json = EventFactory.customEvent().toJson()
        ..['sdk_version'] = '0.1.0'
        ..['schema_version'] = '1';
      final restored = PulseEvent.fromJson(json);
      expect(restored.sdkVersion, '0.1.0');
      expect(restored.schemaVersion, '1');
    });
  });

  group('fromJson leniency', () {
    test('accepts maps that are not Map<String, dynamic>', () {
      final json = <dynamic, dynamic>{
        ...EventFactory.customEvent(properties: {'a': 1}).toJson(),
      };
      final restored = PulseEvent.tryFromJson(json);
      expect(restored, isA<CustomEvent>());
      expect((restored! as CustomEvent).properties, {'a': 1});
    });

    test('reads whole-number doubles as integers', () {
      final json = EventFactory.networkEvent().toJson()
        ..['duration_ms'] = 120.0
        ..['status_code'] = 200.0;
      final restored = PulseEvent.fromJson(json) as NetworkEvent;
      expect(restored.duration, const Duration(milliseconds: 120));
      expect(restored.statusCode, 200);
    });

    test('an unknown breadcrumb level reads as info', () {
      final json = EventFactory.breadcrumbEvent().toJson()..['level'] = 'fatal';
      expect(
        (PulseEvent.fromJson(json) as BreadcrumbEvent).level,
        BreadcrumbLevel.info,
      );
    });

    test('an unknown error source reads as null', () {
      final json = EventFactory.errorEvent(
        details: const PulseErrorDetails(
          source: PulseErrorSource.flutter,
          widget: 'W',
        ),
      ).toJson();
      (json['details'] as Map<String, dynamic>)['source'] = 'isolate';
      final details = (PulseEvent.fromJson(json) as ErrorEvent).details!;
      expect(details.source, isNull);
      expect(details.widget, 'W');
    });

    test('missing optional fields take their defaults', () {
      final json = EventFactory.customEvent().toJson()
        ..remove('context')
        ..remove('schema_version')
        ..remove('properties');
      final restored = PulseEvent.fromJson(json) as CustomEvent;
      expect(restored.context, PulseContext.empty);
      expect(restored.schemaVersion, kPulseEventSchemaVersion);
      expect(restored.properties, isEmpty);
    });

    test('ignores unknown extra fields', () {
      final json = EventFactory.customEvent().toJson()..['future'] = 'x';
      expect(PulseEvent.fromJson(json), isA<CustomEvent>());
    });
  });

  group('fromJson rejects invalid input', () {
    test('unknown or missing type', () {
      final json = EventFactory.customEvent().toJson()..['type'] = 'metric';
      expect(() => PulseEvent.fromJson(json), throwsFormatException);
      json.remove('type');
      expect(() => PulseEvent.fromJson(json), throwsFormatException);
    });

    test('missing required field names the field', () {
      final json = EventFactory.errorEvent().toJson()..remove('message');
      expect(
        () => PulseEvent.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('"message"'),
          ),
        ),
      );
    });

    test('wrong field types', () {
      final cases = <Map<String, dynamic>>[
        EventFactory.errorEvent().toJson()..['timestamp'] = 'yesterday',
        EventFactory.errorEvent().toJson()..['id'] = 7,
        EventFactory.exceptionEvent().toJson()..['handled'] = 'yes',
        EventFactory.networkEvent().toJson()..['duration_ms'] = 1.5,
        EventFactory.networkEvent(requestHeaders: {'a': 'b'}).toJson()
          ..['request_headers'] = {'a': 1},
        EventFactory.errorEvent().toJson()..['breadcrumbs'] = 'none',
        EventFactory.errorEvent().toJson()..['breadcrumbs'] = [1],
        EventFactory.customEvent().toJson()..['context'] = 'ctx',
        EventFactory.customEvent().toJson()..['properties'] = [1],
      ];
      for (final json in cases) {
        expect(
          () => PulseEvent.fromJson(json),
          throwsFormatException,
          reason: '$json',
        );
      }
    });

    test('a subtype factory rejects another type', () {
      final json = EventFactory.customEvent().toJson();
      expect(() => ErrorEvent.fromJson(json), throwsFormatException);
    });
  });

  group('tryFromJson', () {
    test('returns the event for valid input', () {
      final event = EventFactory.errorEvent();
      expect(PulseEvent.tryFromJson(event.toJson()), event);
    });

    test('returns null instead of throwing', () {
      final invalid = <Object?>[
        null,
        'not json',
        42,
        <Object?>[],
        <String, dynamic>{},
        {'type': 'error'},
        EventFactory.customEvent().toJson()..['type'] = 'metric',
        EventFactory.errorEvent().toJson()..['timestamp'] = 3,
      ];
      for (final json in invalid) {
        expect(PulseEvent.tryFromJson(json), isNull, reason: '$json');
      }
    });
  });

  group('model fromJson', () {
    test('PulseContext round trip', () {
      final restored = PulseContext.fromJson(
        jsonDecode(jsonEncode(_fullContext.toJson())) as Map<String, dynamic>,
      );
      expect(restored, _fullContext);
      expect(restored.toJson(), _fullContext.toJson());
    });

    test('PulseContext.empty round trip', () {
      expect(PulseContext.fromJson(PulseContext.empty.toJson()),
          PulseContext.empty);
    });

    test('PulseUser round trip', () {
      const user = PulseUser(id: 'u', data: {'plan': 'pro'});
      final restored = PulseUser.fromJson(user.toJson());
      expect(restored, user);
      expect(restored.data, {'plan': 'pro'});
    });

    test('PulseErrorDetails round trip and defaults', () {
      const details = PulseErrorDetails(library: 'rendering library');
      expect(PulseErrorDetails.fromJson(details.toJson()), details);
      expect(
        PulseErrorDetails.fromJson(const {}),
        const PulseErrorDetails(),
      );
    });

    test('PulseSpan round trip', () {
      final span = PulseSpan(
        name: 'db.query',
        startTime: DateTime.utc(2024),
        duration: const Duration(milliseconds: 5),
      );
      expect(PulseSpan.fromJson(span.toJson()).toJson(), span.toJson());
    });
  });
}
