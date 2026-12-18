// Internal: the file operations behind `FilePulseStorage`.
//
// On platforms with `dart:io` these read and write real files. Elsewhere
// (web) they do nothing, so `FilePulseStorage` keeps events in memory only.
export 'file_backend_stub.dart' if (dart.library.io) 'file_backend_io.dart';
