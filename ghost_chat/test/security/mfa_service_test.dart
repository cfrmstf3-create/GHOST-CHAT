import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/mfa_service.dart';
import 'package:otp/otp.dart';

void main() {
  group('MfaService', () {
    final mfa = MfaService.instance;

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
      expect(mfa.verifyTotpCode(secret, 'abcdef'), isFalse);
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
  });
}
