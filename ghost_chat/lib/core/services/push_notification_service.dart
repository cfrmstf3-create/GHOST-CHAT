import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../firebase_options.dart';
import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';
import 'desktop_notification_service.dart';
import 'firestore_rest.dart';
import 'dart:convert';

/// Arka planda gelen FCM bildirimini işletim sisteminin göstermesi için kayıt.
@pragma('vm:entry-point')
Future<void> ghostFirebaseMessagingBackgroundHandler(
    RemoteMessage message) async {
  try {
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
  } catch (_) {}
}

/// Kapalı uygulamaya bildirim.
///
/// Mobil ve macOS FCM jetonunu `users/{uid}/private/push` altına yazar.
/// Gönderen, `push_queue` belgesi oluşturur. Cloud Function bu belgeyi
/// alıcının jetonlarına iletir; uygulama kapalıyken sistemi bildirim basar.
/// OneSignal anahtarları derlemeye gömülüyse eski yol da çalışmaya devam eder.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  static const String _oneSignalAppId =
      String.fromEnvironment('GHOST_ONESIGNAL_APP_ID', defaultValue: '');
  static const String _oneSignalRestKey =
      String.fromEnvironment('GHOST_ONESIGNAL_REST_KEY', defaultValue: '');
  static const String _pushRelayEndpoint = String.fromEnvironment(
    'GHOST_PUSH_RELAY_ENDPOINT',
    defaultValue: 'https://ghost-chat-backend-voae.onrender.com/api/push/send',
  );

  @visibleForTesting
  http.Client? httpClientForTest;

  @visibleForTesting
  Future<String?> Function()? authTokenResolverForTest;

  static bool get isCloudPushConfigured =>
      _oneSignalAppId.isNotEmpty && _oneSignalRestKey.isNotEmpty;

  static bool get fcmSupported {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  String? _boundUid;
  bool _listenersReady = false;

  Future<void> bindCurrentUser(String uid) async {
    if (uid.isEmpty) return;
    _boundUid = uid;
    if (!fcmSupported) return;
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      if (!_listenersReady) {
        _listenersReady = true;
        FirebaseMessaging.onMessage.listen((message) {
          final notification = message.notification;
          final title =
              notification?.title ?? '${message.data['title'] ?? 'GHOST CHAT'}';
          final body = notification?.body ?? '${message.data['body'] ?? ''}';
          if (title.isEmpty && body.isEmpty) return;
          showLocalAlert(title: title, body: body);
        });
        messaging.onTokenRefresh.listen((token) {
          final current = _boundUid;
          if (current != null && token.isNotEmpty) {
            _saveToken(current, token);
          }
        });
      }
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _saveToken(uid, token);
      }
    } catch (e) {
      debugPrint('PushNotificationService.bind: $e');
    }
  }

  void unbind() {
    _boundUid = null;
  }

  Future<void> sendPushToUser({
    required String targetUid,
    required String title,
    required String body,
    Map<String, dynamic>? data,
    String? fromUid,
  }) async {
    if (targetUid.isEmpty) return;
    if (fromUid != null && fromUid.isNotEmpty && fromUid != targetUid) {
      await _enqueue(
        targetUid: targetUid,
        title: title,
        body: body,
        fromUid: fromUid,
      );
      if (!_pushRelayEndpoint
          .contains('ghost-chat-backend-voae.onrender.com/api/push/send')) {
        await _sendViaRenderRelay(
          targetUid: targetUid,
          title: title,
          body: body,
          data: data,
        );
      }
    }
    if (!isCloudPushConfigured) return;
    try {
      final uri = Uri.parse('https://api.onesignal.com/notifications');
      await SecureHttp.client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': 'Key $_oneSignalRestKey',
            },
            body: jsonEncode({
              'app_id': _oneSignalAppId,
              'include_aliases': {
                'external_id': [targetUid],
              },
              'target_channel': 'push',
              'headings': {'en': title, 'tr': title},
              'contents': {'en': body, 'tr': body},
              if (data != null) 'data': data,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (e) {
      debugPrint('PushNotificationService OneSignal: $e');
    }
  }

  Future<void> showLocalAlert({
    required String title,
    required String body,
  }) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await const MethodChannel('ghost_chat/call_service').invokeMethod<bool>(
          'notify',
          {'title': title, 'body': body},
        );
      } catch (e) {
        debugPrint('PushNotificationService android notify: $e');
      }
    }
    await DesktopNotificationService.showNotification(title: title, body: body);
  }

  static bool get _useNativeFirestore =>
      kIsWeb || (!Platform.isWindows && !Platform.isLinux);

  Future<void> _saveToken(String uid, String token) async {
    try {
      Map<String, dynamic>? existing;
      var useRest = true;
      try {
        if (_useNativeFirestore && Firebase.apps.isNotEmpty) {
          final snap = await FirebaseFirestore.instance
              .doc('users/$uid/private/push')
              .get();
          existing = snap.data();
          useRest = false;
        }
      } catch (_) {
        useRest = true;
      }
      if (useRest) {
        existing = await FirestoreRest.getDoc('users/$uid/private', 'push');
      }
      final raw = existing?['tokens'];
      final tokens = <String, String>{};
      if (raw is Map) {
        raw.forEach((key, value) {
          tokens['$key'] = '$value';
        });
      }
      tokens[token] = DateTime.now().toUtc().toIso8601String();
      if (tokens.length > 8) {
        final sorted = tokens.entries.toList()
          ..sort((a, b) => a.value.compareTo(b.value));
        while (sorted.length > 8) {
          tokens.remove(sorted.removeAt(0).key);
        }
      }
      final payload = {'tokens': tokens};
      if (!useRest) {
        await FirebaseFirestore.instance
            .doc('users/$uid/private/push')
            .set(payload, SetOptions(merge: true));
        return;
      }
      await FirestoreRest.setDoc('users/$uid/private', 'push', payload,
          merge: true);
    } catch (e) {
      debugPrint('PushNotificationService token: $e');
    }
  }

  Future<void> _enqueue({
    required String targetUid,
    required String title,
    required String body,
    String? fromUid,
  }) async {
    final clippedTitle = title.length > 120 ? title.substring(0, 120) : title;
    final clippedBody = body.length > 240 ? body.substring(0, 240) : body;
    final sender = fromUid ?? '';
    if (sender.isEmpty || sender == targetUid) return;
    try {
      if (_useNativeFirestore && Firebase.apps.isNotEmpty) {
        await FirebaseFirestore.instance.collection('push_queue').add({
          'targetUid': targetUid,
          'title': clippedTitle,
          'body': clippedBody,
          'fromUid': sender,
          'createdAt': FieldValue.serverTimestamp(),
        });
        return;
      }
    } catch (e) {
      debugPrint('PushNotificationService queue sdk: $e');
    }
    await FirestoreRest.addDoc('push_queue', {
      'targetUid': targetUid,
      'title': clippedTitle,
      'body': clippedBody,
      'fromUid': sender,
      'createdAt': DateTime.now().toUtc(),
    });
  }

  /// Firebase Spark (ücretsiz) planında Cloud Functions olmadan FCM bildirimi
  /// iletmek için Render backend (`/api/push/send`) üzerinden bildirim yollar.
  Future<bool> _sendViaRenderRelay({
    required String targetUid,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    if (_pushRelayEndpoint.isEmpty) return false;
    String? idToken;
    if (authTokenResolverForTest != null) {
      idToken = await authTokenResolverForTest!();
    } else {
      try {
        if (Firebase.apps.isNotEmpty) {
          idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
        }
      } catch (_) {}
      if (idToken == null || idToken.isEmpty) {
        try {
          idToken = await AuthTokenManager.instance.getValidIdToken();
        } catch (_) {}
      }
    }
    if (idToken == null || idToken.isEmpty) return false;

    final injected = httpClientForTest;
    final client = injected ?? http.Client();
    final shouldClose = injected == null;
    try {
      final clippedTitle = title.length > 120 ? title.substring(0, 120) : title;
      final clippedBody = body.length > 240 ? body.substring(0, 240) : body;
      final resp = await client
          .post(
            Uri.parse(_pushRelayEndpoint),
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({
              'targetUid': targetUid,
              'title': clippedTitle,
              'body': clippedBody,
              if (data != null && data.isNotEmpty) 'data': data,
            }),
          )
          // The relay shares a Render free instance; allow its documented
          // 30–60s cold start instead of silently dropping the fallback push.
          .timeout(const Duration(seconds: 70));
      return resp.statusCode == 200;
    } catch (e) {
      debugPrint('PushNotificationService render relay: $e');
      return false;
    } finally {
      if (shouldClose) {
        client.close();
      }
    }
  }
}
