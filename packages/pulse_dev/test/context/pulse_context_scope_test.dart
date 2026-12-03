import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import '../helpers/event_factory.dart';

void main() {
  group('PulseContext scope', () {
    const base = PulseContext(osName: 'TestOS', locale: 'en_US');

    test('omits empty scope fields from JSON', () {
      final json = base.toJson();
      expect(json.containsKey('tags'), isFalse);
      expect(json.containsKey('user'), isFalse);
      expect(json.containsKey('route'), isFalse);
    });

    test('copyWithScope keeps device fields and serializes scope', () {
      final scoped = base.copyWithScope(
        tags: const {'flavor': 'staging'},
        user: const PulseUser(id: 'u1', data: {'plan': 'pro'}),
        route: '/cart',
      );

      expect(scoped.osName, 'TestOS');
      expect(scoped.locale, 'en_US');
      expect(scoped.toJson(), {
        'os_name': 'TestOS',
        'locale': 'en_US',
        'tags': {'flavor': 'staging'},
        'user': {
          'id': 'u1',
          'data': {'plan': 'pro'},
        },
        'route': '/cart',
      });
    });

    test('copyWithScope with nulls clears user and route', () {
      final scoped = base.copyWithScope(
        tags: const {'a': 'b'},
        user: const PulseUser(id: 'u1'),
        route: '/x',
      ).copyWithScope(tags: const {}, user: null, route: null);

      expect(scoped.user, isNull);
      expect(scoped.route, isNull);
      expect(scoped.tags, isEmpty);
    });

    test('equality includes user and route', () {
      final a = base.copyWithScope(tags: const {}, user: null, route: '/a');
      final b = base.copyWithScope(tags: const {}, user: null, route: '/b');
      expect(a == b, isFalse);
      expect(
        a == base.copyWithScope(tags: const {}, user: null, route: '/a'),
        isTrue,
      );
    });
  });

  group('PulseEvent.copyWithContext', () {
    test('replaces only the context', () {
      final event = EventFactory.customEvent(
        name: 'x',
        properties: {'k': 'v'},
      );
      const ctx = PulseContext(route: '/home');
      final copy = event.copyWithContext(ctx);

      expect(copy.context.route, '/home');
      expect(copy.id, event.id);
      expect(copy.name, 'x');
      expect(copy.properties, {'k': 'v'});
    });
  });
}
