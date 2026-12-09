import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import '../helpers/event_factory.dart';

void main() {
  const full = PulseErrorDetails(
    source: PulseErrorSource.flutter,
    library: 'widgets library',
    context: 'building CartPage(dirty)',
    widget: 'CartPage',
    location: 'lib/cart_page.dart:42:7',
    silent: true,
  );

  group('PulseErrorDetails', () {
    test('toJson includes every set field', () {
      expect(full.toJson(), {
        'source': 'flutter',
        'library': 'widgets library',
        'context': 'building CartPage(dirty)',
        'widget': 'CartPage',
        'location': 'lib/cart_page.dart:42:7',
        'silent': true,
      });
    });

    test('toJson omits unset fields and silent: false', () {
      expect(
        const PulseErrorDetails(source: PulseErrorSource.zone).toJson(),
        {'source': 'zone'},
      );
      expect(const PulseErrorDetails().toJson(), isEmpty);
    });

    test('value equality', () {
      expect(
        const PulseErrorDetails(widget: 'A', location: 'lib/a.dart:1:1'),
        const PulseErrorDetails(widget: 'A', location: 'lib/a.dart:1:1'),
      );
      expect(
        const PulseErrorDetails(widget: 'A'),
        isNot(const PulseErrorDetails(widget: 'B')),
      );
    });

    test('copyWithText replaces only context and widget', () {
      final copy = full.copyWithText(context: 'c', widget: 'w');
      expect(copy.context, 'c');
      expect(copy.widget, 'w');
      expect(copy.source, full.source);
      expect(copy.library, full.library);
      expect(copy.location, full.location);
      expect(copy.silent, isTrue);
    });
  });

  group('details on events', () {
    test('ExceptionEvent serializes details only when set', () {
      expect(
        EventFactory.exceptionEvent().toJson().containsKey('details'),
        isFalse,
      );
      expect(
        EventFactory.exceptionEvent(details: full).toJson()['details'],
        full.toJson(),
      );
    });

    test('ErrorEvent serializes details only when set', () {
      expect(
          EventFactory.errorEvent().toJson().containsKey('details'), isFalse);
      expect(
        EventFactory.errorEvent(details: full).toJson()['details'],
        full.toJson(),
      );
    });

    test(
        'details survive copyWithContext, copyWithBreadcrumbs, copyWithDetails',
        () {
      final exception = EventFactory.exceptionEvent(details: full);
      expect(exception.copyWithContext(const PulseContext()).details, full);
      expect(exception.copyWithBreadcrumbs(const []).details, full);
      expect(exception.copyWithDetails(null).details, isNull);
      expect(exception.copyWithDetails(null).handled, exception.handled);

      final error = EventFactory.errorEvent(details: full);
      expect(error.copyWithContext(const PulseContext()).details, full);
      expect(error.copyWithBreadcrumbs(const []).details, full);
      expect(error.copyWithDetails(null).details, isNull);
    });
  });
}
