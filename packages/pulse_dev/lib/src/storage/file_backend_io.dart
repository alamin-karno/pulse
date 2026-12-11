// Internal: file operations on platforms with `dart:io`.
import 'dart:io';

/// Whether files can be read and written on this platform.
const bool fileStorageSupported = true;

/// Joins [directory] and [fileName] with the platform separator.
String joinPath(String directory, String fileName) {
  final sep = Platform.pathSeparator;
  return directory.endsWith(sep) || directory.endsWith('/')
      ? '$directory$fileName'
      : '$directory$sep$fileName';
}

/// Returns the file's text, or `null` if it doesn't exist.
Future<String?> readFileText(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  return file.readAsString();
}

/// Appends [text] to the file, creating it and its directory if needed.
Future<void> appendFileText(String path, String text) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsString(text, mode: FileMode.append, flush: true);
}

/// Replaces the file's contents with [text]; deletes it when [text] is
/// empty.
///
/// Writes to a temporary file and renames it over the original, so a crash
/// mid-write leaves either the old or the new contents, never half of each.
Future<void> replaceFileText(String path, String text) async {
  final file = File(path);
  if (text.isEmpty) {
    if (await file.exists()) await file.delete();
    return;
  }
  await file.parent.create(recursive: true);
  final temp = File('$path.tmp');
  await temp.writeAsString(text, flush: true);
  await temp.rename(path);
}
