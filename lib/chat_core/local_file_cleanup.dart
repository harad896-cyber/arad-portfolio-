import 'local_file_cleanup_stub.dart'
    if (dart.library.io) 'local_file_cleanup_io.dart' as platform;

Future<void> deleteLocalFile(String path) => platform.deleteLocalFile(path);
