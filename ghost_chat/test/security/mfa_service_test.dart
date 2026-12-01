import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/mfa_service.dart';
import 'package:otp/otp.dart';

void main() {
  group('MfaService', () {
    final mfa = MfaService.instance;

    tearDown(() {
      mfa.docWriterOverride = null;
    });

    test('generates valid 32-character base32 TOTP secret', () {
      final secret = mfa.generateTotpSecret();
      expect(secret.length, 32);
      expect(RegExp(r'^[A-Z2-7]{32}$').hasMatch(secret), isTrue);
    });

    test('generates standard otpauth QR URI', () {
      final uri = mfa.generateQrCodeUri('JBSWY3DPEHPK3PXP', 'test@ghostchat.im');
      expect(uri, startsWith('otpauth://totp/GhostChat:test@ghostchat.im?'));
      expect(uri, contains('secret=JBSWY3DPEHPK3PXP'));
      expect(uri, contains('issuer=GhostChat'));
    });

    test('verifies valid current TOTP code and rejects wrong codes', () {
      final secret = mfa.generateTotpSecret();
      final validCode = OTP.generateTOTPCodeString(
        secret,
        DateTime.now().millisecondsSinceEpoch,
        length: 6,
        interval: 30,
        algorithm: Algorithm.SHA1,
        isGoogle: true,
      );

      expect(mfa.verifyTotpCode(secret, validCode), isTrue);
      expect(mfa.verifyTotpCode(secret, '00000'), isFalse);
      expect(mfa.verifyTotpCode(secret, '0000000'), isFalse);
      expect(mfa.verifyTotpCode(secret, 'abcdef'), isFalse);
      expect(mfa.verifyTotpCode(secret, '12345a'), isFalse);
      expect(mfa.verifyTotpCode(secret, '123 45'), isFalse);
      expect(mfa.verifyTotpCode(secret, '+12345'), isFalse);
      expect(mfa.verifyTotpCode(secret, '١٢٣٤٥٦'), isFalse);
      expect(mfa.verifyTotpCode('', validCode), isFalse);
    });

    test('generates 10 unique 8-char backup codes and hashes deterministically', () {
      final codes = mfa.generateBackupCodes();
      expect(codes.length, 10);
      expect(codes.toSet().length, 10);
      for (final code in codes) {
        expect(code.length, 8);
      }

      final hashLower = mfa.hashBackupCode('abcd1234');
      final hashUpper = mfa.hashBackupCode('ABCD1234');
      expect(hashLower, equals(hashUpper));
      expect(hashLower.length, 64);
    });

    test('enableMfa and disableMfa omit protected fields totpSecret/backupCodes from public users doc', () async {
      final writes = <({String collection, String docId, Map<String, dynamic> data, bool merge})>[];
      mfa.docWriterOverride = (collection, docId, data, {bool merge = false}) async {
        writes.add((
          collection: collection,
          docId: docId,
          data: Map<String, dynamic>.from(data),
          merge: merge,
        ));
        return true;
      };

      await mfa.enableMfa('user_42', 'JBSWY3DPEHPK3PXP', ['CODE1234']);
      final publicEnable = writes.firstWhere((w) => w.collection == 'users');
      expect(publicEnable.docId, 'user_42');
      expect(publicEnable.data, {'mfaEnabled': true});
      expect(publicEnable.data.containsKey('totpSecret'), isFalse);
      expect(publicEnable.data.containsKey('backupCodes'), isFalse);

      final privateEnable = writes.firstWhere((w) => w.collection == 'users/user_42/private');
      expect(privateEnable.docId, 'mfa');
      expect(privateEnable.data['mfaEnabled'], isTrue);
      expect(privateEnable.data['totpSecret'], 'JBSWY3DPEHPK3PXP');
      expect((privateEnable.data['backupCodes'] as List).length, 1);

      writes.clear();
      await mfa.disableMfa('user_42');
      final publicDisable = writes.firstWhere((w) => w.collection == 'users');
      expect(publicDisable.docId, 'user_42');
      expect(publicDisable.data, {'mfaEnabled': false});
      expect(publicDisable.data.containsKey('totpSecret'), isFalse);
      expect(publicDisable.data.containsKey('backupCodes'), isFalse);
    });
  });
}
