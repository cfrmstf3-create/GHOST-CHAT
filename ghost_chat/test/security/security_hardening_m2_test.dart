import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/secure_storage_service.dart';
import 'package:ghost_chat/core/services/hardware_key_service.dart';
import 'package:ghost_chat/core/services/session_service.dart';
import 'package:ghost_chat/core/services/token_service.dart';
import 'package:ghost_chat/core/services/update_check_service.dart';
import 'package:ghost_chat/features/admin/presentation/pages/admin_panel_view.dart';
import 'package:ghost_chat/features/auth/presentation/pages/device_unlock_page.dart';
import 'package:ghost_chat/features/auth/presentation/pages/mfa_verify_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, String> backingStore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backingStore = <String, String>{};
    SecureStorageService.instance.setTestBackingStore(backingStore);
    TokenService.instance.resetForTesting(clearSecret: true);
    await HardwareKeyService.instance.resetLockoutForTesting();
  });

  tearDown(() async {
    await HardwareKeyService.instance.resetLockoutForTesting();
    UpdateCheckService.instance.resetForTesting();
    SecureStorageService.instance.setTestBackingStore(null);
  });

  group('TokenService HMAC-SHA256', () {
    test('generateAccessToken works synchronously and verifies claims', () {
      final token = TokenService.instance.generateAccessToken('user_123');
      final parts = token.split('.');
      expect(parts.length, 3);

      final header = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[0]))),
      ) as Map<String, dynamic>;
      expect(header['alg'], 'HS256');
      expect(header['typ'], 'JWT');

      final claims = TokenService.instance.verifyAccessToken(token);
      expect(claims, isNotNull);
      expect(claims!['uid'], 'user_123');
      expect(claims['type'], 'access');
    });

    test('rejects tampered payload, tampered signature, alg=none, and expired tokens', () async {
      await TokenService.instance.init();
      final token = TokenService.instance.generateAccessToken('user_123');
      final parts = token.split('.');

      // Tamper payload uid
      final forgedBody = base64Url
          .encode(utf8.encode(jsonEncode({
            'uid': 'admin_999',
            'iat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
            'exp': DateTime.now().add(const Duration(minutes: 30)).millisecondsSinceEpoch ~/ 1000,
            'type': 'access',
          })))
          .replaceAll('=', '');
      expect(
        TokenService.instance.verifyAccessToken('${parts[0]}.$forgedBody.${parts[2]}'),
        isNull,
      );

      // Tamper signature
      final badSig = parts[2].substring(0, parts[2].length - 2) +
          (parts[2].endsWith('AA') ? 'BB' : 'AA');
      expect(
        TokenService.instance.verifyAccessToken('${parts[0]}.${parts[1]}.$badSig'),
        isNull,
      );

      // Downgrade attack: alg=none
      final noneHeader = base64Url
          .encode(utf8.encode(jsonEncode({'typ': 'JWT', 'alg': 'none'})))
          .replaceAll('=', '');
      expect(
        TokenService.instance.verifyAccessToken('$noneHeader.${parts[1]}.${parts[2]}'),
        isNull,
      );

      // Expired token
      final expired = TokenService.instance.generateAccessToken(
        'user_123',
        expiry: const Duration(seconds: -10),
      );
      expect(TokenService.instance.verifyAccessToken(expired), isNull);

      // Malformed strings
      expect(TokenService.instance.verifyAccessToken(''), isNull);
      expect(TokenService.instance.verifyAccessToken('a.b'), isNull);
    });

    test('persists 256-bit HMAC secret in SecureStorageService across reload', () async {
      await TokenService.instance.init();
      final persisted = backingStore['ghost_token_hmac_secret'];
      expect(persisted, isNotNull);
      expect(
        base64Url.decode(base64Url.normalize(persisted!)).length,
        32,
      );

      final token = TokenService.instance.generateAccessToken('uid_persist');

      // Simulate restart by clearing in-memory secret and reloading from storage
      TokenService.instance.resetForTesting(clearSecret: true);
      await TokenService.instance.init();
      expect(TokenService.instance.verifyAccessToken(token)?['uid'], 'uid_persist');

      // Different secret rejects token
      backingStore['ghost_token_hmac_secret'] =
          base64Url.encode(List<int>.filled(32, 7)).replaceAll('=', '');
      TokenService.instance.resetForTesting(clearSecret: true);
      await TokenService.instance.init();
      expect(TokenService.instance.verifyAccessToken(token), isNull);
    });

    test('cold-start generateAccessToken before init() adopts existing persisted secret and preserves pre-init tokens in-process', () async {
      final persistedSecret =
          base64Url.encode(List<int>.generate(32, (i) => i + 10)).replaceAll('=', '');
      backingStore['ghost_token_hmac_secret'] = persistedSecret;

      // Synchronous token before init() resolves
      final preInitToken = TokenService.instance.generateAccessToken('uid_pre');
      expect(TokenService.instance.verifyAccessToken(preInitToken)?['uid'], 'uid_pre');

      // init() loads persisted secret without overwriting storage
      await TokenService.instance.init();
      expect(backingStore['ghost_token_hmac_secret'], persistedSecret);
      expect(TokenService.instance.verifyAccessToken(preInitToken)?['uid'], 'uid_pre');

      // Post-init tokens use the persisted secret and survive restart
      final postInitToken = TokenService.instance.generateAccessToken('uid_post');
      TokenService.instance.resetForTesting(clearSecret: true);
      await TokenService.instance.init();
      expect(TokenService.instance.verifyAccessToken(postInitToken)?['uid'], 'uid_post');
    });

    test('cold-start generateAccessToken before init() on empty storage persists secret across restart', () async {
      expect(backingStore.containsKey('ghost_token_hmac_secret'), isFalse);

      final firstLaunchToken = TokenService.instance.generateAccessToken('uid_first');
      await TokenService.instance.init();

      expect(backingStore['ghost_token_hmac_secret'], isNotNull);
      expect(TokenService.instance.verifyAccessToken(firstLaunchToken)?['uid'], 'uid_first');

      // Simulated restart still verifies the token signed on cold start
      TokenService.instance.resetForTesting(clearSecret: true);
      await TokenService.instance.init();
      expect(TokenService.instance.verifyAccessToken(firstLaunchToken)?['uid'], 'uid_first');
    });
  });

  group('HardwareKeyService', () {
    test('isVaultReady deletes ghost_hw_probe after probing', () async {
      expect(await HardwareKeyService.instance.isVaultReady, isTrue);
      expect(backingStore.containsKey('ghost_hw_probe'), isFalse);

      SecureStorageService.instance.setTestBackingStore(
        backingStore,
        vaultAvailable: false,
      );
      expect(await HardwareKeyService.instance.isVaultReady, isFalse);
      expect(backingStore.containsKey('ghost_hw_probe'), isFalse);
    });

    test('enforces 5-attempt 60s lockout and recovers after lockout expires', () async {
      var now = DateTime(2026, 12, 1, 12, 0, 0);
      HardwareKeyService.instance.nowProvider = () => now;

      await HardwareKeyService.instance.enroll('246810');
      expect(await HardwareKeyService.instance.unlock('246810'), isTrue);

      for (var i = 1; i <= 4; i++) {
        expect(await HardwareKeyService.instance.unlock('000000'), isFalse);
        expect(HardwareKeyService.instance.isLockedOut, isFalse);
        expect(HardwareKeyService.instance.remainingAttempts, 5 - i);
      }

      // 5th failed attempt triggers 60s lockout
      expect(await HardwareKeyService.instance.unlock('000000'), isFalse);
      expect(HardwareKeyService.instance.isLockedOut, isTrue);
      expect(HardwareKeyService.instance.remainingAttempts, 0);
      expect(HardwareKeyService.instance.remainingLockout.inSeconds, 60);

      // Even the correct PIN is rejected while locked out
      expect(await HardwareKeyService.instance.unlock('246810'), isFalse);

      // Advance clock past 60s lockout
      now = now.add(const Duration(seconds: 61));
      expect(HardwareKeyService.instance.isLockedOut, isFalse);
      expect(await HardwareKeyService.instance.unlock('246810'), isTrue);
      expect(HardwareKeyService.instance.failedAttempts, 0);
    });
  });

  group('AdminPanelView.isAdminClaims', () {
    test('accepts Firebase custom claims admin==true or role==admin', () {
      expect(AdminPanelView.isAdminClaims({'admin': true}), isTrue);
      expect(AdminPanelView.isAdminClaims({'role': 'admin'}), isTrue);
      expect(
        AdminPanelView.isAdminClaims({
          'admin': true,
          'email': 'other@example.com',
          'email_verified': false,
        }),
        isTrue,
      );
    });

    test('allows bootstrap email only when email_verified == true', () {
      expect(
        AdminPanelView.isAdminClaims({
          'email': 'cfrmstf@gmail.com',
          'email_verified': true,
        }),
        isTrue,
      );
      expect(
        AdminPanelView.isAdminClaims({
          'email': 'cfrmstf@gmail.com',
          'email_verified': false,
        }),
        isFalse,
      );
      expect(
        AdminPanelView.isAdminClaims({'email': 'cfrmstf@gmail.com'}),
        isFalse,
      );
      expect(
        AdminPanelView.isAdminClaims({
          'email': 'regular@example.com',
          'email_verified': true,
        }),
        isFalse,
      );
      expect(AdminPanelView.isAdminClaims(null), isFalse);
    });
  });

  group('UpdateCheckService', () {
    test('validateDownloadUrl restricts to https on trusted hosts', () {
      expect(
        UpdateCheckService.validateDownloadUrl(
          'https://ghost-chat-ae9f9.web.app/releases/v3.5.0.apk',
        ),
        'https://ghost-chat-ae9f9.web.app/releases/v3.5.0.apk',
      );
      expect(
        UpdateCheckService.validateDownloadUrl(
          'https://github.com/ghostchat/app/releases/latest',
        ),
        'https://github.com/ghostchat/app/releases/latest',
      );
      expect(
        UpdateCheckService.validateDownloadUrl(
          'http://ghost-chat-ae9f9.web.app/v3.5.0.apk',
        ),
        isNull,
      );
      expect(
        UpdateCheckService.validateDownloadUrl('https://evil.example/apk'),
        isNull,
      );
      expect(
        UpdateCheckService.validateDownloadUrl(
          'https://github.com@evil.example/apk',
        ),
        isNull,
      );
      expect(
        UpdateCheckService.validateDownloadUrl('javascript:alert(1)'),
        isNull,
      );
    });

    test('checkForUpdate rejects manifest with untrusted downloadUrl', () async {
      UpdateCheckService.instance.resetForTesting(
        currentBuildOverride: 16,
        clientOverride: MockClient((req) async {
          expect(req.url.toString(), 'https://ghost-chat-ae9f9.web.app/version.json');
          return http.Response(
            jsonEncode({
              'version': '3.5.0',
              'build': 17,
              'downloadUrl': 'https://evil.example/payload.apk',
              'notes': 'Malicious redirect',
            }),
            200,
          );
        }),
      );
      expect(await UpdateCheckService.instance.checkForUpdate(), isNull);

      UpdateCheckService.instance.resetForTesting(
        currentBuildOverride: 16,
        clientOverride: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'version': '3.5.0',
              'build': 17,
              'downloadUrl': 'https://github.com/ghostchat/releases/v3.5.0',
              'notes': 'Security patch',
            }),
            200,
          );
        }),
      );
      final info = await UpdateCheckService.instance.checkForUpdate();
      expect(info, isNotNull);
      expect(info!.version, '3.5.0');
      expect(info.build, 17);
      expect(
        info.downloadUrl,
        'https://github.com/ghostchat/releases/v3.5.0',
      );
    });
  });

  group('SessionService offline privacy', () {
    test('createSession defaults to skipping external third-party IP lookup', () async {
      final sw = Stopwatch()..start();
      final sessionId = await SessionService.instance.createSession('uid_test');
      sw.stop();
      expect(sessionId, startsWith('sess_'));
      // Without 3x3s unpinned external IP calls, creation returns quickly.
      expect(sw.elapsed.inSeconds, lessThan(4));
    });
  });

  group('MfaVerifyPage backup code lockout', () {
    testWidgets('locks backup code verification after 5 failed attempts', (tester) async {
      var succeeded = false;
      await tester.pumpWidget(
        MaterialApp(
          home: MfaVerifyPage(
            uid: 'uid_mfa_test',
            onSuccess: () => succeeded = true,
          ),
        ),
      );

      // Switch to backup code mode
      await tester.tap(find.text('Yedek kod kullan'));
      await tester.pumpAndSettle();

      for (var i = 0; i < 5; i++) {
        await tester.enterText(find.byType(TextField), 'BADCODE$i');
        await tester.tap(find.text('Doğrula'));
        await tester.pumpAndSettle();
      }

      // 6th attempt should hit lockout message immediately
      await tester.enterText(find.byType(TextField), 'BADCODE9');
      await tester.tap(find.text('Doğrula'));
      await tester.pumpAndSettle();

      expect(
        find.text('Çok fazla başarısız deneme. Lütfen daha sonra tekrar deneyin.'),
        findsOneWidget,
      );
      expect(succeeded, isFalse);
    });
  });

  group('DeviceUnlockPage lockout UI', () {
    testWidgets('shows remaining attempts and 60s lockout countdown after 5 failures', (tester) async {
      await HardwareKeyService.instance.enroll('123456');

      await tester.pumpWidget(const MaterialApp(home: DeviceUnlockPage()));
      await tester.pump();

      for (var i = 1; i <= 4; i++) {
        await tester.enterText(find.byType(TextField), '000000');
        await tester.tap(find.text('Anahtarı doğrula'));
        await tester.pumpAndSettle();
        expect(find.textContaining('(${5 - i} deneme hakkı kaldı)'), findsOneWidget);
      }

      // 5th wrong PIN triggers lockout countdown banner & disables input
      await tester.enterText(find.byType(TextField), '000000');
      await tester.tap(find.text('Anahtarı doğrula'));
      await tester.pump();
      expect(find.textContaining('Çok fazla hatalı deneme.'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.enabled, isFalse);

      // Dispose widget tree cleanly so periodic timer cancels without pending timers
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
