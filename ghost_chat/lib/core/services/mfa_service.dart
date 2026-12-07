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

  /// Constant-time string comparison to reduce timing side-channels.
  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Private owner-only subcollection path for MFA secrets.
  String _privateCollection(String uid) => 'users/$uid/private';

  @visibleForTesting
  Future<bool> Function(
    String collection,
    String docId,
    Map<String, dynamic> data, {
    bool merge,
  })? docWriterOverride;

  Future<bool> _writeDoc(
    String collection,
    String docId,
    Map<String, dynamic> data, {
    bool merge = false,
  }) {
    final writer = docWriterOverride;
    if (writer != null) {
      return writer(collection, docId, data, merge: merge);
    }
    return FirestoreRest.setDoc(collection, docId, data, merge: merge);
  }

  /// Verifies 6-digit TOTP code with time tolerance (±30s)
  bool verifyTotpCode(String secret, String code) {
    try {
      if (!RegExp(r'^\d{6}$').hasMatch(code)) return false;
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
        if (_constantTimeEquals(code, generatedCode)) return true;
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
      return List.generate(8, (_) => chars[random.nextInt(chars.length)])
          .join();
    });
  }

  /// Hashes backup code using SHA-256
  String hashBackupCode(String code) {
    final bytes = utf8.encode(code.toUpperCase());
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// Verifies backup code and marks it as used (stored in owner-only private doc)
  Future<bool> verifyBackupCode(String uid, String code) async {
    try {
      if (uid.isEmpty || code.isEmpty) return false;
      final inputHash = hashBackupCode(code);

      // Fetch current codes from owner-only private subcollection
      final doc = await FirestoreRest.getDoc(_privateCollection(uid), 'mfa');
      if (doc == null) return false;

      final hashedCodes =
          (doc['backupCodes'] as List?)?.map((e) => e.toString()).toList() ??
              [];

      var matchedIndex = -1;
      for (var i = 0; i < hashedCodes.length; i++) {
        if (_constantTimeEquals(hashedCodes[i], inputHash)) {
          matchedIndex = i;
          break;
        }
      }
      if (matchedIndex == -1) return false;

      // Clone and remove used code
      final updatedCodes = List<String>.from(hashedCodes)
        ..removeAt(matchedIndex);

      final success = await _writeDoc(
        _privateCollection(uid),
        'mfa',
        {
          'backupCodes': updatedCodes,
          'lastBackupCodeUsed': DateTime.now().toIso8601String(),
        },
        merge: true,
      );

      return success;
    } catch (e) {
      debugPrint('Error verifying backup code: $e');
      return false;
    }
  }

  /// Enables MFA for user:
  /// - Stores sensitive `totpSecret` and hashed `backupCodes` ONLY in
  ///   `users/{uid}/private/mfa` (owner-only Firestore rule).
  /// - Writes only non-sensitive `mfaEnabled: true` to `users/{uid}` to comply
  ///   with `modifiesProtectedUserFields()` in `firestore.rules`.
  Future<void> enableMfa(
      String uid, String secret, List<String> backupCodes) async {
    try {
      if (uid.isEmpty) throw ArgumentError('uid must not be empty');
      final hashedCodes =
          backupCodes.map((code) => hashBackupCode(code)).toList();

      final savedPrivate = await _writeDoc(
        _privateCollection(uid),
        'mfa',
        {
          'mfaEnabled': true,
          'totpSecret': secret,
          'backupCodes': hashedCodes,
          'mfaEnabledAt': DateTime.now().toIso8601String(),
        },
        merge: true,
      );
      if (!savedPrivate) {
        throw StateError('MFA gizli verileri güvenli koleksiyona kaydedilemedi');
      }

      // Public user doc only stores non-sensitive flag (protected keys omitted).
      final savedPublic = await _writeDoc(
        'users',
        uid,
        {'mfaEnabled': true},
        merge: true,
      );
      if (!savedPublic) {
        debugPrint('Warning: public mfaEnabled flag update failed for $uid');
      }
    } catch (e) {
      debugPrint('Error enabling MFA: $e');
      rethrow;
    }
  }

  /// Disables MFA for user (removes secrets from private doc and clears public flag)
  Future<void> disableMfa(String uid) async {
    try {
      if (uid.isEmpty) throw ArgumentError('uid must not be empty');
      final disabledPrivate = await _writeDoc(
        _privateCollection(uid),
        'mfa',
        {
          'mfaEnabled': false,
          'totpSecret': null,
          'backupCodes': null,
          'mfaDisabledAt': DateTime.now().toIso8601String(),
        },
        merge: true,
      );
      if (!disabledPrivate) {
        throw StateError('MFA gizli verileri güncellenemedi');
      }

      // Public user doc only stores non-sensitive flag (protected keys omitted).
      final disabledPublic = await _writeDoc(
        'users',
        uid,
        {'mfaEnabled': false},
        merge: true,
      );
      if (!disabledPublic) {
        debugPrint('Warning: public mfaEnabled flag clear failed for $uid');
      }
    } catch (e) {
      debugPrint('Error disabling MFA: $e');
      rethrow;
    }
  }

  /// Checks if MFA is enabled for user
  Future<bool> isMfaEnabled(String uid) async {
    try {
      if (uid.isEmpty) return false;
      final privateDoc =
          await FirestoreRest.getDoc(_privateCollection(uid), 'mfa');
      if (privateDoc != null && privateDoc.containsKey('mfaEnabled')) {
        return privateDoc['mfaEnabled'] == true;
      }
      final doc = await FirestoreRest.getDoc('users', uid);
      return doc?['mfaEnabled'] == true;
    } catch (e) {
      debugPrint('Error checking MFA status: $e');
      return false;
    }
  }

  /// Gets TOTP secret for user from owner-only private subcollection
  Future<String?> getTotpSecret(String uid) async {
    try {
      if (uid.isEmpty) return null;
      final privateDoc =
          await FirestoreRest.getDoc(_privateCollection(uid), 'mfa');
      return privateDoc?['totpSecret'] as String?;
    } catch (e) {
      debugPrint('Error getting TOTP secret: $e');
      return null;
    }
  }

  /// Gets backup codes for user (hashed) from owner-only private subcollection
  Future<List<String>> getBackupCodes(String uid) async {
    try {
      if (uid.isEmpty) return [];
      final privateDoc =
          await FirestoreRest.getDoc(_privateCollection(uid), 'mfa');
      final codes = privateDoc?['backupCodes'] as List?;
      return codes?.map((e) => e.toString()).toList() ?? [];
    } catch (e) {
      debugPrint('Error getting backup codes: $e');
      return [];
    }
  }
}
