export 'offline_database_connection_stub.dart'
    if (dart.library.ffi) 'offline_database_connection_native.dart'
    if (dart.library.js_interop) 'offline_database_connection_web.dart';
