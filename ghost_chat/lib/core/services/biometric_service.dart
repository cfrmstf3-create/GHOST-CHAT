import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Biometric authentication service using local_auth.
///
/// Supports fingerprint and Face ID on supported devices.
/// Gracefully degrades when hardware not available.
/// Local preference only (not synced across devices).
class BiometricService {
  static final BiometricService instance = BiometricService._();
  BiometricService._();

  final LocalAuthentication _localAuth = LocalAuthentication();
  static const String _biometricEnabledKey = 'biometric_enabled';

  /// Checks if biometric authentication is available on device
  Future<bool> isBiometricAvailable() async {
    try {
      // Biometrics only available on mobile platforms
      if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
        return false;
      }

      final canCheckBiometrics = await _localAuth.canCheckBiometrics;
      final isDeviceSupported = await _localAuth.isDeviceSupported();
      
      if (!canCheckBiometrics || !isDeviceSupported) {
        return false;
      }

      final availableBiometrics = await _localAuth.getAvailableBiometrics();
      return availableBiometrics.isNotEmpty;
    } catch (e) {
      debugPrint('Error checking biometric availability: $e');
      return false;
    }
  }

  /// Authenticates user with biometric (fingerprint/FaceID)
  Future<bool> authenticateWithBiometric({String reason = 'Kimliğini doğrula'}) async {
    try {
      if (!await isBiometricAvailable()) {
        return false;
      }

      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: true,
        ),
      );
    } on PlatformException catch (e) {
      debugPrint('Biometric authentication error: ${e.code} - ${e.message}');
      return false;
    } catch (e) {
      debugPrint('Error authenticating with biometric: $e');
      return false;
    }
  }

  /// Enables biometric authentication (stores in SharedPreferences)
  Future<void> enableBiometric() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_biometricEnabledKey, true);
    } catch (e) {
      debugPrint('Error enabling biometric: $e');
    }
  }

  /// Disables biometric authentication (removes from SharedPreferences)
  Future<void> disableBiometric() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_biometricEnabledKey, false);
    } catch (e) {
      debugPrint('Error disabling biometric: $e');
    }
  }

  /// Checks if biometric is enabled in preferences
  Future<bool> isBiometricEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_biometricEnabledKey) ?? false;
    } catch (e) {
      debugPrint('Error checking biometric enabled: $e');
      return false;
    }
  }

  /// Gets list of available biometric types
  Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      if (!await isBiometricAvailable()) {
        return [];
      }
      return await _localAuth.getAvailableBiometrics();
    } catch (e) {
      debugPrint('Error getting available biometrics: $e');
      return [];
    }
  }

  /// Gets a user-friendly name for the biometric type
  String getBiometricTypeName(List<BiometricType> types) {
    if (types.isEmpty) return 'Biyometrik';
    if (types.contains(BiometricType.face)) return 'Yüz Tanıma';
    if (types.contains(BiometricType.fingerprint)) return 'Parmak İzi';
    if (types.contains(BiometricType.iris)) return 'İris Tanıma';
    return 'Biyometrik';
  }

  // TODO: FIDO2/WebAuthn support for hardware-bound security
  // This would require platform-specific implementation and additional packages
  // For now, gracefully degrade to biometric-only authentication
}
