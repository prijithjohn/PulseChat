import 'package:firebase_core/firebase_core.dart';

class FirebaseClientOptions {
  FirebaseClientOptions._();

  static const _apiKey = String.fromEnvironment('FCM_FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FCM_FIREBASE_APP_ID');
  static const _messagingSenderId = String.fromEnvironment(
    'FCM_FIREBASE_MESSAGING_SENDER_ID',
  );
  static const _projectId = String.fromEnvironment('FCM_FIREBASE_PROJECT_ID');
  static const _storageBucket = String.fromEnvironment(
    'FCM_FIREBASE_STORAGE_BUCKET',
  );
  static const _iosBundleId = String.fromEnvironment(
    'FCM_FIREBASE_IOS_BUNDLE_ID',
  );

  static FirebaseOptions? get current {
    if (_apiKey.isEmpty ||
        _appId.isEmpty ||
        _messagingSenderId.isEmpty ||
        _projectId.isEmpty) {
      return null;
    }
    return FirebaseOptions(
      apiKey: _apiKey,
      appId: _appId,
      messagingSenderId: _messagingSenderId,
      projectId: _projectId,
      storageBucket: _storageBucket.isEmpty ? null : _storageBucket,
      iosBundleId: _iosBundleId.isEmpty ? null : _iosBundleId,
    );
  }
}
