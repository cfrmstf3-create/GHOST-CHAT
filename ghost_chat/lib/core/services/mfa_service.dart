import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:otp/otp.dart';
import 'firestore_rest.dart';

/// MFA service for TOTP (Time-based One-Time Password) and backup codes.
///
/// Uses RFC 6238 TOTP standard for broad authenticator app compatibility.
/// Backup codes are SHA-256 hashed and single-use.
class MfaService {
  static final MfaService instance = MfaService._();
  MfaService._();

  /// Generates a base32 secret for TOTP
  String generateTotpSecret() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    final random = Random.secure();
    return List.generate(32, (_) => chars[random.nextInt(chars.length)]).join();
  }

  /// Generates QR code URI for authenticator apps
  /// Format: otpauth://totp/GhostChat:email?secret=SECRET&issuer=GhostChat
  String generateQrCodeUri(String secret, String userEmail) {
    final issuer = 'GhostChat';
    final accountName = userEmail.isNotEmpty ? userEmail : 'user@ghostchat.im';
    return 'otpauth://totp/$issuer:$accountName?secret=$secret&issuer=$issuer&algorithm=SHA1&digits=6&period=30';
  }

  /// Verifies 6-digit TOTP code with time tolerance (±30s)
  bool verifyTotpCode(String secret, String code) {
    try {
      if (code.isEmpty || code.length != 6) return false;
      if (secret.isEmpty) return false;
      final now = DateTime.now().millisecondsSinceEpoch;
      // Check current window and ±1 window (30s tolerance on each side)
      for (final offset in [-30000, 0, 30000]) {
        final testTime = now + offset;
        final generatedCode = OTP.generateTOTPCodeString(
          secret,
          testTime,
          length: 6,
          interval: 30,
          algorithm: Algorithm.SHA1,
          isGoogle: true,
        );
        if (code == generatedCode) return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error verifying TOTP code: $e');
      return false;
    }
  }

  /// Generates 10 random 8-character backup codes
  List<String> generateBackupCodes() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random.secure();
    return List.generate(10, (_) {
      return List.generate(8, (_) => chars[random.nextInt(chars.length)]).join();
    });
  }

  /// Hashes backup code using SHA-256
  String hashBackupCode(String code) {
    final bytes = utf8.encode(code.toUpperCase());
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// Verifies backup code and marks it as used
  Future<bool> verifyBackupCode(String uid, String code, List<String> hashedCodes) async {
    try {
      if (uid.isEmpty || code.isEmpty) return false;
      final inputHash = hashBackupCode(code);
      final index = hashedCodes.indexOf(inputHash);
      
      if (index == -1) return false;

      // Clone list before mutation to keep state consistent if write fails
      final updatedCodes = List<String>.from(hashedCodes);
      updatedCodes.removeAt(index);
      
      final success = await FirestoreRest.setDoc(
        'users', uid,
        {'backupCodes': updatedCodes},
        merge: true,
      );
      
      if (!success) return false;
      return true;
    } catch (e) {
      debugPrint('Error verifying backup code: $e');
      return false;
    }
  }

  /// Enables MFA for user (stores in Firestore)
  Future<void> enableMfa(String uid, String secret, List<String> backupCodes) async {
    try {
      if (uid.isEmpty) throw ArgumentError('uid must not be empty');
      final hashedCodes = backupCodes.map((code) => hashBackupCode(code)).toList();
      
      await FirestoreRest.setDoc(
        'users', uid,
        {
          'mfaEnabled': true,
          'totpSecret': secret,
          'backupCodes': hashedCodes,
          'mfaEnabledAt': DateTime.now().toIso8601String(),
        },
        merge: true,
      );
    } catch (e) {
      debugPrint('Error enabling MFA: $e');
      rethrow;
    }
  }

  /// Disables MFA for user (removes from Firestore)
  Future<void> disableMfa(String uid) async {
    try {
      if (uid.isEmpty) throw ArgumentError('uid must not be empty');
      await FirestoreRest.setDoc(
        'users', uid,
        {
          'mfaEnabled': false,
          'totpSecret': null,
          'backupCodes': null,
          'mfaDisabledAt': DateTime.now().toIso8601String(),
        },
        merge: true,
      );
    } catch (e) {
      debugPrint('Error disabling MFA: $e');
      rethrow;
    }
  }

  /// Checks if MFA is enabled for user
  Future<bool> isMfaEnabled(String uid) async {
    try {
      if (uid.isEmpty) return false;
      final doc = await FirestoreRest.getDoc('users', uid);
      return doc?['mfaEnabled'] == true;
    } catch (e) {
      debugPrint('Error checking MFA status: $e');
      return false;
    }
  }

  /// Gets TOTP secret for user
  Future<String?> getTotpSecret(String uid) async {
    try {
      if (uid.isEmpty) return null;
      final doc = await FirestoreRest.getDoc('users', uid);
      return doc?['totpSecret'] as String?;
    } catch (e) {
      debugPrint('Error getting TOTP secret: $e');
      return null;
    }
  }

  /// Gets backup codes for user (hashed)
  Future<List<String>> getBackupCodes(String uid) async {
    try {
      if (uid.isEmpty) return [];
      final doc = await FirestoreRest.getDoc('users', uid);
      final codes = doc?['backupCodes'] as List?;
      return codes?.map((e) => e.toString()).toList() ?? [];
    } catch (e) {
      debugPrint('Error getting backup codes: $e');
      return [];
    }
  }
}
