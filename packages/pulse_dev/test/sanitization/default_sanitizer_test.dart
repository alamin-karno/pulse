import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import '../helpers/event_factory.dart';

void main() {
  late DefaultSanitizer sanitizer;

  setUp(() {
    sanitizer = const DefaultSanitizer();
  });

  group('DefaultSanitizer — CustomEvent properties', () {
    test('redacts exact sensitive keys', () {
      final event = EventFactory.customEvent(properties: {
        'password': 'secret123',
        'username': 'john',
      });

      final sanitized = sanitizer.sanitize(event) as CustomEvent;
      expect(sanitized.properties['password'], equals('[REDACTED]'));
      expect(sanitized.properties['username'], equals('john'));
    });

    test('redacts keys containing sensitive substrings (case-insensitive)', () {
      final event = EventFactory.customEvent(properties: {
        'auth_token': 'abc',
        'my_password_hash': 'xyz',
        'API_KEY': 'key123',
        'user_email': 'user@example.com',
      });

      final sanitized = sanitizer.sanitize(event) as CustomEvent;
      expect(sanitized.properties['auth_token'], equals('[REDACTED]'));
      expect(sanitized.properties['my_password_hash'], equals('[REDACTED]'));
      expect(sanitized.properties['API_KEY'], equals('[REDACTED]'));
      expect(sanitized.properties['user_email'], equals('user@example.com'));
    });

    test('redacts all known sensitive patterns', () {
      final sensitiveKeys = [
        'password',
        'passwd',
        'pwd',
        'secret',
        'token',
        'authorization',
        'auth',
        'api_key',
        'apikey',
        'private_key',
        'private',
        'credit_card',
        'card_number',
        'card_no',
        'cardnumber',
        'cvv',
        'cvc',
        'ssn',
        'social_security',
        'pin',
      ];

      for (final key in sensitiveKeys) {
        final event = EventFactory.customEvent(properties: {key: 'sensitive'});
        final sanitized = sanitizer.sanitize(event) as CustomEvent;
        expect(
          sanitized.properties[key],
          equals('[REDACTED]'),
          reason: 'Expected key "$key" to be redacted',
        );
      }
    });

    test('preserves non-sensitive properties unchanged', () {
      final event = EventFactory.customEvent(properties: {
        'amount': 99.99,
        'currency': 'USD',
        'screen': 'CartScreen',
        'item_count': 3,
      });

      final sanitized = sanitizer.sanitize(event) as CustomEvent;
      expect(sanitized.properties['amount'], equals(99.99));
      expect(sanitized.properties['currency'], equals('USD'));
      expect(sanitized.properties['screen'], equals('CartScreen'));
      expect(sanitized.properties['item_count'], equals(3));
    });

    test('redacts recursively in nested maps', () {
      final event = EventFactory.customEvent(properties: {
        'user': {
          'name': 'Alice',
          'password': 'secret',
          'preferences': {
            'token': 'nested-token',
            'theme': 'dark',
          },
        },
      });

      final sanitized = sanitizer.sanitize(event) as CustomEvent;
      final user = sanitized.properties['user'] as Map<String, dynamic>;
      expect(user['name'], equals('Alice'));
      expect(user['password'], equals('[REDACTED]'));

      final prefs = user['preferences'] as Map<String, dynamic>;
      expect(prefs['token'], equals('[REDACTED]'));
      expect(prefs['theme'], equals('dark'));
    });

    test('recursively redacts nested maps and lists', () {
      final event = EventFactory.customEvent(
        properties: {
          'user': {
            'api_key': '123',
            'details': {
              'ssn': '000',
              'safe': true,
            },
            'items': [
              'abc',
              {'Auth': 'secret'}
            ]
          },
        },
      );

      final sanitized = sanitizer.sanitize(event) as CustomEvent;
      final user = sanitized.properties['user'] as Map<String, dynamic>;
      final details = user['details'] as Map<String, dynamic>;
      final items = user['items'] as List<dynamic>;

      expect(user['api_key'], equals('[REDACTED]'));
      expect(details['ssn'], equals('[REDACTED]'));
      expect(details['safe'], isTrue);
      expect(items[0], equals('abc'));
      expect((items[1] as Map<String, dynamic>)['Auth'], equals('[REDACTED]'));
    });

    test('respects additionalRedactedKeys from config', () {
      const config = PulseSanitizationConfig(
        additionalRedactedKeys: {'custom_secret', 'employee_id'},
      );
      const sanitizer = DefaultSanitizer(config: config);

      final event = EventFactory.customEvent(
        properties: {
          'custom_secret': '123',
          'employee_id': '456',
          'public_id': '789',
        },
      );

      final sanitized = sanitizer.sanitize(event) as CustomEvent;

      expect(sanitized.properties['custom_secret'], equals('[REDACTED]'));
      expect(sanitized.properties['employee_id'], equals('[REDACTED]'));
      expect(sanitized.properties['public_id'], equals('789'));
    });

    test('applies string redaction patterns', () {
      final config = PulseSanitizationConfig(
        stringRedactionPatterns: [
          RegExp(r'\d{3}-\d{2}-\d{4}'), // SSN format
        ],
      );
      final sanitizer = DefaultSanitizer(config: config);

      final event = EventFactory.customEvent(
        properties: {
          'bio': 'My SSN is 123-45-6789 and I live here.',
        },
      );

      final sanitized = sanitizer.sanitize(event) as CustomEvent;

      expect(
        sanitized.properties['bio'],
        equals('My SSN is [REDACTED] and I live here.'),
      );
    });

    test('evaluates custom callbacks', () {
      final config = PulseSanitizationConfig(
        customCallbacks: [
          (String key, Object? value) {
            if (key == 'dynamic_field' && value == 'drop_me') {
              return 'custom_redaction';
            }
            return null; // Fallback to default logic
          }
        ],
      );
      final sanitizer = DefaultSanitizer(config: config);

      final event = EventFactory.customEvent(
        properties: {
          'dynamic_field': 'drop_me',
          'password': '123',
        },
      );

      final sanitized = sanitizer.sanitize(event) as CustomEvent;

      expect(sanitized.properties['dynamic_field'], equals('custom_redaction'));
      expect(sanitized.properties['password'], equals('[REDACTED]'));
    });

    test('sanitizeHeaders redacts configured headers', () {
      const config = PulseSanitizationConfig(
        redactedHeaders: {'authorization', 'x-custom-auth'},
      );
      const sanitizer = DefaultSanitizer(config: config);

      final headers = {
        'Authorization': 'Bearer 123',
        'X-Custom-Auth': 'Secret',
        'Content-Type': 'application/json',
      };

      final sanitized = sanitizer.sanitizeHeaders(headers);

      expect(sanitized['Authorization'], equals('[REDACTED]'));
      expect(sanitized['X-Custom-Auth'], equals('[REDACTED]'));
      expect(sanitized['Content-Type'], equals('application/json'));
    });

    test('returns ExceptionEvent and ErrorEvent unchanged', () {
      const sanitizer = DefaultSanitizer();
      final exceptionEvent = EventFactory.exceptionEvent();
      expect(sanitizer.sanitize(exceptionEvent), equals(exceptionEvent));

      final errorEvent = EventFactory.errorEvent();
      expect(sanitizer.sanitize(errorEvent), equals(errorEvent));
    });
  });

  group('DefaultSanitizer — scope and attached breadcrumbs', () {
    const scoped = PulseContext(
      osName: 'TestOS',
      tags: {'flavor': 'staging', 'auth_token': 'abc'},
      user: PulseUser(id: 'u1', data: {'plan': 'pro', 'password': 'p'}),
      route: '/cart',
    );

    test('redacts sensitive tag keys and user data on any event', () {
      final event = EventFactory.customEvent(context: scoped);
      final sanitized = sanitizer.sanitize(event);

      expect(sanitized.context.tags['flavor'], 'staging');
      expect(sanitized.context.tags['auth_token'], '[REDACTED]');
      expect(sanitized.context.user!.id, 'u1');
      expect(sanitized.context.user!.data['plan'], 'pro');
      expect(sanitized.context.user!.data['password'], '[REDACTED]');
      expect(sanitized.context.route, '/cart');
      expect(sanitized.context.osName, 'TestOS');
    });

    test('sanitizes breadcrumbs attached to an ErrorEvent', () {
      final crumb = EventFactory.breadcrumbEvent(
        data: {'token': 'secret', 'screen': 'Cart'},
        context: scoped,
      );
      final event = EventFactory.errorEvent(breadcrumbs: [crumb]);
      final sanitized = sanitizer.sanitize(event) as ErrorEvent;

      final out = sanitized.breadcrumbs.single;
      expect(out.data!['token'], '[REDACTED]');
      expect(out.data!['screen'], 'Cart');
      expect(out.context.tags['auth_token'], '[REDACTED]');
    });

    test('sanitizes breadcrumbs attached to an ExceptionEvent', () {
      final crumb = EventFactory.breadcrumbEvent(data: {'password': 'x'});
      final event = EventFactory.exceptionEvent(breadcrumbs: [crumb]);
      final sanitized = sanitizer.sanitize(event) as ExceptionEvent;

      expect(sanitized.breadcrumbs.single.data!['password'], '[REDACTED]');
    });
  });

  group('DefaultSanitizer — breadcrumb messages', () {
    test('applies string redaction patterns to the message', () {
      final sanitizer = DefaultSanitizer(
        config: PulseSanitizationConfig(
          stringRedactionPatterns: [RegExp(r'\b\d{16}\b')],
        ),
      );
      final event = EventFactory.breadcrumbEvent(
        message: 'charged card 4111111111111111',
        data: {'password': 'p'},
      );

      final out = sanitizer.sanitize(event) as BreadcrumbEvent;

      expect(out.message, 'charged card [REDACTED]');
      expect(out.data!['password'], '[REDACTED]');
      expect(event.message, 'charged card 4111111111111111');
    });

    test('sanitizes the message even when there is no data', () {
      final sanitizer = DefaultSanitizer(
        config: PulseSanitizationConfig(
          stringRedactionPatterns: [RegExp('secret-[a-z]+')],
        ),
      );
      final event = EventFactory.breadcrumbEvent(message: 'key secret-abc');

      final out = sanitizer.sanitize(event) as BreadcrumbEvent;

      expect(out.message, 'key [REDACTED]');
      expect(out.data, isNull);
    });

    test('key-based redaction does not touch message text', () {
      final event = EventFactory.breadcrumbEvent(message: 'password reset');
      expect(sanitizer.sanitize(event), same(event));
    });
  });

  group('DefaultSanitizer — error details', () {
    final patterns = DefaultSanitizer(
      config: PulseSanitizationConfig(
        stringRedactionPatterns: [RegExp(r'[\w.]+@[\w.]+')],
      ),
    );
    const details = PulseErrorDetails(
      source: PulseErrorSource.flutter,
      context: 'building Text("jo@example.com")',
      widget: 'Text("jo@example.com")',
      location: 'lib/profile.dart:9:3',
    );

    test('redacts context and widget text on exceptions', () {
      final event = EventFactory.exceptionEvent(details: details);
      final out = patterns.sanitize(event) as ExceptionEvent;

      expect(out.details!.context, 'building Text("[REDACTED]")');
      expect(out.details!.widget, 'Text("[REDACTED]")');
      expect(out.details!.location, 'lib/profile.dart:9:3');
      expect(out.details!.source, PulseErrorSource.flutter);
    });

    test('redacts context and widget text on errors', () {
      final event = EventFactory.errorEvent(details: details);
      final out = patterns.sanitize(event) as ErrorEvent;
      expect(out.details!.widget, 'Text("[REDACTED]")');
    });

    test('leaves events unchanged when nothing matches', () {
      final event = EventFactory.exceptionEvent(details: details);
      expect(sanitizer.sanitize(event), same(event));
    });
  });

  group('DefaultSanitizer — NetworkEvent', () {
    test('redacts the default sensitive headers case-insensitively', () {
      final event = EventFactory.networkEvent(
        requestHeaders: {
          'Authorization': 'Bearer abc',
          'cookie': 'sid=1',
          'X-API-KEY': 'k',
          'Content-Type': 'application/json',
        },
        responseHeaders: {'Set-Cookie': 'sid=2', 'Server': 'nginx'},
      );

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.requestHeaders, {
        'Authorization': '[REDACTED]',
        'cookie': '[REDACTED]',
        'X-API-KEY': '[REDACTED]',
        'Content-Type': 'application/json',
      });
      expect(out.responseHeaders, {
        'Set-Cookie': '[REDACTED]',
        'Server': 'nginx',
      });
    });

    test('redacts headers whose names match a sensitive key pattern', () {
      final event = EventFactory.networkEvent(requestHeaders: {
        'X-Auth-Token': 't',
        'Proxy-Authorization': 'Basic x',
        'X-Client-Secret': 's',
        'Accept': '*/*',
      });

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.requestHeaders!['X-Auth-Token'], '[REDACTED]');
      expect(out.requestHeaders!['Proxy-Authorization'], '[REDACTED]');
      expect(out.requestHeaders!['X-Client-Secret'], '[REDACTED]');
      expect(out.requestHeaders!['Accept'], '*/*');
    });

    test('honours configured redactedHeaders and redactedValue', () {
      const sanitizer = DefaultSanitizer(
        config: PulseSanitizationConfig(
          redactedHeaders: {'X-Tenant'},
          redactedValue: '***',
        ),
      );
      final event = EventFactory.networkEvent(requestHeaders: {
        'x-tenant': 'acme',
        'Authorization': 'Bearer abc',
      });

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.requestHeaders!['x-tenant'], '***');
      // Still caught by the sensitive key patterns.
      expect(out.requestHeaders!['Authorization'], '***');
    });

    test('redacts sensitive fields in map and list bodies, recursively', () {
      final event = EventFactory.networkEvent(
        requestBody: {
          'username': 'jo',
          'password': 'hunter2',
          'card': {'card_number': '4111', 'brand': 'visa'},
        },
        responseBody: [
          {'id': 1, 'access_token': 'a'},
        ],
      );

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.requestBody, {
        'username': 'jo',
        'password': '[REDACTED]',
        'card': {'card_number': '[REDACTED]', 'brand': 'visa'},
      });
      expect(out.responseBody, [
        {'id': 1, 'access_token': '[REDACTED]'},
      ]);
    });

    test('sanitizes maps that are not typed Map<String, dynamic>', () {
      final body = <dynamic, dynamic>{'token': 't', 'ok': true};
      final event = EventFactory.networkEvent(responseBody: body);

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.responseBody, {'token': '[REDACTED]', 'ok': true});
    });

    test('decodes, sanitizes and re-encodes JSON string bodies', () {
      final event = EventFactory.networkEvent(
        requestBody: '{"email": "a@b.c", "password": "hunter2"}',
        responseBody: ' [{"refresh_token": "r"}]',
      );

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.requestBody, '{"email":"a@b.c","password":"[REDACTED]"}');
      expect(out.responseBody, '[{"refresh_token":"[REDACTED]"}]');
    });

    test('keeps a JSON body byte-for-byte when nothing is redacted', () {
      const body = '{\n  "hello": "world"\n}';
      final event = EventFactory.networkEvent(responseBody: body);

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.responseBody, same(body));
    });

    test('redacts sensitive values in form-encoded bodies', () {
      final event = EventFactory.networkEvent(
        requestBody: 'grant_type=password&username=jo%40x.com'
            '&password=p%26ss&client_secret=s',
      );

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(
        out.requestBody,
        'grant_type=password&username=jo%40x.com'
        '&password=[REDACTED]&client_secret=[REDACTED]',
      );
    });

    test('applies string patterns to other text bodies', () {
      final sanitizer = DefaultSanitizer(
        config: PulseSanitizationConfig(
          stringRedactionPatterns: [RegExp(r'\d{4}-\d{4}-\d{4}-\d{4}')],
        ),
      );
      final event = EventFactory.networkEvent(
        requestBody: 'card 4111-1111-1111-1111 please',
        responseBody: '{not json: 4111-1111-1111-1111',
      );

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.requestBody, 'card [REDACTED] please');
      expect(out.responseBody, '{not json: [REDACTED]');
    });

    test('keeps every other field and leaves the original event unchanged', () {
      final event = EventFactory.networkEvent(
        requestHeaders: {'Authorization': 'Bearer abc'},
        requestBody: {'password': 'p'},
      );

      final out = sanitizer.sanitize(event) as NetworkEvent;

      expect(out.id, event.id);
      expect(out.method, event.method);
      expect(out.url, event.url);
      expect(out.statusCode, event.statusCode);
      expect(out.duration, event.duration);
      expect(out.requestSize, event.requestSize);
      expect(out.responseSize, event.responseSize);
      expect(out.context, event.context);
      expect(event.requestHeaders!['Authorization'], 'Bearer abc');
      expect(event.requestBody, {'password': 'p'});
    });

    test('returns the same event when nothing was captured', () {
      final event = EventFactory.networkEvent();
      expect(sanitizer.sanitize(event), same(event));
    });

    test('sanitized event serializes without secrets', () {
      final event = EventFactory.networkEvent(
        requestHeaders: {'Authorization': 'Bearer abc'},
        requestBody: '{"password":"hunter2"}',
      );

      final json = sanitizer.sanitize(event).toJson().toString();

      expect(json, isNot(contains('Bearer abc')));
      expect(json, isNot(contains('hunter2')));
    });
  });
}
