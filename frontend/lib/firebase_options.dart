// Replace with your Firebase configuration
// Run: flutterfire configure

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    throw UnsupportedError('Platform not supported');
  }

  static FirebaseOptions get web => FirebaseOptions(
    apiKey: dotenv.env['FIREBASE_WEB_API_KEY'] ?? '',
    appId: dotenv.env['FIREBASE_WEB_APP_ID'] ?? '',
    
    messagingSenderId: '153698526584',
    projectId: 'telecomaid-8c05f',
    authDomain: 'telecomaid-8c05f.firebaseapp.com',
    storageBucket: 'telecomaid-8c05f.firebasestorage.app',
    measurementId: 'G-7FDJFHBJPM',
  );
}
