// Internal: file operations on platforms without `dart:io` (web).
//
// Nothing is persisted; `FilePulseStorage` keeps events in memory only.

/// Whether files can be read and written on this platform.
const bool fileStorageSupported = false;

/// Joins [directory] and [fileName].
String joinPath(String directory, String fileName) => '$directory/$fileName';

/// Returns the file's text, or `null` if it doesn't exist.
Future<String?> readFileText(String path) async => null;

/// Appends [text] to the file, creating it and its directory if needed.
Future<void> appendFileText(String path, String text) async {}

/// Replaces the file's contents with [text]; deletes it when [text] is
/// empty.
Future<void> replaceFileText(String path, String text) async {}
