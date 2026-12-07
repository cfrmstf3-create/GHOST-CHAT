import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/l10n/app_l10n.dart';
import 'package:ghost_chat/core/security/auth_token_manager.dart';
import 'package:ghost_chat/core/security/e2ee_service.dart';
import 'package:ghost_chat/core/security/secure_storage_service.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/core/services/desktop_google_auth_service.dart';
import 'package:ghost_chat/core/services/firebase_auth_rest_service.dart';
import 'package:ghost_chat/core/services/firestore_service.dart';
import 'package:ghost_chat/core/services/market_service.dart';
import 'package:ghost_chat/core/services/mssql_api_service.dart';
import 'package:ghost_chat/core/services/session_service.dart';
import 'package:ghost_chat/core/services/story_service.dart';
import 'package:ghost_chat/core/services/token_service.dart';
import 'package:ghost_chat/core/services/update_check_service.dart';
import 'package:ghost_chat/core/services/voice_mesh_service.dart';
import 'package:ghost_chat/features/auth/presentation/pages/device_unlock_page.dart';
import 'package:ghost_chat/features/home/presentation/pages/home_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _HttpStubResponse = ({int statusCode, String body});
typedef _HttpStubHandler = _HttpStubResponse Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String body,
);

class _FakeGoogleX509Certificate implements X509Certificate {
  @override
  Uint8List get der => Uint8List(0);

  @override
  DateTime get endValidity => DateTime.utc(2030, 1, 1);

  @override
  String get issuer => 'CN=WR2, O=Google Trust Services, C=US';

  @override
  String get pem => '';

  @override
  Uint8List get sha1 => Uint8List(20);

  @override
  DateTime get startValidity => DateTime.utc(2024, 1, 1);

  @override
  String get subject => 'CN=*.googleapis.com';
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};

  _FakeHttpHeaders([Map<String, List<String>>? initial]) {
    if (initial != null) {
      initial.forEach((k, v) => _values[k.toLowerCase()] = List.of(v));
    }
  }

  Map<String, String> toSingleValueMap() =>
      _values.map((k, v) => MapEntry(k, v.join(',')));

  @override
  List<String>? operator [](String name) => _values[name.toLowerCase()];

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values.putIfAbsent(name.toLowerCase(), () => []).add('$value');
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = ['$value'];
  }

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach(action);
  }

  @override
  String? value(String name) {
    final list = _values[name.toLowerCase()];
    if (list == null || list.isEmpty) return null;
    return list.first;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final int _statusCode;
  final List<int> _bodyBytes;
  final HttpHeaders _headers;
  final X509Certificate? _certificate;

  _FakeHttpClientResponse({
    required int statusCode,
    required List<int> bodyBytes,
    HttpHeaders? headers,
    X509Certificate? certificate,
  })  : _statusCode = statusCode,
        _bodyBytes = bodyBytes,
        _headers = headers ??
            _FakeHttpHeaders({
              'content-type': ['application/json; charset=utf-8']
            }),
        _certificate = certificate;

  @override
  X509Certificate? get certificate => _certificate;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  int get contentLength => _bodyBytes.length;

  @override
  HttpHeaders get headers => _headers;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => _statusCode == 200 ? 'OK' : 'Status $_statusCode';

  @override
  int get statusCode => _statusCode;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final stream = _bodyBytes.isEmpty
        ? const Stream<List<int>>.empty()
        : Stream<List<int>>.fromIterable([_bodyBytes]);
    return stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  final String _method;
  final Uri _uri;
  final _FakeHttpHeaders _headers = _FakeHttpHeaders();
  final BytesBuilder _body = BytesBuilder(copy: false);
  final _HttpStubHandler Function() _handlerProvider;

  _FakeHttpClientRequest(this._method, this._uri, this._handlerProvider);

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = true;

  @override
  int contentLength = -1;

  @override
  bool bufferOutput = true;

  @override
  Encoding encoding = utf8;

  @override
  HttpHeaders get headers => _headers;

  @override
  String get method => _method;

  @override
  Uri get uri => _uri;

  @override
  void add(List<int> data) {
    _body.add(data);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _body.add(chunk);
    }
  }

  @override
  Future<HttpClientResponse> close() async {
    final rawBody = utf8.decode(_body.toBytes(), allowMalformed: true);
    final res = _handlerProvider()(
      _method,
      _uri,
      _headers.toSingleValueMap(),
      rawBody,
    );
    return _FakeHttpClientResponse(
      statusCode: res.statusCode,
      bodyBytes: utf8.encode(res.body),
      certificate: _FakeGoogleX509Certificate(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClient implements HttpClient {
  final _HttpStubHandler Function() _handlerProvider;

  _FakeHttpClient(this._handlerProvider);

  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  String? userAgent;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(method, url, _handlerProvider);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestHttpOverrides extends HttpOverrides {
  static _HttpStubResponse defaultHandler(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    if (uri.path.endsWith(':runQuery') || uri.path.contains('/api/db/query')) {
      return (statusCode: 200, body: '[]');
    }
    return (statusCode: 200, body: '{}');
  }

  static _HttpStubHandler handler = defaultHandler;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeHttpClient(() => handler);
}

File? _findProjectFile(String relativePath) {
  final direct = File(relativePath);
  if (direct.existsSync()) return direct;
  final nested = File('ghost_chat/$relativePath');
  if (nested.existsSync()) return nested;
  return null;
}

String? _extractLockfileVersion(String lockContent, String packageName) {
  final pattern = RegExp(
    '^  ${RegExp.escape(packageName)}:\\s*\\r?\\n'
    '(?:    .*\\r?\\n)*?'
    '    version:\\s*"?([^"\\r\\n]+)"?',
    multiLine: true,
  );
  return pattern.firstMatch(lockContent)?.group(1)?.trim();
}

int _compareSemver(String a, String b) {
  List<int> parse(String v) {
    final clean = v.split('+').first.split('-').first;
    final parts = clean.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    while (parts.length < 3) {
      parts.add(0);
    }
    return parts.take(3).toList();
  }

  final pa = parse(a);
  final pb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

Map<int, String> _extractPigeonTags(String source, {required bool isCpp}) {
  final startMarker =
      isCpp ? 'ReadValueOfType(' : 'readValueOfType(int type, ReadBuffer buffer)';
  final startIdx = source.indexOf(startMarker);
  if (startIdx < 0) return const {};
  final slice = source.substring(startIdx);
  final endIdx = isCpp
      ? slice.indexOf('\n}\n')
      : slice.indexOf('\n  @override');
  final body = endIdx > 0 ? slice.substring(0, endIdx) : slice;

  final lines = body.split(RegExp(r'\r?\n'));
  final tags = <int, String>{};
  final caseRe = RegExp(r'case\s+(?:0x[0-9a-fA-F]+|(\d+))\s*:');
  final typeRe = RegExp(r'\b(Pigeon\w+)\b');

  for (var i = 0; i < lines.length; i++) {
    final m = caseRe.firstMatch(lines[i]);
    if (m == null) continue;
    final numStr = m.group(1);
    if (numStr == null) continue;
    final tag = int.tryParse(numStr);
    if (tag == null || tag < 128) continue;

    String? pigeonType;
    for (var j = i; j < lines.length && j <= i + 4; j++) {
      final tm = typeRe.firstMatch(lines[j]);
      if (tm != null) {
        pigeonType = tm.group(1);
        break;
      }
    }
    if (pigeonType != null) {
      tags[tag] = pigeonType;
    }
  }
  return tags;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HttpOverrides? previousHttpOverrides;

  setUpAll(() {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = _TestHttpOverrides();
  });

  tearDownAll(() {
    HttpOverrides.global = previousHttpOverrides;
  });

  setUp(() async {
    _TestHttpOverrides.handler = _TestHttpOverrides.defaultHandler;
    SharedPreferences.setMockInitialValues({
      'selected_theme': 'Normal',
      'has_seen_intro': true,
    });
    SecureStorageService.instance.setTestBackingStore(<String, String>{});
    await AuthTokenManager.instance.clear();
    await TokenService.instance.clearTokens();
    TokenService.instance.resetForTesting();
    await SessionService.instance.clearCurrentSession();
    FirestoreService.restUid = null;
    MssqlApiService.resetForTesting();
    MarketService.instance.resetForTesting();
    UpdateCheckService.instance.resetForTesting(
      clientOverride: MockClient((_) async => http.Response('{}', 200)),
      currentBuildOverride: 999,
    );
  });

  tearDown(() async {
    _TestHttpOverrides.handler = _TestHttpOverrides.defaultHandler;
    if (AppDataService.instance.isAuthenticated) {
      AppDataService.instance.logout();
    }
    await StoryService.instance.refresh();
    FirestoreService.restUid = null;
    MssqlApiService.resetForTesting();
    MarketService.instance.resetForTesting();
    UpdateCheckService.instance.resetForTesting();
    await AuthTokenManager.instance.clear();
    await TokenService.instance.clearTokens();
    TokenService.instance.resetForTesting();
    await SessionService.instance.clearCurrentSession();
    E2EEService.instance.reset();
    SecureStorageService.instance.setTestBackingStore(null);
  });

  group('1. Pigeon codec tag parity guard', () {
    test(
      'pubspec.lock pins cloud_firestore <6.3.0 and cloud_firestore_platform_interface <7.2.0',
      () {
        final lockFile = _findProjectFile('pubspec.lock');
        expect(lockFile, isNotNull, reason: 'ghost_chat/pubspec.lock must exist');
        final lockContent = lockFile!.readAsStringSync();

        final pluginVer = _extractLockfileVersion(lockContent, 'cloud_firestore');
        final platformVer = _extractLockfileVersion(
          lockContent,
          'cloud_firestore_platform_interface',
        );

        expect(pluginVer, isNotNull, reason: 'cloud_firestore entry missing');
        expect(
          platformVer,
          isNotNull,
          reason: 'cloud_firestore_platform_interface entry missing',
        );
        expect(
          _compareSemver(pluginVer!, '6.3.0'),
          lessThan(0),
          reason:
              'cloud_firestore $pluginVer triggers the Windows C++ Pipeline Pigeon tag mismatch (must be <6.3.0)',
        );
        expect(
          _compareSemver(platformVer!, '7.2.0'),
          lessThan(0),
          reason:
              'cloud_firestore_platform_interface $platformVer shifts Pigeon tags 137..142 (must be <7.2.0)',
        );

        // Optional local pub-cache verification when package_config.json is available.
        final pkgConfigFile = _findProjectFile('.dart_tool/package_config.json');
        if (pkgConfigFile != null) {
          final decoded =
              jsonDecode(pkgConfigFile.readAsStringSync()) as Map<String, dynamic>;
          final packages = (decoded['packages'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

          Uri? resolveRoot(String name) {
            final match = packages.where((p) => p['name'] == name).firstOrNull;
            final rootUri = match?['rootUri'] as String?;
            if (rootUri == null || rootUri.isEmpty) return null;
            return pkgConfigFile.parent.uri.resolve(
              rootUri.endsWith('/') ? rootUri : '$rootUri/',
            );
          }

          final pluginRoot = resolveRoot('cloud_firestore');
          final platformRoot = resolveRoot('cloud_firestore_platform_interface');
          if (pluginRoot != null && platformRoot != null) {
            final dartPigeon = File.fromUri(
              platformRoot.resolve('lib/src/pigeon/messages.pigeon.dart'),
            );
            final cppPigeon = File.fromUri(
              pluginRoot.resolve('windows/messages.g.cpp'),
            );
            if (dartPigeon.existsSync() && cppPigeon.existsSync()) {
              final dartSource = dartPigeon.readAsStringSync();
              final cppSource = cppPigeon.readAsStringSync();

              expect(dartSource, isNot(contains('PigeonPipelineResult')));
              expect(dartSource, isNot(contains('PigeonPipelineSnapshot')));

              final dartTags = _extractPigeonTags(dartSource, isCpp: false);
              final cppTags = _extractPigeonTags(cppSource, isCpp: true);
              expect(dartTags, isNotEmpty);
              expect(
                dartTags,
                equals(cppTags),
                reason:
                    'Dart messages.pigeon.dart and Windows messages.g.cpp wire tags must match 1:1',
              );
            }
          }
        }
      },
    );
  });

  group('2. Desktop Firestore REST routing invariants', () {
    test(
      'FirestoreService streams complete safely without touching native cloud_firestore',
      () async {
        FirestoreService.restUid = 'uid_1';

        await expectLater(FirestoreService.watchNotifications('uid_1'), emitsDone);
        await expectLater(FirestoreService.watchNotifications(''), emitsDone);
        await expectLater(FirestoreService.getNotificationsStream(), emitsDone);
        await expectLater(
          FirestoreService.getChatMessagesStream('peer_1', currentUid: 'uid_1'),
          emitsDone,
        );
        await expectLater(
          FirestoreService.getUserAllMessagesStream('uid_1'),
          emitsDone,
        );
        await expectLater(
          FirestoreService.getChannelMessagesStream('ch_1'),
          emitsDone,
        );
        await expectLater(
          FirestoreService.getServerChannelsStream('srv_1'),
          emitsDone,
        );
        await expectLater(
          FirestoreService.getServerMembersStream('srv_1'),
          emitsDone,
        );
        await expectLater(FirestoreService.getServersStream(), emitsDone);
        await expectLater(
          FirestoreService.listenToIncomingCalls('uid_1'),
          emitsDone,
        );
        expect(FirestoreService.listenToCall('call_1'), isNull);

        final incomingErrors = <Object>[];
        final callSub = FirestoreService.listenToIncomingCallsStream('uid_1').listen(
          (_) {},
          onError: incomingErrors.add,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await callSub.cancel();
        expect(incomingErrors, isEmpty);
      },
    );

    test(
      'FirestoreService.fetchNotifications routes via authenticated FirestoreRest',
      () async {
        await AuthTokenManager.instance.saveFromAuthResponse({
          'idToken': 'jwt_notif_123',
          'refreshToken': 'ref_notif_123',
          'localId': 'uid_1',
          'expiresIn': '3600',
        });

        final seenRequests = <(String method, Uri uri, String? authHeader)>[];
        _TestHttpOverrides.handler = (method, uri, headers, body) {
          seenRequests.add((method, uri, headers['authorization']));
          if (uri.path.endsWith(':runQuery')) {
            return (
              statusCode: 200,
              body: jsonEncode([
                {
                  'document': {
                    'name':
                        'projects/ghost-chat-ae9f9/databases/(default)/documents/notifications/n1',
                    'fields': {
                      'userUid': {'stringValue': 'uid_1'},
                      'title': {'stringValue': 'Yeni mesaj'},
                      'body': {'stringValue': 'Merhaba'},
                      'type': {'stringValue': 'message'},
                      'isRead': {'booleanValue': false},
                    },
                  },
                },
              ]),
            );
          }
          return (statusCode: 200, body: '{}');
        };

        final rows = await FirestoreService.fetchNotifications('uid_1');
        expect(rows, hasLength(1));
        expect(rows.first['_docId'], 'n1');
        expect(rows.first['title'], 'Yeni mesaj');
        expect(
          seenRequests.any(
            (r) =>
                r.$1 == 'POST' &&
                r.$2.host == 'firestore.googleapis.com' &&
                r.$2.path.endsWith(':runQuery') &&
                r.$3 == 'Bearer jwt_notif_123',
          ),
          isTrue,
        );
      },
    );

    test(
      'StoryService, MarketService, and VoiceMeshService operate cleanly in REST mode',
      () async {
        MssqlApiService.providerOverrideForTesting = 'firestore';
        FirestoreService.restUid = 'uid_rest_svc';
        await AuthTokenManager.instance.saveFromAuthResponse({
          'idToken': 'jwt_svc_123',
          'refreshToken': 'ref_svc_123',
          'localId': 'uid_rest_svc',
          'expiresIn': '3600',
        });

        final restPaths = <String>[];
        final nowIso = DateTime.now().toUtc().toIso8601String();
        _TestHttpOverrides.handler = (method, uri, headers, body) {
          restPaths.add('$method ${uri.path}');
          if (uri.path.endsWith(':runQuery')) {
            if (body.contains('"collectionId":"stories"')) {
              return (
                statusCode: 200,
                body: jsonEncode([
                  {
                    'document': {
                      'name':
                          'projects/ghost-chat-ae9f9/databases/(default)/documents/stories/story_1',
                      'fields': {
                        'authorUid': {'stringValue': 'uid_rest_svc'},
                        'authorName': {'stringValue': 'Tester'},
                        'text': {'stringValue': 'Merhaba hikaye'},
                        'createdAt': {'timestampValue': nowIso},
                        'expiresAt': {
                          'timestampValue': DateTime.now()
                              .add(const Duration(hours: 23))
                              .toUtc()
                              .toIso8601String(),
                        },
                      },
                    },
                  },
                ]),
              );
            }
            return (statusCode: 200, body: '[]');
          }
          return (statusCode: 200, body: '{}');
        };

        StoryService.instance.startLiveSync();
        await StoryService.instance.refresh();
        expect(StoryService.instance.stories, hasLength(1));
        expect(StoryService.instance.stories.first.text, 'Merhaba hikaye');

        await MarketService.instance.loadMarketItems();
        await MarketService.instance.loadUserInventory('uid_rest_svc');
        expect(MarketService.instance.allItems, isNotEmpty);
        expect(MarketService.instance.error, isNull);

        VoiceMeshService.instance.setRoomForTest(
          channelId: 'ch_voice_rest',
          myUid: 'uid_rest_svc',
        );
        // setRoomForTest only injects the joined-room state; updatePlace is the
        // production path that publishes the participant presence document.
        VoiceMeshService.instance.updatePlace(x: 0.5, y: 0.5, seat: 0);
        VoiceMeshService.instance.setWatchTogether(
          url: 'https://example.com/stream',
          title: 'Test Stream',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await VoiceMeshService.instance.dropRoomForTest();

        expect(
          restPaths.any((p) => p.contains('voice_rooms/ch_voice_rest/social')),
          isTrue,
        );
        expect(
          restPaths.any(
            (p) => p.contains('voice_rooms/ch_voice_rest/participants'),
          ),
          isTrue,
        );
      },
    );
  });

  group('3. Non-interactive post-login HomePage flow', () {
    test(
      'AuthTokenManager.saveFromAuthResponse persists idToken with and without refreshToken',
      () async {
        final store = <String, String>{};
        SecureStorageService.instance.setTestBackingStore(store);

        // Case A: standard Firebase response with refreshToken
        await AuthTokenManager.instance.saveFromAuthResponse({
          'idToken': 'id_with_refresh',
          'refreshToken': 'ref_token_1',
          'localId': 'uid_a',
          'expiresIn': '3600',
        });
        expect(AuthTokenManager.instance.uid, 'uid_a');
        expect(AuthTokenManager.instance.hasSession, isTrue);
        expect(await AuthTokenManager.instance.getValidIdToken(), 'id_with_refresh');
        expect(store['auth.id_token'], 'id_with_refresh');
        expect(store['auth.refresh_token'], 'ref_token_1');

        // Case B: OAuth callback response without refreshToken
        await AuthTokenManager.instance.clear();
        expect(store, isEmpty);

        await AuthTokenManager.instance.saveFromAuthResponse({
          'idToken': 'id_without_refresh',
          'localId': 'uid_b',
          'expiresIn': '3600',
        });
        expect(AuthTokenManager.instance.uid, 'uid_b');
        expect(
          await AuthTokenManager.instance.getValidIdToken(),
          'id_without_refresh',
        );
        expect(store['auth.id_token'], 'id_without_refresh');
        expect(store.containsKey('auth.refresh_token'), isFalse);
      },
    );

    testWidgets(
      'Google token sign-in -> setCurrentUser -> openAuthenticatedHome renders HomePage on 1280x720 without crash',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        MssqlApiService.providerOverrideForTesting = 'firestore';
        _TestHttpOverrides.handler = (method, uri, headers, body) {
          if (uri.host == 'identitytoolkit.googleapis.com' &&
              uri.path.contains('accounts:signInWithIdp')) {
            return (
              statusCode: 200,
              body: jsonEncode({
                'localId': 'google_uid_42',
                'email': 'ghost.tester@gmail.com',
                'displayName': 'Ghost Tester',
                'idToken': 'firebase_id_jwt_42',
                'refreshToken': 'firebase_refresh_42',
                'expiresIn': '3600',
              }),
            );
          }
          if (uri.host == 'firestore.googleapis.com' &&
              method == 'GET' &&
              uri.path.endsWith('/documents/users/google_uid_42')) {
            return (
              statusCode: 200,
              body: jsonEncode({
                'name':
                    'projects/ghost-chat-ae9f9/databases/(default)/documents/users/google_uid_42',
                'fields': {
                  'uid': {'stringValue': 'google_uid_42'},
                  'username': {'stringValue': 'ghost_tester'},
                  'fullName': {'stringValue': 'Ghost Tester'},
                  'email': {'stringValue': 'ghost.tester@gmail.com'},
                  'bio': {'stringValue': 'Windows desktop test user'},
                  'isOnline': {'booleanValue': true},
                },
              }),
            );
          }
          if (uri.path.endsWith(':runQuery')) {
            return (statusCode: 200, body: '[]');
          }
          return (statusCode: 200, body: '{}');
        };

        const oauthResult = DesktopGoogleAuthResult(
          idToken: 'google_oidc_id_tok',
          accessToken: 'google_oauth_access_tok',
          email: 'ghost.tester@gmail.com',
          displayName: 'Ghost Tester',
        );
        expect(oauthResult.hasTokens, isTrue);

        SessionService.instance.deviceInfoOverrideForTesting = {
          'deviceType': 'windows',
          'deviceName': 'Ghost Chat test runner',
          'appVersion': '4.3.0+28',
        };
        final loggedInUser = await FirebaseAuthRestService.signInWithGoogleTokens(
          uid: oauthResult.uid,
          firebaseIdToken: oauthResult.firebaseIdToken,
          firebaseRefreshToken: oauthResult.firebaseRefreshToken,
          idToken: oauthResult.idToken,
          accessToken: oauthResult.accessToken,
          fallbackEmail: oauthResult.email,
          fallbackDisplayName: oauthResult.displayName,
          fallbackPhotoUrl: oauthResult.photoUrl,
        );

        expect(loggedInUser.uid, 'google_uid_42');
        expect(loggedInUser.username, 'ghost_tester');
        expect(
          await AuthTokenManager.instance.getValidIdToken(),
          'firebase_id_jwt_42',
        );

        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              builder: (context, child) => AppL10nScope(
                notifier: AppL10n.instance,
                child: child ?? const SizedBox.shrink(),
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        AppDataService.instance.setCurrentUser(loggedInUser);
                        openAuthenticatedHome(context);
                      },
                      child: const Text('Complete Google Sign-In'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Complete Google Sign-In'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 300));

          expect(tester.takeException(), isNull);
          expect(find.byType(HomePage), findsOneWidget);
          expect(AppDataService.instance.isAuthenticated, isTrue);
          expect(AppDataService.instance.currentUser.uid, 'google_uid_42');
          expect(find.text('E2EE'), findsOneWidget);
        } finally {
          // Dispose HomePage & flush AppDataService debounce/periodic timers cleanly
          // even if an assertion above fails.
          await tester.pumpWidget(const SizedBox.shrink());
          if (AppDataService.instance.isAuthenticated) {
            AppDataService.instance.logout();
          }
          SessionService.instance.deviceInfoOverrideForTesting = null;
          await tester.pump(const Duration(milliseconds: 600));
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
