import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../security/auth_token_manager.dart';
import 'firestore_rest.dart';
import 'firestore_service.dart';
import 'mssql_api_service.dart';

/// v3.1 / v3.2 servisleri (Grup DM, Etkinlikler, Klasörler, Yönetişim, Botlar)
/// için güvenli Firestore bulut senkronizasyonu yardımcısı.
///
/// Yerel Firebase SDK'sı yoksa (Linux masaüstü) ve aktif REST oturumu varsa
/// otomatik olarak [FirestoreRest] katmanına düşer; oturum yoksa veya
/// çevrimdışıysa sessizce yerel `SharedPreferences` katmanında kalır.
class CloudSyncHelper {
  CloudSyncHelper._();

  static bool _useNativeFirebaseFor(String path) {
    if (MssqlApiService.handlesCollection(path)) return false;
    try {
      return Firebase.apps.isNotEmpty &&
          FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  static bool get isAvailable => currentUid != null;

  static String? get currentUid {
    try {
      if (Firebase.apps.isNotEmpty) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) return uid;
      }
    } catch (_) {}
    final restUid = FirestoreService.restUid;
    if (restUid != null && restUid.isNotEmpty) return restUid;
    final tokenUid = AuthTokenManager.instance.uid;
    if (tokenUid != null && tokenUid.isNotEmpty) return tokenUid;
    return null;
  }

  static ({String collection, String id})? _splitDocPath(String path) {
    final slash = path.lastIndexOf('/');
    if (slash <= 0 || slash >= path.length - 1) return null;
    return (
      collection: path.substring(0, slash),
      id: path.substring(slash + 1),
    );
  }

  static Future<void> setDoc(
    String path,
    Map<String, dynamic> data, {
    bool merge = true,
  }) async {
    if (!isAvailable) return;
    final payload = <String, dynamic>{
      ...data,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    if (_useNativeFirebaseFor(path)) {
      try {
        await FirebaseFirestore.instance
            .doc(path)
            .set(payload, SetOptions(merge: merge));
        return;
      } catch (_) {
        // Çevrimdışı veya kural kısıtı — yerel önbellek devrede kalır.
        return;
      }
    }
    final parts = _splitDocPath(path);
    if (parts == null) return;
    try {
      await FirestoreRest.setDoc(
        parts.collection,
        parts.id,
        payload,
        merge: merge,
      );
    } catch (_) {}
  }

  static Future<void> deleteDoc(String path) async {
    if (!isAvailable) return;
    if (_useNativeFirebaseFor(path)) {
      try {
        await FirebaseFirestore.instance.doc(path).delete();
      } catch (_) {}
      return;
    }
    final parts = _splitDocPath(path);
    if (parts == null) return;
    try {
      await FirestoreRest.deleteDoc(parts.collection, parts.id);
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> getDoc(String path) async {
    if (!isAvailable) return null;
    if (_useNativeFirebaseFor(path)) {
      try {
        final snap = await FirebaseFirestore.instance.doc(path).get();
        if (!snap.exists) return null;
        return snap.data();
      } catch (_) {
        return null;
      }
    }
    final parts = _splitDocPath(path);
    if (parts == null) return null;
    try {
      return await FirestoreRest.getDoc(parts.collection, parts.id);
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
    if (_useNativeFirebaseFor(collectionPath)) {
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
    try {
      if (collectionPath.contains('/')) {
        final slash = collectionPath.lastIndexOf('/');
        if (slash <= 0 || slash >= collectionPath.length - 1) return const [];
        final parent = collectionPath.substring(0, slash);
        final sub = collectionPath.substring(slash + 1);
        var rows = await FirestoreRest.queryUnder(parent, sub, limit: limit);
        if (arrayContainsField != null && arrayContainsValue != null) {
          rows = rows
              .where((r) =>
                  r[arrayContainsField] is List &&
                  (r[arrayContainsField] as List).contains(arrayContainsValue))
              .toList();
        }
        if (equalsField != null && equalsValue != null) {
          rows = rows.where((r) => r[equalsField] == equalsValue).toList();
        }
        return rows;
      }
      final where = <List<dynamic>>[
        if (arrayContainsField != null && arrayContainsValue != null)
          [arrayContainsField, 'array-contains', arrayContainsValue],
        if (equalsField != null && equalsValue != null)
          [equalsField, '==', equalsValue],
      ];
      return await FirestoreRest.query(
        collectionPath,
        where: where,
        limit: limit,
      );
    } catch (_) {
      return const [];
    }
  }
}
