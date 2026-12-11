import 'dart:async';
import 'dart:convert';

import '../events/pulse_event.dart';
import '../logging/no_op_logger.dart';
import '../logging/pulse_logger.dart';
import 'file_backend.dart' as backend;
import 'pulse_storage.dart';

/// A [PulseStorage] that keeps queued events in a file, so events that
/// haven't been sent yet survive an app restart or crash.
///
/// Events are written as JSON Lines (one serialized event per line) to
/// [path], inside the `directory` you pass. Pulse doesn't pick the
/// directory: in a Flutter app, use one from `path_provider`, such as the
/// application support directory:
///
/// ```dart
/// final dir = await getApplicationSupportDirectory();
/// await Pulse.initialize(
///   PulseConfig(
///     dsn: '...',
///     transport: MyTransport(),
///     storage: FilePulseStorage(directory: '${dir.path}/pulse'),
///   ),
/// );
/// ```
///
/// ## Behaviour
///
/// - Events are stored after the sanitizer runs, so only redacted data
///   reaches the disk.
/// - The file is read once, on first use. Lines that can't be read back
///   (a write cut short by a crash, or a record from an incompatible SDK)
///   are skipped and removed.
/// - New events are appended. Deleting an event rewrites the file through
///   a temporary file and a rename, so a crash never leaves it half written.
/// - The file is kept under [maxBytes]: when it would grow past that, the
///   oldest events are dropped. The queue's own `maxQueueSize` limit on the
///   number of events still applies.
/// - Nothing throws. If the disk can't be read or written, events are kept
///   in memory for this run and the failure is reported to [logger].
///
/// ## Platforms
///
/// Works wherever `dart:io` is available (Android, iOS, macOS, Windows,
/// Linux, Dart VM). On the web there is no file system: [isSupported] is
/// `false` and this storage keeps events in memory only, like
/// [InMemoryPulseStorage].
///
/// Use one [FilePulseStorage] per file. Two instances, isolates or
/// processes writing the same file will overwrite each other's changes.
final class FilePulseStorage implements PulseStorage {
  /// Creates a storage that writes to [fileName] inside [directory].
  ///
  /// The directory is created on first write if it doesn't exist.
  /// [maxBytes] (default 1 MiB) caps the file's size; it must be positive.
  FilePulseStorage({
    required String directory,
    String fileName = 'pulse_events.jsonl',
    this.maxBytes = 1024 * 1024,
    this.logger = const NoOpLogger(),
  })  : assert(maxBytes > 0, 'maxBytes must be positive'),
        path = backend.joinPath(directory, fileName);

  /// Whether this platform has a file system. When `false` (on the web),
  /// events are kept in memory only.
  static bool get isSupported => backend.fileStorageSupported;

  /// The full path of the events file.
  final String path;

  /// The largest the events file may grow, in bytes. When storing an event
  /// would pass this, the oldest events are dropped first.
  final int maxBytes;

  /// Receives storage failures (unreadable file, failed write). Defaults to
  /// [NoOpLogger].
  final PulseLogger logger;

  /// Stored events, oldest first. `null` until the file has been read.
  List<_Entry>? _entries;

  /// Serializes operations so appends and rewrites never interleave.
  Future<void> _tail = Future<void>.value();

  @override
  Future<void> store(PulseEvent event) => _serial(() async {
        final entries = await _load();
        final line = _encode(event);
        entries.add(_Entry(event, line));
        if (line == null) return;

        if (_persistedBytes(entries) > maxBytes) {
          _dropOldest(entries);
          await _rewrite(entries);
        } else {
          await _guard('write event', () => backend.appendFileText(path, line));
        }
      });

  @override
  Future<List<PulseEvent>> retrieveAll() => _serial(() async {
        final entries = await _load();
        return List<PulseEvent>.unmodifiable(entries.map((e) => e.event));
      });

  @override
  Future<void> delete(String eventId) => _serial(() async {
        final entries = await _load();
        final index = entries.indexWhere((e) => e.event.id == eventId);
        if (index < 0) return;
        final removed = entries.removeAt(index);
        if (removed.line != null) await _rewrite(entries);
      });

  @override
  Future<void> clear() => _serial(() async {
        _entries = [];
        await _guard('clear events', () => backend.replaceFileText(path, ''));
      });

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Reads the file on first use; later calls return the cached entries.
  Future<List<_Entry>> _load() async {
    final cached = _entries;
    if (cached != null) return cached;

    final entries = <_Entry>[];
    _entries = entries;
    String? text;
    try {
      text = await backend.readFileText(path);
    } on Object catch (error, stackTrace) {
      logger.log(
        PulseLogLevel.error,
        'Could not read stored events from $path; starting empty.',
        error: error,
        stackTrace: stackTrace,
      );
      return entries;
    }
    if (text == null || text.isEmpty) return entries;

    var skipped = 0;
    final seen = <String>{};
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final event = _decode(line);
      if (event == null || !seen.add(event.id)) {
        skipped++;
        continue;
      }
      entries.add(_Entry(event, '$line\n'));
    }

    if (skipped > 0) {
      logger.log(
        PulseLogLevel.warning,
        'Skipped $skipped unreadable stored event(s) in $path.',
      );
    }
    if (skipped > 0 || _persistedBytes(entries) > maxBytes) {
      _dropOldest(entries);
      await _rewrite(entries);
    }
    return entries;
  }

  static PulseEvent? _decode(String line) {
    try {
      return PulseEvent.tryFromJson(jsonDecode(line));
    } on Object {
      return null;
    }
  }

  /// The event as one line of JSON, or `null` if it can't be encoded (for
  /// example, a property value that isn't JSON-serializable). Such events
  /// stay in memory for this run but aren't written to disk.
  String? _encode(PulseEvent event) {
    try {
      return '${jsonEncode(event.toJson())}\n';
    } on Object catch (error, stackTrace) {
      logger.log(
        PulseLogLevel.warning,
        'Event ${event.id} is not JSON-serializable; keeping it in memory '
        'only.',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Removes the oldest persisted events until the file fits [maxBytes],
  /// always keeping the newest event.
  void _dropOldest(List<_Entry> entries) {
    var total = _persistedBytes(entries);
    var dropped = 0;
    while (total > maxBytes) {
      final index = entries.indexWhere((e) => e.line != null);
      if (index < 0 || index == entries.length - 1) break;
      total -= entries.removeAt(index).bytes;
      dropped++;
    }
    if (dropped > 0) {
      logger.log(
        PulseLogLevel.warning,
        'Stored events exceeded $maxBytes bytes. Dropped $dropped oldest.',
      );
    }
  }

  Future<void> _rewrite(List<_Entry> entries) => _guard(
        'rewrite events',
        () => backend.replaceFileText(
          path,
          entries.map((e) => e.line ?? '').join(),
        ),
      );

  Future<void> _guard(String action, Future<void> Function() io) async {
    try {
      await io();
    } on Object catch (error, stackTrace) {
      logger.log(
        PulseLogLevel.error,
        'Could not $action in $path; events are kept in memory.',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static int _persistedBytes(List<_Entry> entries) =>
      entries.fold(0, (sum, e) => sum + e.bytes);
}

/// A stored event and its serialized line (`null` when kept in memory only).
final class _Entry {
  _Entry(this.event, this.line)
      : bytes = line == null ? 0 : utf8.encode(line).length;

  final PulseEvent event;
  final String? line;
  final int bytes;
}
