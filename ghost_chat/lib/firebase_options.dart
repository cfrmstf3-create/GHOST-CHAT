import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        return linux;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCck-ZZg8qWRthly8gs4JSQbF9M8_AYkIQ',
    appId: '1:654170735883:web:dcabef2eebcd5e0db7ce0e',
    messagingSenderId: '654170735883',
    projectId: 'ghost-chat-ae9f9',
    authDomain: 'ghost-chat-ae9f9.firebaseapp.com',
    storageBucket: 'ghost-chat-ae9f9.firebasestorage.app',
    measurementId: 'G-E23WE3QZBK',
  );

  static const FirebaseOptions linux = FirebaseOptions(
    apiKey: 'AIzaSyCck-ZZg8qWRthly8gs4JSQbF9M8_AYkIQ',
    appId: '1:654170735883:web:dcabef2eebcd5e0db7ce0e',
    messagingSenderId: '654170735883',
    projectId: 'ghost-chat-ae9f9',
    authDomain: 'ghost-chat-ae9f9.firebaseapp.com',
    storageBucket: 'ghost-chat-ae9f9.firebasestorage.app',
    measurementId: 'G-E23WE3QZBK',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyCck-ZZg8qWRthly8gs4JSQbF9M8_AYkIQ',
    appId: '1:654170735883:web:dcabef2eebcd5e0db7ce0e',
    messagingSenderId: '654170735883',
    projectId: 'ghost-chat-ae9f9',
    authDomain: 'ghost-chat-ae9f9.firebaseapp.com',
    storageBucket: 'ghost-chat-ae9f9.firebasestorage.app',
    measurementId: 'G-E23WE3QZBK',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDcF62HpyxxCAvl-LaTKWH6AXjTLFKJaL0',
    appId: '1:654170735883:android:5f79f3aa05e68e71b7ce0e',
    messagingSenderId: '654170735883',
    projectId: 'ghost-chat-ae9f9',
    storageBucket: 'ghost-chat-ae9f9.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDcF62HpyxxCAvl-LaTKWH6AXjTLFKJaL0',
    appId: '1:654170735883:ios:5f79f3aa05e68e71b7ce0e',
    messagingSenderId: '654170735883',
    projectId: 'ghost-chat-ae9f9',
    storageBucket: 'ghost-chat-ae9f9.firebasestorage.app',
    iosBundleId: 'com.ghostech.ghostChat',
  );

  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'AIzaSyDcF62HpyxxCAvl-LaTKWH6AXjTLFKJaL0',
    appId: '1:654170735883:ios:5f79f3aa05e68e71b7ce0e',
    messagingSenderId: '654170735883',
    projectId: 'ghost-chat-ae9f9',
    storageBucket: 'ghost-chat-ae9f9.firebasestorage.app',
    iosBundleId: 'com.ghostech.ghostChat',
  );
}