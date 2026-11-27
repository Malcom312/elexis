import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Opciones generadas a partir de `google-services.json` / `GoogleService-Info.plist`.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError('E-Lexis no tiene destino web de Firebase.');
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        return android;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyD5Q2pb2rXfiBSxXog6iUx-d3uj9YYBlo8',
    appId: '1:691512448951:android:8280b4eae82d0c81edba32',
    messagingSenderId: '691512448951',
    projectId: 'e-lexis-b2745-b10ef',
    storageBucket: 'e-lexis-b2745-b10ef.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyA0WDLG52mXdqr9blLzFWxqVq3EO62Tb6M',
    appId: '1:691512448951:ios:bc29e5d03f5cf4efedba32',
    messagingSenderId: '691512448951',
    projectId: 'e-lexis-b2745-b10ef',
    storageBucket: 'e-lexis-b2745-b10ef.firebasestorage.app',
    iosBundleId: 'com.example.flutterApplication1',
    iosClientId:
        '691512448951-jb923vqfoun9vtfmiv9s3k60uju3lrmf.apps.googleusercontent.com',
  );
}
