import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// v3.1 / v3.2 servisleri (Grup DM, Etkinlikler, Klasörler, Yönetişim, Botlar)
/// için güvenli Firestore bulut senkronizasyonu yardımcısı.
///
/// Firebase başlatılmamışsa (birim testleri, çevrimdışı mod veya masaüstü REST)
/// sessizce yerel `SharedPreferences` katmanına düşer; hiçbir zaman hata fırlatmaz.
class CloudSyncHelper {
  CloudSyncHelper._();

  static bool get isAvailable {
    try {
      return Firebase.apps.isNotEmpty &&
          FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  static String? get currentUid {
    try {
      if (Firebase.apps.isEmpty) return null;
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setDoc(
    String path,
    Map<String, dynamic> data, {
    bool merge = true,
  }) async {
    if (!isAvailable) return;
    try {
      await FirebaseFirestore.instance.doc(path).set(
        {
          ...data,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        },
        SetOptions(merge: merge),
      );
    } catch (_) {
      // Çevrimdışı veya kural kısıtı — yerel önbellek devrede kalır.
    }
  }

  static Future<void> deleteDoc(String path) async {
    if (!isAvailable) return;
    try {
      await FirebaseFirestore.instance.doc(path).delete();
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> getDoc(String path) async {
    if (!isAvailable) return null;
    try {
      final snap = await FirebaseFirestore.instance.doc(path).get();
      if (!snap.exists) return null;
      return snap.data();
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> queryCollection(
    String collectionPath, {
    String? arrayContainsField,
    Object? arrayContainsValue,
    String? equalsField,
    Object? equalsValue,
    int limit = 100,
  }) async {
    if (!isAvailable) return const [];
    try {
      Query<Map<String, dynamic>> q =
          FirebaseFirestore.instance.collection(collectionPath);
      if (arrayContainsField != null && arrayContainsValue != null) {
        q = q.where(arrayContainsField, arrayContains: arrayContainsValue);
      }
      if (equalsField != null && equalsValue != null) {
        q = q.where(equalsField, isEqualTo: equalsValue);
      }
      final snap = await q.limit(limit).get();
      return snap.docs.map((d) => d.data()).toList();
    } catch (_) {
      return const [];
    }
  }
}
