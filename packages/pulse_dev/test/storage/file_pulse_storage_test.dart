@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:pulse_dev/pulse_dev.dart';
import 'package:test/test.dart';

import '../helpers/event_factory.dart';

/// A logger that records messages so tests can assert on reported failures.
final class _RecordingLogger implements PulseLogger {
  final List<(PulseLogLevel, String)> messages = [];

  @override
  void log(
    PulseLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      messages.add((level, message));
}

/// A transport whose result can be switched between success and a
/// retryable failure.
final class _SwitchableTransport implements PulseTransport {
  final List<PulseEvent> sent = [];
  bool online = true;

  @override
  Future<PulseTransportResult> send(PulseEvent event) async {
    if (!online) return PulseTransportResult.retryableFailure;
    sent.add(event);
    return PulseTransportResult.success;
  }

  @override
  Future<void> close() async {}
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pulse_storage_test_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  FilePulseStorage storage({int maxBytes = 1024 * 1024, PulseLogger? logger}) =>
      FilePulseStorage(
        directory: dir.path,
        maxBytes: maxBytes,
        logger: logger ?? const NoOpLogger(),
      );

  File eventsFile() => File('${dir.path}/pulse_events.jsonl');

  List<String> fileLines() => eventsFile()
      .readAsLinesSync()
      .where((line) => line.trim().isNotEmpty)
      .toList();

  test('is supported on the VM', () {
    expect(FilePulseStorage.isSupported, isTrue);
  });

  test('starts empty and creates no file until something is stored', () async {
    final s = storage();
    expect(await s.retrieveAll(), isEmpty);
    expect(eventsFile().existsSync(), isFalse);
  });

  test('stored events survive a new instance (an app restart)', () async {
    final first = storage();
    final events = [
      EventFactory.errorEvent(
        stackTrace: StackTrace.current,
        breadcrumbs: [EventFactory.breadcrumbEvent()],
      ),
      EventFactory.customEvent(properties: {'n': 1}),
      EventFactory.networkEvent(requestHeaders: {'accept': '*/*'}),
    ];
    for (final e in events) {
      await first.store(e);
    }
    expect(fileLines(), hasLength(3));

    final restored = await storage().retrieveAll();
    expect(restored.map((e) => e.id), events.map((e) => e.id));
    expect(
      restored.map((e) => e.toJson()).toList(),
      events.map((e) => e.toJson()).toList(),
    );
  });

  test('creates a missing directory on first write', () async {
    final nested = '${dir.path}/a/b';
    final s = FilePulseStorage(directory: nested);
    await s.store(EventFactory.customEvent());
    expect(File('$nested/pulse_events.jsonl').existsSync(), isTrue);
  });

  test('uses a custom file name', () async {
    final s = FilePulseStorage(directory: dir.path, fileName: 'queue.jsonl');
    await s.store(EventFactory.customEvent());
    expect(File('${dir.path}/queue.jsonl').existsSync(), isTrue);
    expect(s.path, endsWith('queue.jsonl'));
  });

  test('delete removes the event from memory and from disk', () async {
    final s = storage();
    final a = EventFactory.customEvent(name: 'a');
    final b = EventFactory.customEvent(name: 'b');
    await s.store(a);
    await s.store(b);

    await s.delete(a.id);
    expect((await s.retrieveAll()).map((e) => e.id), [b.id]);
    expect((await storage().retrieveAll()).map((e) => e.id), [b.id]);

    await s.delete('missing-id'); // no-op
    expect(await s.retrieveAll(), hasLength(1));
  });

  test('deleting the last event removes the file', () async {
    final s = storage();
    final a = EventFactory.customEvent();
    await s.store(a);
    await s.delete(a.id);
    expect(eventsFile().existsSync(), isFalse);
  });

  test('clear removes everything', () async {
    final s = storage();
    await s.store(EventFactory.customEvent());
    await s.store(EventFactory.customEvent());
    await s.clear();
    expect(await s.retrieveAll(), isEmpty);
    expect(eventsFile().existsSync(), isFalse);
    expect(await storage().retrieveAll(), isEmpty);
  });

  test('skips unreadable lines and rewrites the file without them', () async {
    final good = EventFactory.customEvent(name: 'good');
    final unknownType = EventFactory.customEvent().toJson()..['type'] = 'x';
    final truncated = jsonEncode(EventFactory.errorEvent().toJson());
    eventsFile().writeAsStringSync([
      jsonEncode(good.toJson()),
      'not json at all',
      jsonEncode(unknownType),
      '',
      '[1, 2, 3]',
      truncated.substring(0, truncated.length ~/ 2), // a write cut short
    ].join('\n'));

    final logger = _RecordingLogger();
    final restored = await storage(logger: logger).retrieveAll();
    expect(restored.map((e) => e.id), [good.id]);
    expect(fileLines(), [jsonEncode(good.toJson())]);
    expect(
      logger.messages.any((m) => m.$2.contains('Skipped 4 unreadable')),
      isTrue,
    );
  });

  test('keeps only the first copy of a duplicated event id', () async {
    final event = EventFactory.customEvent();
    final line = jsonEncode(event.toJson());
    eventsFile().writeAsStringSync('$line\n$line\n');
    expect(await storage().retrieveAll(), hasLength(1));
    expect(fileLines(), hasLength(1));
  });

  test('drops the oldest events to stay under maxBytes', () async {
    final events = [
      for (var i = 0; i < 5; i++) EventFactory.customEvent(name: 'e$i'),
    ];
    final lineBytes = utf8.encode('${jsonEncode(events[0].toJson())}\n').length;
    final logger = _RecordingLogger();
    // Room for three events.
    final s = storage(maxBytes: lineBytes * 3 + 2, logger: logger);
    for (final e in events) {
      await s.store(e);
    }

    final kept = await s.retrieveAll();
    expect(kept.map((e) => (e as CustomEvent).name), ['e2', 'e3', 'e4']);
    expect(fileLines(), hasLength(3));
    expect(eventsFile().lengthSync(), lessThanOrEqualTo(lineBytes * 3 + 2));
    expect(
      logger.messages.where((m) => m.$1 == PulseLogLevel.warning),
      isNotEmpty,
    );
  });

  test('always keeps the newest event, even if it alone is too big', () async {
    final s = storage(maxBytes: 10);
    await s.store(EventFactory.customEvent(name: 'old'));
    final big = EventFactory.customEvent(properties: {'blob': 'x' * 500});
    await s.store(big);
    expect((await s.retrieveAll()).map((e) => e.id), [big.id]);
  });

  test('trims an oversized file on load', () async {
    final events = [
      for (var i = 0; i < 4; i++) EventFactory.customEvent(name: 'e$i'),
    ];
    eventsFile().writeAsStringSync(
      events.map((e) => '${jsonEncode(e.toJson())}\n').join(),
    );
    final lineBytes = utf8.encode('${jsonEncode(events[0].toJson())}\n').length;
    final kept = await storage(maxBytes: lineBytes * 2 + 2).retrieveAll();
    expect(kept.map((e) => (e as CustomEvent).name), ['e2', 'e3']);
    expect(fileLines(), hasLength(2));
  });

  test('keeps an event that is not JSON-serializable in memory only', () async {
    final s = storage();
    final odd = EventFactory.customEvent(properties: {'when': DateTime(2024)});
    final normal = EventFactory.customEvent();
    await s.store(odd);
    await s.store(normal);

    expect(await s.retrieveAll(), hasLength(2));
    expect(fileLines(), [jsonEncode(normal.toJson())]);

    await s.delete(odd.id);
    expect((await s.retrieveAll()).map((e) => e.id), [normal.id]);
  });

  test('never throws when the directory cannot be written', () async {
    // A regular file where the directory should be.
    final blocker = File('${dir.path}/blocked')..writeAsStringSync('x');
    final logger = _RecordingLogger();
    final s = FilePulseStorage(directory: blocker.path, logger: logger);
    final event = EventFactory.customEvent();

    await s.store(event);
    expect((await s.retrieveAll()).map((e) => e.id), [event.id]);
    await s.delete(event.id);
    await s.clear();
    expect(await s.retrieveAll(), isEmpty);
    expect(
      logger.messages.where((m) => m.$1 == PulseLogLevel.error),
      isNotEmpty,
    );
  });

  test('concurrent stores are all kept, in order', () async {
    final s = storage();
    final events = [
      for (var i = 0; i < 40; i++) EventFactory.customEvent(name: 'e$i'),
    ];
    await Future.wait(events.map(s.store));
    expect((await s.retrieveAll()).map((e) => e.id), events.map((e) => e.id));
    expect(
      (await storage().retrieveAll()).map((e) => e.id),
      events.map((e) => e.id),
    );
  });

  group('with EventQueue', () {
    test('events kept while offline are sent after a restart', () async {
      final transport = _SwitchableTransport()..online = false;
      final firstRun = EventQueue(
        storage: storage(),
        transport: transport,
        logger: const NoOpLogger(),
        clock: const SystemClock(),
      );
      final event = EventFactory.errorEvent();
      await firstRun.enqueue(event);
      await _settle();
      expect(transport.sent, isEmpty);
      expect(fileLines(), hasLength(1));

      // Next launch: network is back. Nothing new is captured.
      transport.online = true;
      final secondRun = EventQueue(
        storage: storage(),
        transport: transport,
        logger: const NoOpLogger(),
        clock: const SystemClock(),
      )..flushStored();
      await _settle();

      expect(transport.sent.map((e) => e.id), [event.id]);
      expect(eventsFile().existsSync(), isFalse);
      await secondRun.close();
    });

    test('EventPipeline.fromConfig sends stored events at startup', () async {
      final event = EventFactory.customEvent();
      await storage().store(event);

      final transport = CapturingTransport();
      final pipeline = EventPipeline.fromConfig(
        PulseConfig(
          dsn: 'test',
          transport: transport,
          storage: storage(),
        ),
      );
      await _settle();

      expect(transport.captured.map((e) => e.id), [event.id]);
      await pipeline.close();
    });
  });
}
