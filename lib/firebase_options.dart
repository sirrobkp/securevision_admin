import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

/// Firebase configuration for the macOS app, supplied at BUILD time with
/// `--dart-define` (Codemagic passes them from the `firebase_admin` variable group),
/// so nothing project-specific is hard-coded in the repository.
///
/// Where the values come from: Firebase console -> Project settings -> add a macOS app
/// with bundle id `com.securevision.securevisionAdmin`, then read them from the
/// downloaded GoogleService-Info.plist:
///   API_KEY -> FIREBASE_API_KEY            GOOGLE_APP_ID -> FIREBASE_APP_ID
///   GCM_SENDER_ID -> FIREBASE_MESSAGING_SENDER_ID      PROJECT_ID -> FIREBASE_PROJECT_ID
///   STORAGE_BUCKET -> FIREBASE_STORAGE_BUCKET (optional)
class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  static const String apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const String appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const String messagingSenderId =
      String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const String projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const String storageBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
  static const String bundleId = String.fromEnvironment(
    'FIREBASE_MACOS_BUNDLE_ID',
    defaultValue: 'com.securevision.securevisionAdmin',
  );

  static bool get isConfigured =>
      apiKey.isNotEmpty &&
      appId.isNotEmpty &&
      messagingSenderId.isNotEmpty &&
      projectId.isNotEmpty;

  static FirebaseOptions get macos => FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: messagingSenderId,
        projectId: projectId,
        storageBucket: storageBucket.isEmpty ? null : storageBucket,
        iosBundleId: bundleId,
      );
}
