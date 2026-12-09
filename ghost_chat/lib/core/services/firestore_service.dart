import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import '../../firebase_options.dart';
import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';
import '../chat/search_text.dart';
import 'firestore_rest.dart';
import 'mssql_api_service.dart';
import 'push_notification_service.dart';

class E2EEPublicKeyLookup {
  final List<String> keys;
  final bool confirmedMissing;
  final bool transportFailed;

  const E2EEPublicKeyLookup({
    this.keys = const [],
    this.confirmedMissing = false,
    this.transportFailed = false,
  });
}

class FirestoreService {
  /// Linux gibi FirebaseAuth SDK'sı olmayan platformlarda aktif kullanıcı UID'si.
  /// AppDataService tarafından ayarlanır.
  static String? restUid;

  /// Microsoft SQL Server (MSSQL) birincil veritabanı mı?
  static bool get useMssql => MssqlApiService.isEnabled;

  /// Windows ve Linux masaüstünde Firebase Auth REST akışı kullanıldığı için
  /// native C++ `cloud_firestore` eklentisi yerine kimlik doğrulamalı
  /// [FirestoreRest] katmanı kullanılmalıdır.
  static bool get _useNativeFirestore {
    if (kIsWeb) return isAvailable;
    if (Platform.isWindows || Platform.isLinux) return false;
    return isAvailable;
  }

  /// Masaüstünde mesaj akışı REST ile gelir; telefon yerel dinleyici kullanır.
  static bool get liveMessageStream => _useNativeFirestore;

  /// MSSQL aktifse veya yerel Firebase SDK yoksa/masaüstünde devre dışıysa REST/MSSQL katmanını kullan.
  static bool get _rest => useMssql || !_useNativeFirestore;

  /// Mesajlar ve bildirimler Firebase'de kalır: yerel Firebase SDK yoksa veya
  /// masaüstünde native Firestore devre dışıysa Firebase REST'e düşer.
  static bool get _firebaseRest => !_useNativeFirestore;

  static String? get _myUid {
    try {
      final u = _auth?.currentUser?.uid;
      if (u != null) return u;
    } catch (_) {}
    return restUid;
  }

  static bool get isAvailable {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// MSSQL aktifken veya masaüstünde native Firestore devre dışıyken null döner
  /// (böylece profil, gönderi, sunucu, arama vb. otomatik MSSQL/REST'e yönlenir).
  static FirebaseFirestore? get _db {
    if (useMssql || !_useNativeFirestore) return null;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  /// Firebase'de kalan mesajlar ve bildirimler için doğrudan Firestore örneği.
  /// Masaüstünde native C++ SDK yerine REST kullanılması için null döner.
  static FirebaseFirestore? get _firebaseDb {
    if (!_useNativeFirestore) return null;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  static FirebaseAuth? get _auth {
    if (!isAvailable) return null;
    try {
      return FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  static FirebaseDatabase? get _rtdb {
    if (!isAvailable) return null;
    try {
      return FirebaseDatabase.instance;
    } catch (_) {
      return null;
    }
  }

  /// Windows calls use Firestore REST polling as their signaling transport.
  /// The Windows Realtime Database plugin crashes while registering call
  /// query listeners (firebase::Mutex::Acquire receives an invalid handle),
  /// and these RTDB subscriptions duplicate the Firestore signaling path.
  static FirebaseDatabase? get _callRtdb {
    if (kIsWeb || Platform.isWindows) return null;
    return _rtdb;
  }

  // Collections
  static const String _usersCollection = 'users';
  static const String _postsCollection = 'posts';
  static const String _messagesCollection = 'messages';
  static const String _followsCollection = 'follows';
  static const String _blocksCollection = 'blocks';
  static const String _notificationsCollection = 'notifications';
  static const String _likesCollection = 'likes';
  static const String _commentsCollection = 'comments';
  static const String _serversCollection = 'servers';
  static const String _channelsCollection = 'channels';
  static const String _channelMessagesCollection = 'channel_messages';
  static const String _serverMembersCollection = 'server_members';
  static const String _callsCollection = 'calls';
  static const String _reportsCollection = 'reports';
  static const String _announcementsCollection = 'announcements';
  static const String _auditLogsCollection = 'admin_audit_logs';

  static String getChatId(String uid1, String uid2) {
    return uid1.compareTo(uid2) < 0 ? '${uid1}_$uid2' : '${uid2}_$uid1';
  }

  // ========== USER OPERATIONS ==========

  @visibleForTesting
  static Map<String, dynamic> buildCreateUserPayload({
    required String uid,
    required String username,
    required String email,
    String? profileImageUrl,
    String? bio,
    String? fullName,
    String? badge,
    dynamic lastSeen,
    dynamic createdAt,
  }) {
    return <String, dynamic>{
      'uid': uid,
      'username': username,
      'username_lower': username.toLowerCase(),
      'fullName': fullName ?? username,
      'fullName_lower': (fullName ?? username).toLowerCase(),
      'searchTokens': SearchText.indexTokens([
        username,
        fullName ?? username,
        email.contains('@') ? email.split('@').first : email,
      ]),
      'email': email,
      if (profileImageUrl != null) 'profileImageUrl': profileImageUrl,
      'bio': bio ?? '',
      if (badge != null) 'badge': badge,
      'isOnline': true,
      if (lastSeen != null) 'lastSeen': lastSeen,
      if (createdAt != null) 'createdAt': createdAt,
    };
  }

  static Future<void> createUser({
    required String uid,
    required String username,
    required String email,
    String? profileImageUrl,
    String? bio,
    String? fullName,
    String? badge,
  }) async {
    if (_rest) {
      await FirestoreRest.setDoc(
          _usersCollection,
          uid,
          buildCreateUserPayload(
            uid: uid,
            username: username,
            email: email,
            profileImageUrl: profileImageUrl,
            bio: bio,
            fullName: fullName,
            badge: badge,
            lastSeen: DateTime.now(),
          ),
          merge: true);
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_usersCollection).doc(uid).set(
            buildCreateUserPayload(
              uid: uid,
              username: username,
              email: email,
              profileImageUrl: profileImageUrl,
              bio: bio,
              fullName: fullName,
              badge: badge,
              lastSeen: FieldValue.serverTimestamp(),
              createdAt: FieldValue.serverTimestamp(),
            ),
            SetOptions(merge: true),
          );
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> getUserByUid(String uid) async {
    if (_rest) return FirestoreRest.getDoc(_usersCollection, uid);
    final db = _db;
    if (db == null) return null;
    try {
      final doc = await db.collection(_usersCollection).doc(uid).get();
      return doc.data();
    } catch (_) {
      return null;
    }
  }

  static Future<void> updateUserProfile({
    String? fullName,
    String? username,
    String? bio,
    String? profileImageUrl,
    String? badge,
  }) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return;
      final data = <String, dynamic>{
        if (fullName != null) 'fullName': fullName,
        if (fullName != null) 'fullName_lower': fullName.toLowerCase(),
        if (username != null) 'username': username,
        if (username != null) 'username_lower': username.toLowerCase(),
        if (username != null || fullName != null)
          'searchTokens': SearchText.indexTokens([username, fullName]),
        if (bio != null) 'bio': bio,
        if (profileImageUrl != null) 'profileImageUrl': profileImageUrl,
        if (badge != null) 'badge': badge,
      };
      if (data.isNotEmpty) {
        await FirestoreRest.setDoc(_usersCollection, uid, data, merge: true);
      }
      return;
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return;
    final uid = auth.currentUser?.uid;
    if (uid == null) return;

    try {
      await db.collection(_usersCollection).doc(uid).update({
        if (fullName != null) 'fullName': fullName,
        if (fullName != null) 'fullName_lower': fullName.toLowerCase(),
        if (username != null) 'username': username,
        if (username != null) 'username_lower': username.toLowerCase(),
        if (username != null || fullName != null)
          'searchTokens': SearchText.indexTokens([username, fullName]),
        if (bio != null) 'bio': bio,
        if (profileImageUrl != null) 'profileImageUrl': profileImageUrl,
        if (badge != null) 'badge': badge,
      });
    } catch (_) {}
  }

  /// E2EE: Kullanıcının X25519 açık anahtarını profil dokümanına yazar.
  /// (Gizli anahtar asla cihazdan çıkmaz.)
  ///
  /// Açık anahtar hem Firestore'a hem de (var olan MSSQL profiline) yazılır.
  /// MSSQL'de profil satırı yokken kısmi doküman oluşturulmaz; aksi halde
  /// ilişkisel kullanıcı adı/e-posta alanları kimlik yerine geçer.
  static Future<void> publishE2EEPublicKey(
      String uid, String publicKeyB64) async {
    final data = {'e2eePublicKey': publicKeyB64, 'e2eeVersion': 1};
    var wrote = false;
    Object? lastError;

    if (MssqlApiService.handlesCollection(_usersCollection) &&
        !MssqlApiService.isTemporarilyUnavailable) {
      try {
        final existing = await MssqlApiService.getDoc(_usersCollection, uid);
        if (!MssqlApiService.isTemporarilyUnavailable && existing != null) {
          final ok = await MssqlApiService.setDoc(
            _usersCollection,
            uid,
            data,
            merge: true,
          );
          if (ok) wrote = true;
        }
      } catch (e) {
        lastError = e;
      }
    }

    try {
      if (_useNativeFirestore) {
        final db = _db;
        if (db != null) {
          await db.collection(_usersCollection).doc(uid).set(
                data,
                SetOptions(merge: true),
              );
          wrote = true;
        }
      }
    } catch (e) {
      lastError = e;
    }

    if (!_useNativeFirestore || !wrote) {
      try {
        final ok = await FirestoreRest.setDoc(
          _usersCollection,
          uid,
          data,
          merge: true,
          firestoreOnly: true,
        );
        if (ok) wrote = true;
      } catch (e) {
        lastError = e;
      }
    }

    if (!wrote) {
      throw Exception('E2EE açık anahtar yazılamadı: $lastError');
    }
  }

  static String? _e2eeKeyOf(Map<String, dynamic>? doc) {
    final k = doc?['e2eePublicKey'];
    return (k is String && k.isNotEmpty) ? k : null;
  }

  /// E2EE açık anahtarını MSSQL ve Firestore'dan okur.
  ///
  /// MSSQL profili anahtarsız dönerse Firestore'daki anahtar yine de kullanılır.
  /// İki depo farklı anahtar verirse ikisi de döner; çağıran sessizce seçmez.
  /// Ağ hatası, anahtarın silinmesiyle aynı sonuç değildir.
  static Future<E2EEPublicKeyLookup> lookupE2EEPublicKey(String uid) async {
    final keys = <String>[];
    void addKey(String? key) {
      if (key != null && key.isNotEmpty && !keys.contains(key)) {
        keys.add(key);
      }
    }

    var mssqlDocWithoutKey = false;
    if (MssqlApiService.handlesCollection(_usersCollection) &&
        !MssqlApiService.isTemporarilyUnavailable) {
      try {
        final sqlDoc = await MssqlApiService.getDoc(_usersCollection, uid);
        if (!MssqlApiService.isTemporarilyUnavailable) {
          final sqlKey = _e2eeKeyOf(sqlDoc);
          if (sqlKey != null) {
            addKey(sqlKey);
          } else if (sqlDoc != null) {
            mssqlDocWithoutKey = true;
          }
        }
      } catch (e) {
        debugPrint('E2EE MSSQL anahtar okuma: $e');
      }
    }

    FirestoreReadResult firestore;
    if (_useNativeFirestore) {
      try {
        final snap = await _db?.collection(_usersCollection).doc(uid).get();
        if (snap == null) {
          firestore = const FirestoreReadResult(transportFailed: true);
        } else if (!snap.exists) {
          firestore = const FirestoreReadResult(confirmed: true, missing: true);
        } else {
          firestore = FirestoreReadResult(doc: snap.data(), confirmed: true);
        }
      } catch (_) {
        firestore = await FirestoreRest.getDocResult(
          _usersCollection,
          uid,
          firestoreOnly: true,
        );
      }
    } else {
      firestore = await FirestoreRest.getDocResult(
        _usersCollection,
        uid,
        firestoreOnly: true,
      );
    }
    addKey(_e2eeKeyOf(firestore.doc));

    if (keys.isNotEmpty) {
      return E2EEPublicKeyLookup(keys: keys);
    }
    if (firestore.transportFailed) {
      return const E2EEPublicKeyLookup(transportFailed: true);
    }
    if (firestore.confirmed || mssqlDocWithoutKey) {
      return const E2EEPublicKeyLookup(confirmedMissing: true);
    }
    return const E2EEPublicKeyLookup(transportFailed: true);
  }

  /// E2EE: Bir kullanıcının açık anahtarını getirir.
  /// Anahtar yoksa, depolar çelişiyorsa veya okuma doğrulanamadıysa null.
  static Future<String?> fetchE2EEPublicKey(String uid) async {
    final lookup = await lookupE2EEPublicKey(uid);
    if (lookup.keys.length == 1) return lookup.keys.first;
    return null;
  }

  static Future<void> setPresence(String mode) async {
    final uid = _myUid ?? _auth?.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final data = {'presence': mode};
    if (_rest) {
      await FirestoreRest.setDoc(_usersCollection, uid, data, merge: true);
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db
          .collection(_usersCollection)
          .doc(uid)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> setProfileExtras({
    required String customStatus,
    required String activity,
  }) async {
    final uid = _myUid ?? _auth?.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final data = {
      'customStatus': customStatus.length > 80
          ? customStatus.substring(0, 80)
          : customStatus,
      'activity': activity.length > 80 ? activity.substring(0, 80) : activity,
    };
    if (_rest) {
      await FirestoreRest.setDoc(_usersCollection, uid, data, merge: true);
      return;
    }
    try {
      await _db
          ?.collection(_usersCollection)
          .doc(uid)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> patchServer(
      String serverId, Map<String, dynamic> fields) async {
    if (fields.isEmpty) return;
    if (_rest) {
      await FirestoreRest.setDoc(_serversCollection, serverId, fields,
          merge: true);
      return;
    }
    try {
      await _db
          ?.collection(_serversCollection)
          .doc(serverId)
          .set(fields, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> saveServerDesk(
      String serverId, Map<String, dynamic> blob) async {
    final data = {'blob': jsonEncode(blob), 'serverId': serverId};
    if (_rest) {
      await FirestoreRest.setDoc('server_desk', serverId, data, merge: true);
      return;
    }
    try {
      await _db
          ?.collection('server_desk')
          .doc(serverId)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> fetchServerDesk(String serverId) async {
    Map<String, dynamic>? doc;
    if (_rest) {
      doc = await FirestoreRest.getDoc('server_desk', serverId);
    } else {
      try {
        final snap = await _db?.collection('server_desk').doc(serverId).get();
        if (snap != null && snap.exists) {
          doc = Map<String, dynamic>.from(snap.data() ?? {});
        }
      } catch (_) {}
    }
    final raw = doc?['blob'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  static Future<void> createChannelWebhook({
    required String id,
    required String serverId,
    required String channelId,
    required String name,
    required String ownerUid,
    required String tokenHash,
  }) async {
    final data = {
      'id': id,
      'serverId': serverId,
      'channelId': channelId,
      'name': name,
      'ownerUid': ownerUid,
      'tokenHash': tokenHash,
    };
    if (_rest) {
      await FirestoreRest.setDoc('channel_webhooks', id, data, merge: true);
      return;
    }
    try {
      await _db
          ?.collection('channel_webhooks')
          .doc(id)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> publishServerAnnouncement({
    required String serverId,
    required String serverName,
    required String text,
    required String authorUid,
  }) async {
    final id = 'ann_${DateTime.now().microsecondsSinceEpoch}';
    final data = {
      'id': id,
      'serverId': serverId,
      'serverName': serverName,
      'text': text.length > 2000 ? text.substring(0, 2000) : text,
      'authorUid': authorUid,
      'createdAt': DateTime.now().toIso8601String(),
    };
    if (_rest) {
      await FirestoreRest.setDoc('server_announcements', id, data);
      return;
    }
    try {
      await _db?.collection('server_announcements').doc(id).set(data);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> fetchServerAnnouncements(
      List<String> serverIds) async {
    final ids = serverIds.where((e) => e.isNotEmpty).toSet().toList();
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += 10) {
      final end = i + 10 > ids.length ? ids.length : i + 10;
      final chunk = ids.sublist(i, end);
      if (_rest) {
        final rows = await FirestoreRest.query('server_announcements', where: [
          ['serverId', 'in', chunk],
        ]);
        out.addAll(rows);
      } else {
        try {
          final snap = await _db
              ?.collection('server_announcements')
              .where('serverId', whereIn: chunk)
              .get();
          for (final doc in snap?.docs ?? []) {
            out.add(Map<String, dynamic>.from(doc.data()));
          }
        } catch (_) {}
      }
    }
    return out;
  }

  static Future<void> logClientError(String message) async {
    final uid = _myUid ?? _auth?.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final data = {
      'uid': uid,
      'message': message.length > 500 ? message.substring(0, 500) : message,
      'at': DateTime.now().toIso8601String(),
    };
    final id = 'err_${DateTime.now().microsecondsSinceEpoch}';
    if (_rest) {
      await FirestoreRest.setDoc('client_logs', id, data);
      return;
    }
    try {
      await _db?.collection('client_logs').doc(id).set(data);
    } catch (_) {}
  }

  static Future<void> noteChannelSend(String channelId, String uid) async {
    final id = '${channelId}_$uid';
    final data = {
      'channelId': channelId,
      'uid': uid,
      'at': DateTime.now().millisecondsSinceEpoch,
    };
    if (_rest) {
      await FirestoreRest.setDoc('channel_sends', id, data, merge: true);
      return;
    }
    try {
      await _db
          ?.collection('channel_sends')
          .doc(id)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> patchChannel(
      String channelId, Map<String, dynamic> fields) async {
    if (fields.isEmpty) return;
    if (_rest) {
      await FirestoreRest.setDoc(_channelsCollection, channelId, fields,
          merge: true);
      return;
    }
    try {
      await _db
          ?.collection(_channelsCollection)
          .doc(channelId)
          .set(fields, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> patchMemberRoles(
      String serverId, String userId, List<String> roleIds) async {
    final id = '${serverId}_$userId';
    final data = {'roleIds': roleIds};
    if (_rest) {
      final ok = await FirestoreRest.setDoc(_serverMembersCollection, id, data,
          merge: true);
      if (!ok) throw Exception('üye rolleri buluta yazılamadı');
      return;
    }
    final db = _db;
    if (db == null) throw Exception('bulut kapalı');
    await db
        .collection(_serverMembersCollection)
        .doc(id)
        .set(data, SetOptions(merge: true));
  }

  static Future<void> saveUserDesk(
      String uid, Map<String, dynamic> blob) async {
    final data = {'blob': jsonEncode(blob), 'uid': uid};
    if (_rest) {
      await FirestoreRest.setDoc('user_desk', uid, data, merge: true);
      return;
    }
    try {
      await _db
          ?.collection('user_desk')
          .doc(uid)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> fetchUserDesk(String uid) async {
    Map<String, dynamic>? doc;
    if (_rest) {
      doc = await FirestoreRest.getDoc('user_desk', uid);
    } else {
      try {
        final snap = await _db?.collection('user_desk').doc(uid).get();
        if (snap != null && snap.exists) {
          doc = Map<String, dynamic>.from(snap.data() ?? {});
        }
      } catch (_) {}
    }
    final raw = doc?['blob'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  static Future<void> savePollVote({
    required String serverId,
    required String messageId,
    required String uid,
    required int option,
  }) async {
    final id = '${serverId}_${messageId}_$uid';
    final data = {
      'serverId': serverId,
      'messageId': messageId,
      'uid': uid,
      'option': option,
    };
    if (_rest) {
      await FirestoreRest.setDoc('poll_votes', id, data, merge: true);
      return;
    }
    try {
      await _db
          ?.collection('poll_votes')
          .doc(id)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> fetchPollVotes(
      String serverId) async {
    if (_rest) {
      return FirestoreRest.query('poll_votes', where: [
        ['serverId', '==', serverId],
      ]);
    }
    try {
      final snap = await _db
          ?.collection('poll_votes')
          .where('serverId', isEqualTo: serverId)
          .get();
      return [
        for (final doc in snap?.docs ?? [])
          Map<String, dynamic>.from(doc.data())
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> createGroupThread({
    required String id,
    required String name,
    required List<String> members,
  }) async {
    final data = {'id': id, 'name': name, 'members': members};
    if (_firebaseRest) {
      await FirestoreRest.setDoc('group_threads', id, data, merge: true);
      return;
    }
    try {
      await _firebaseDb
          ?.collection('group_threads')
          .doc(id)
          .set(data, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> sendGroupLine({
    required String groupId,
    required String senderUid,
    required String sender,
    required String text,
  }) async {
    final id = 'ln_${DateTime.now().microsecondsSinceEpoch}';
    final data = {
      'senderUid': senderUid,
      'sender': sender,
      'text': text,
      'at': DateTime.now().toIso8601String(),
    };
    if (_firebaseRest) {
      await FirestoreRest.setDoc('group_threads/$groupId/lines', id, data);
      return;
    }
    try {
      await _firebaseDb
          ?.collection('group_threads')
          .doc(groupId)
          .collection('lines')
          .doc(id)
          .set(data);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> fetchMyGroups(String uid) async {
    if (_firebaseRest) {
      return FirestoreRest.query('group_threads', where: [
        ['members', 'array-contains', uid],
      ]);
    }
    try {
      final snap = await _firebaseDb
          ?.collection('group_threads')
          .where('members', arrayContains: uid)
          .get();
      return [
        for (final doc in snap?.docs ?? [])
          Map<String, dynamic>.from(doc.data())
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> fetchGroupLines(
      String groupId) async {
    if (_firebaseRest) {
      return FirestoreRest.queryUnder('group_threads/$groupId', 'lines',
          limit: 80);
    }
    try {
      final snap = await _firebaseDb
          ?.collection('group_threads')
          .doc(groupId)
          .collection('lines')
          .limit(80)
          .get();
      return [
        for (final doc in snap?.docs ?? [])
          Map<String, dynamic>.from(doc.data())
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> setServerFollow({
    required String serverId,
    required bool follow,
  }) async {
    final uid = _myUid ?? _auth?.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final docId = '${uid}_$serverId';
    if (!follow) {
      if (_rest) {
        await FirestoreRest.deleteDoc('server_follows', docId);
      } else {
        try {
          await _db?.collection('server_follows').doc(docId).delete();
        } catch (_) {}
      }
      return;
    }
    final data = {
      'uid': uid,
      'serverId': serverId,
      'createdAt': DateTime.now().toIso8601String(),
    };
    if (_rest) {
      await FirestoreRest.setDoc('server_follows', docId, data, merge: true);
      return;
    }
    try {
      await _db?.collection('server_follows').doc(docId).set(data);
    } catch (_) {}
  }

  static Future<void> updateChannelMessage(
      String messageId, Map<String, dynamic> fields) async {
    if (_firebaseRest) {
      await FirestoreRest.setDoc(_channelMessagesCollection, messageId, fields,
          merge: true);
      return;
    }
    final db = _firebaseDb;
    if (db == null) return;
    try {
      await db
          .collection(_channelMessagesCollection)
          .doc(messageId)
          .set(fields, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> setChannelTyping({
    required String channelId,
    required String uid,
    required String name,
    required bool active,
  }) async {
    final docId = '${channelId}_$uid';
    if (!active) {
      if (_firebaseRest) {
        await FirestoreRest.deleteDoc('channel_typing', docId);
      } else {
        try {
          await _firebaseDb?.collection('channel_typing').doc(docId).delete();
        } catch (_) {}
      }
      return;
    }
    final data = {
      'uid': uid,
      'channelId': channelId,
      'name': name,
      'at': DateTime.now().toIso8601String(),
    };
    if (_firebaseRest) {
      await FirestoreRest.setDoc('channel_typing', docId, data, merge: true);
      return;
    }
    try {
      await _firebaseDb?.collection('channel_typing').doc(docId).set(data);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> fetchChannelTyping(
      String channelId) {
    return FirestoreRest.query(
      'channel_typing',
      where: [
        ['channelId', '==', channelId],
      ],
      limit: 20,
    );
  }

  static Future<void> updateOnlineStatus(bool isOnline) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return;
      await FirestoreRest.setDoc(_usersCollection, uid,
          {'isOnline': isOnline, 'lastSeen': DateTime.now()},
          merge: true);
      return;
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return;
    final uid = auth.currentUser?.uid;
    if (uid == null) return;

    try {
      await db.collection(_usersCollection).doc(uid).update({
        'isOnline': isOnline,
        'lastSeen': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  static Stream<DocumentSnapshot>? getUserStream(String uid) {
    final db = _db;
    if (db == null) return null;
    return db.collection(_usersCollection).doc(uid).snapshots();
  }

  // ========== ARAMA (kullanıcı / gönderi / sunucu) ==========
  //
  // Arama Firebase'dedir. Kayıtlardaki searchTokens alanı katlanmış kelimeyi
  // bulur; eski kayıtlarda username_lower ön eki ve kısa dizin taraması devreye
  // girer. Dizin kısa süreli önbelleğe alınır.

  static const Duration _directoryTtl = Duration(minutes: 3);
  static final Map<String, ({DateTime at, List<Map<String, dynamic>> rows})>
      _directoryCache = {};
  static final Map<String, Future<List<Map<String, dynamic>>>>
      _directoryInflight = {};

  /// Arama önbelleğini temizler (ör. çıkış yapıldığında).
  static void clearSearchCache() {
    _directoryCache.clear();
    _directoryInflight.clear();
  }

  static Map<String, dynamic> _withDocId(String id, Map<String, dynamic> data) {
    final m = Map<String, dynamic>.from(data);
    m['_docId'] = id;
    m['id'] ??= id;
    return m;
  }

  static Future<List<Map<String, dynamic>>> _loadDirectory(
    String collection, {
    required int limit,
    String? orderBy,
  }) async {
    final db = _firebaseDb;
    if (db != null) {
      try {
        final col = db.collection(collection);
        final q =
            orderBy != null ? col.orderBy(orderBy, descending: true) : col;
        final snap = await q.limit(limit).get();
        return snap.docs.map((d) => _withDocId(d.id, d.data())).toList();
      } catch (e) {
        debugPrint('Arama dizini ($collection) native okunamadı: $e');
      }
    }
    return FirestoreRest.query(
      collection,
      orderBy: orderBy,
      descending: orderBy != null,
      limit: limit,
      firestoreOnly: true,
    );
  }

  static Future<List<Map<String, dynamic>>> _cachedDirectory(
    String collection, {
    required int limit,
    String? orderBy,
  }) async {
    final key = '$collection|$limit|${orderBy ?? ''}';
    final cached = _directoryCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _directoryTtl) {
      return cached.rows;
    }
    final pending = _directoryInflight[key];
    if (pending != null) return pending;

    final future = () async {
      try {
        final rows =
            await _loadDirectory(collection, limit: limit, orderBy: orderBy);
        if (rows.isNotEmpty) {
          _directoryCache[key] = (at: DateTime.now(), rows: rows);
          return rows;
        }
      } catch (e) {
        debugPrint('Arama dizini ($collection) okunamadı: $e');
      }
      return cached?.rows ?? const <Map<String, dynamic>>[];
    }();
    _directoryInflight[key] = future;
    try {
      return await future;
    } finally {
      _directoryInflight.remove(key);
    }
  }

  /// `username_lower` / `fullName_lower` alanlarında baştan eşleşen kullanıcılar.
  /// Dizin önbelleğine sığmayan büyük kullanıcı listelerinde de sonuç verir.
  static Future<List<Map<String, dynamic>>> _userPrefixQuery(
      String field, String prefix) async {
    if (prefix.isEmpty) return const [];
    final db = _firebaseDb;
    if (db != null) {
      try {
        final snap = await db
            .collection(_usersCollection)
            .orderBy(field)
            .where(field, isGreaterThanOrEqualTo: prefix)
            .where(field, isLessThan: '$prefix\uf8ff')
            .limit(20)
            .get();
        return snap.docs.map((d) => _withDocId(d.id, d.data())).toList();
      } catch (e) {
        debugPrint('Kullanıcı ön ek araması ($field) native: $e');
      }
    }
    return FirestoreRest.query(
      _usersCollection,
      where: [
        [field, '>=', prefix],
        [field, '<', '$prefix\uf8ff'],
      ],
      orderBy: field,
      limit: 20,
      firestoreOnly: true,
    );
  }

  /// `searchTokens` içinde katlanmış kelimeyi arar. Tek alan, otomatik dizin.
  static Future<List<Map<String, dynamic>>> _tokenQuery(
    String collection,
    String token,
  ) async {
    if (token.length < 2) return const [];
    final db = _firebaseDb;
    if (db != null) {
      try {
        final snap = await db
            .collection(collection)
            .where('searchTokens', arrayContains: token)
            .limit(40)
            .get();
        return snap.docs.map((d) => _withDocId(d.id, d.data())).toList();
      } catch (e) {
        debugPrint('Jeton araması ($collection) native: $e');
      }
    }
    return FirestoreRest.query(
      collection,
      where: [
        ['searchTokens', 'array-contains', token],
      ],
      limit: 40,
      firestoreOnly: true,
    );
  }

  static String _userUid(Map<String, dynamic> m) =>
      '${m['uid'] ?? m['_docId'] ?? m['id'] ?? ''}'.trim();

  /// Kullanıcı adına birebir eşleşen tek kaydı bulur (giriş ekranında
  /// "kullanıcı adıyla giriş" için). Tüm dizini indirmez; tek bir eşitlik
  /// sorgusu yapar. Bulunamazsa veya erişim yoksa null döner.
  static Future<Map<String, dynamic>?> findUserByUsername(
      String username) async {
    final clean = username.trim().replaceFirst(RegExp(r'^@+'), '');
    if (clean.isEmpty) return null;
    final lower = clean.toLowerCase();
    bool same(Map<String, dynamic> m) =>
        SearchText.fold('${m['username'] ?? ''}') == SearchText.fold(clean);
    final db = _firebaseDb;
    if (db != null) {
      try {
        final snap = await db
            .collection(_usersCollection)
            .where('username_lower', isEqualTo: lower)
            .limit(3)
            .get()
            .timeout(const Duration(seconds: 6));
        for (final d in snap.docs) {
          final m = _withDocId(d.id, d.data());
          if (same(m)) return m;
        }
      } catch (e) {
        debugPrint('Kullanıcı adı çözümlenemedi (native): $e');
        return null;
      }
    } else {
      try {
        final rows = await FirestoreRest.query(
          _usersCollection,
          where: [
            ['username_lower', '==', lower],
          ],
          limit: 3,
        ).timeout(const Duration(seconds: 6));
        for (final m in rows) {
          if (same(m)) return m;
        }
      } catch (e) {
        debugPrint('Kullanıcı adı çözümlenemedi (REST): $e');
      }
    }
    final folded = SearchText.tokens(clean);
    if (folded.isEmpty) return null;
    try {
      final rows = await _tokenQuery(_usersCollection, folded.first);
      for (final m in rows) {
        if (same(m)) return m;
      }
    } catch (e) {
      debugPrint('Kullanıcı adı jeton araması: $e');
    }
    return null;
  }

  /// Kullanıcı kaydı aramayla eşleşiyor mu? (kullanıcı adı, ad soyad,
  /// e-postanın @ öncesi; tam e-posta yazılmışsa e-postanın tamamı)
  static bool userMatchesSearch(Map<String, dynamic> u, String rawQuery) {
    final raw = rawQuery.trim();
    final tokens = SearchText.tokens(raw);
    if (tokens.isEmpty) return false;
    final email = '${u['email'] ?? ''}';
    final at = raw.indexOf('@');
    if (at > 0 && email.isNotEmpty) {
      // Tam e-posta ile arama (ör. "ali@ornek.com").
      if (SearchText.fold(email).startsWith(SearchText.fold(raw))) return true;
    }
    final emailLocal = email.contains('@') ? email.split('@').first : email;
    return SearchText.matchesAll(tokens, [
      '${u['username'] ?? ''}',
      '${u['fullName'] ?? ''}',
      '${u['displayName'] ?? ''}',
      emailLocal,
    ]);
  }

  static int _userScore(Map<String, dynamic> u, List<String> tokens) =>
      SearchText.score(
        tokens,
        primary: ['${u['username'] ?? ''}'],
        secondary: ['${u['fullName'] ?? u['displayName'] ?? ''}'],
      );

  static Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final raw = query.trim();
    final tokens = SearchText.tokens(raw);
    if (tokens.isEmpty) return [];

    final results = <String, Map<String, dynamic>>{};
    void take(Iterable<Map<String, dynamic>> rows, {bool trusted = false}) {
      for (final row in rows) {
        final uid = _userUid(row);
        if (uid.isEmpty) continue;
        if (!trusted && !userMatchesSearch(row, raw)) continue;
        final existing = results[uid];
        // Firestore kaydı genelde daha günceldir; alanları birleştir.
        results[uid] = {...?existing, ...row, 'uid': uid};
      }
    }

    final tasks = <Future<void>>[];
    if (useMssql && !MssqlApiService.isTemporarilyUnavailable) {
      tasks.add(() async {
        try {
          final res = await MssqlApiService.searchAll(raw, scope: 'users', limit: 25)
              .timeout(const Duration(seconds: 4));
          take(res.users, trusted: true);
        } catch (_) {}
      }());
    }

    final lowerPrefix = SearchText.storedLowerPrefix(raw);
    if (lowerPrefix != null) {
      for (final field in const ['username_lower', 'fullName_lower']) {
        tasks.add(() async {
          try {
            take(await _userPrefixQuery(field, lowerPrefix));
          } catch (_) {}
        }());
      }
    }
    tasks.add(() async {
      try {
        take(await _tokenQuery(_usersCollection, tokens.first));
      } catch (_) {}
    }());
    tasks.add(() async {
      try {
        take(await _cachedDirectory(_usersCollection,
            limit: 1000, orderBy: 'lastSeen'));
      } catch (e) {
        debugPrint('Firestore searchUsers error: $e');
      }
    }());

    await Future.wait(tasks);

    final list = results.values.toList()
      ..sort((a, b) => _userScore(b, tokens).compareTo(_userScore(a, tokens)));
    return list.length > 40 ? list.sublist(0, 40) : list;
  }

  /// Gönderi araması: içerik, #etiket, yazar adı ve kullanıcı adı.
  static Future<List<Map<String, dynamic>>> searchPosts(String query) async {
    final raw = query.trim();
    final tokens = SearchText.tokens(raw);
    if (tokens.isEmpty) return [];

    final results = <String, Map<String, dynamic>>{};
    void take(Iterable<Map<String, dynamic>> rows) {
      for (final row in rows) {
        final id = '${row['_docId'] ?? row['id'] ?? ''}'.trim();
        if (id.isEmpty || results.containsKey(id)) continue;
        if (row['isDeleted'] == true) continue;
        final matches = SearchText.matchesAll(tokens, [
          '${row['contentText'] ?? row['content'] ?? ''}',
          '${row['tag'] ?? ''}',
          '${row['authorUsername'] ?? ''}',
          '${row['authorName'] ?? ''}',
        ]);
        if (!matches) continue;
        results[id] = {...row, '_docId': id, 'id': id};
      }
    }

    final tasks = <Future<void>>[];
    if (useMssql && !MssqlApiService.isTemporarilyUnavailable) {
      tasks.add(() async {
        try {
          final res = await MssqlApiService.searchAll(raw, scope: 'posts', limit: 30)
              .timeout(const Duration(seconds: 4));
          take(res.posts);
        } catch (_) {}
      }());
    }
    tasks.add(() async {
      try {
        take(await _tokenQuery(_postsCollection, tokens.first));
      } catch (_) {}
    }());
    tasks.add(() async {
      try {
        take(await _cachedDirectory(_postsCollection,
            limit: 400, orderBy: 'createdAt'));
      } catch (e) {
        debugPrint('Firestore searchPosts error: $e');
      }
    }());
    await Future.wait(tasks);
    final list = results.values.toList()
      ..sort((a, b) {
        int s(Map<String, dynamic> m) => SearchText.score(
              tokens,
              primary: ['${m['contentText'] ?? m['content'] ?? ''}'],
              secondary: [
                '${m['authorUsername'] ?? ''}',
                '${m['tag'] ?? ''}',
              ],
            );
        return s(b).compareTo(s(a));
      });
    return list.length > 40 ? list.sublist(0, 40) : list;
  }

  /// Sunucu araması: ad, açıklama, davet kodu, kategori ve etiketler.
  static Future<List<Map<String, dynamic>>> searchServers(String query) async {
    final raw = query.trim();
    final tokens = SearchText.tokens(raw);
    if (tokens.isEmpty) return [];

    final results = <String, Map<String, dynamic>>{};
    void take(Iterable<Map<String, dynamic>> rows) {
      for (final row in rows) {
        final id = '${row['id'] ?? row['_docId'] ?? ''}'.trim();
        if (id.isEmpty || results.containsKey(id)) continue;
        if (id.startsWith('srv_topluyo_')) continue;
        final tags = row['tags'];
        final matches = SearchText.matchesAll(tokens, [
          '${row['name'] ?? ''}',
          '${row['description'] ?? ''}',
          '${row['code'] ?? ''}',
          '${row['category'] ?? ''}',
          if (tags is List) ...tags.map((t) => '$t'),
        ]);
        if (!matches) continue;
        results[id] = {...row, 'id': id};
      }
    }

    final tasks = <Future<void>>[];
    if (useMssql && !MssqlApiService.isTemporarilyUnavailable) {
      tasks.add(() async {
        try {
          final res =
              await MssqlApiService.searchAll(raw, scope: 'servers', limit: 20)
              .timeout(const Duration(seconds: 4));
          take(res.servers);
        } catch (_) {}
      }());
    }
    tasks.add(() async {
      try {
        take(await _tokenQuery(_serversCollection, tokens.first));
      } catch (_) {}
    }());
    tasks.add(() async {
      try {
        take(await _cachedDirectory(_serversCollection, limit: 400));
      } catch (e) {
        debugPrint('Firestore searchServers error: $e');
      }
    }());
    await Future.wait(tasks);

    final list = results.values.toList()
      ..sort((a, b) {
        int s(Map<String, dynamic> m) => SearchText.score(
              tokens,
              primary: ['${m['name'] ?? ''}', '${m['code'] ?? ''}'],
              secondary: ['${m['description'] ?? ''}'],
            );
        return s(b).compareTo(s(a));
      });
    return list.length > 30 ? list.sublist(0, 30) : list;
  }

  static Future<List<Map<String, dynamic>>> getAllUsers(
      {int limit = 50}) async {
    if (_rest) return FirestoreRest.query(_usersCollection, limit: limit);
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_usersCollection)
          .orderBy('lastSeen', descending: true)
          .limit(limit)
          .get();
      return snapshot.docs.map((doc) => doc.data()).toList();
    } catch (_) {
      try {
        final fallback =
            await db.collection(_usersCollection).limit(limit).get();
        return fallback.docs.map((doc) => doc.data()).toList();
      } catch (_) {
        return [];
      }
    }
  }

  // ========== POST OPERATIONS ==========

  static Future<String> createPost({
    required String contentText,
    String? mediaUrl,
    String? mediaType,
    String? tag,
    String? authorName,
    String? authorUsername,
    String? authorAvatar,
    String? id,
  }) async {
    final defaultId = id ?? 'post_${DateTime.now().millisecondsSinceEpoch}';
    final searchTokens = SearchText.indexTokens([
      contentText,
      tag ?? '#genel',
      authorUsername,
      authorName,
    ]);
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return defaultId;
      await FirestoreRest.setDoc(_postsCollection, defaultId, {
        'id': defaultId,
        'authorUid': uid,
        'authorName': authorName ?? 'Hayalet',
        'authorUsername': authorUsername ?? 'hayalet',
        'authorAvatar': authorAvatar,
        'content': contentText,
        'contentText': contentText,
        'mediaUrl': mediaUrl,
        'mediaType': mediaType,
        'tag': tag ?? '#genel',
        'searchTokens': searchTokens,
        'likesCount': 0,
        'commentsCount': 0,
        'createdAt': DateTime.now(),
      });
      return defaultId;
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return defaultId;
    final uid = auth.currentUser?.uid;
    if (uid == null) return defaultId;

    try {
      final data = {
        'id': defaultId,
        'authorUid': uid,
        'authorName': authorName ?? 'Hayalet',
        'authorUsername': authorUsername ?? 'hayalet',
        'authorAvatar': authorAvatar,
        'content': contentText,
        'contentText': contentText,
        'mediaUrl': mediaUrl,
        'mediaType': mediaType,
        'tag': tag ?? '#genel',
        'searchTokens': searchTokens,
        'likesCount': 0,
        'commentsCount': 0,
        'createdAt': FieldValue.serverTimestamp(),
      };
      await db.collection(_postsCollection).doc(defaultId).set(data);
      return defaultId;
    } catch (_) {
      return defaultId;
    }
  }

  static Stream<QuerySnapshot> getFeedPostsStream({int limit = 30}) {
    final db = _db;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_postsCollection)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Future<List<Map<String, dynamic>>> getFeedPosts(
      {int limit = 20}) async {
    if (_rest) {
      return FirestoreRest.query(_postsCollection,
          orderBy: 'createdAt', descending: true, limit: limit);
    }
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_postsCollection)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();

      final posts = <Map<String, dynamic>>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        data['id'] = doc.id;
        posts.add(data);
      }
      return posts;
    } catch (_) {
      return [];
    }
  }

  static DateTime _parseCreatedAt(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw is Timestamp) return raw.toDate();
    if (raw is String) return DateTime.tryParse(raw) ?? DateTime(1970);
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    return DateTime(1970);
  }

  static Future<List<Map<String, dynamic>>> getUserPosts(String uid,
      {int limit = 20}) async {
    if (uid.isEmpty) return [];
    if (_rest || _db == null) {
      final rows = await FirestoreRest.query(
        _postsCollection,
        where: [
          ['authorUid', '==', uid],
        ],
      );
      final mapped = rows.map((row) {
        final copy = Map<String, dynamic>.from(row);
        copy['id'] ??= copy['_docId'];
        return copy;
      }).toList()
        ..sort((a, b) => _parseCreatedAt(b['createdAt'])
            .compareTo(_parseCreatedAt(a['createdAt'])));
      return mapped.take(limit).toList();
    }
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_postsCollection)
          .where('authorUid', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();

      return snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> deletePost(String postId) async {
    if (_rest) return FirestoreRest.deleteDoc(_postsCollection, postId);
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_postsCollection).doc(postId).delete();
    } catch (_) {}
  }

  // ========== LIKE OPERATIONS ==========

  static Future<void> likePost(String postId) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return;
      await FirestoreRest.setDoc(_likesCollection, '${uid}_$postId',
          {'userUid': uid, 'postId': postId, 'createdAt': DateTime.now()});
      await FirestoreRest.increment(_postsCollection, postId, 'likesCount', 1);
      return;
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return;
    final uid = auth.currentUser?.uid;
    if (uid == null) return;

    try {
      final likeId = '${uid}_$postId';
      await db.collection(_likesCollection).doc(likeId).set({
        'userUid': uid,
        'postId': postId,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await db.collection(_postsCollection).doc(postId).update({
        'likesCount': FieldValue.increment(1),
      });
    } catch (_) {}
  }

  static Future<void> unlikePost(String postId) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return;
      await FirestoreRest.deleteDoc(_likesCollection, '${uid}_$postId');
      await FirestoreRest.increment(_postsCollection, postId, 'likesCount', -1);
      return;
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return;
    final uid = auth.currentUser?.uid;
    if (uid == null) return;

    try {
      final likeId = '${uid}_$postId';
      await db.collection(_likesCollection).doc(likeId).delete();

      await db.collection(_postsCollection).doc(postId).update({
        'likesCount': FieldValue.increment(-1),
      });
    } catch (_) {}
  }

  static Future<bool> isPostLiked(String postId) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null || uid.isEmpty) return false;
      final doc =
          await FirestoreRest.getDoc(_likesCollection, '${uid}_$postId');
      return doc != null;
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return false;
    final uid = auth.currentUser?.uid;
    if (uid == null) return false;

    try {
      final likeId = '${uid}_$postId';
      final doc = await db.collection(_likesCollection).doc(likeId).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  // ========== COMMENT OPERATIONS ==========

  @visibleForTesting
  static Map<String, dynamic> buildCommentPayload({
    required String authorUid,
    required String postId,
    required String content,
    String? username,
    dynamic createdAt,
  }) {
    return <String, dynamic>{
      'authorUid': authorUid,
      'username': username ?? 'hayalet',
      'postId': postId,
      'content': content,
      if (createdAt != null) 'createdAt': createdAt,
    };
  }

  @visibleForTesting
  static Map<String, dynamic> normalizeCommentDoc(
    Map<String, dynamic> raw, [
    String? docId,
  ]) {
    final out = Map<String, dynamic>.from(raw);
    if (docId != null && docId.isNotEmpty) {
      out['id'] ??= docId;
      out['_docId'] ??= docId;
    } else if (out['_docId'] != null) {
      out['id'] ??= out['_docId'];
    }
    final author = '${out['authorUid'] ?? out['userUid'] ?? ''}';
    final content = '${out['content'] ?? out['text'] ?? ''}';
    if (author.isNotEmpty) {
      out['authorUid'] = author;
      out['userUid'] = author;
    }
    out['content'] = content;
    out['text'] = content;
    return out;
  }

  static Future<String> addComment({
    required String postId,
    required String text,
    String? username,
  }) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return '';
      final id = await FirestoreRest.addDoc(
        _commentsCollection,
        buildCommentPayload(
          authorUid: uid,
          postId: postId,
          content: text,
          username: username,
          createdAt: DateTime.now(),
        ),
      );
      await FirestoreRest.increment(
          _postsCollection, postId, 'commentsCount', 1);
      return id ?? '';
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return '';
    final uid = auth.currentUser?.uid;
    if (uid == null) return '';

    try {
      final docRef = await db.collection(_commentsCollection).add(
            buildCommentPayload(
              authorUid: uid,
              postId: postId,
              content: text,
              username: username,
              createdAt: FieldValue.serverTimestamp(),
            ),
          );

      await db.collection(_postsCollection).doc(postId).update({
        'commentsCount': FieldValue.increment(1),
      });

      return docRef.id;
    } catch (_) {
      return '';
    }
  }

  static Future<List<Map<String, dynamic>>> getPostComments(
      String postId) async {
    if (postId.isEmpty) return [];
    if (_rest || _db == null) {
      final rows = await FirestoreRest.query(
        _commentsCollection,
        where: [
          ['postId', '==', postId],
        ],
      );
      final normalized = rows.map((r) => normalizeCommentDoc(r)).toList()
        ..sort((a, b) => _parseCreatedAt(a['createdAt'])
            .compareTo(_parseCreatedAt(b['createdAt'])));
      return normalized;
    }
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_commentsCollection)
          .where('postId', isEqualTo: postId)
          .orderBy('createdAt', descending: false)
          .get();

      return snapshot.docs
          .map((doc) => normalizeCommentDoc(doc.data(), doc.id))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Stream<QuerySnapshot> getPostCommentsStream(String postId) {
    final db = _db;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_commentsCollection)
          .where('postId', isEqualTo: postId)
          .orderBy('createdAt', descending: false)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static const String _contactsCollection = 'user_contacts';

  // ========== FOLLOW OPERATIONS ==========

  static Future<void> followUser(String followedUid,
      {String? currentUid}) async {
    final uid = currentUid ?? _auth?.currentUser?.uid ?? restUid;
    if (uid == null || uid.isEmpty || followedUid.isEmpty) return;

    final followId = '${uid}_$followedUid';
    if (_rest) {
      await FirestoreRest.setDoc(_followsCollection, followId, {
        'followerUid': uid,
        'followedUid': followedUid,
        'createdAt': DateTime.now(),
      });
      // Karşı tarafa bildirim gönder
      try {
        final mutual = await areMutualFollowers(followedUid, currentUid: uid);
        await createNotification(
          userUid: followedUid,
          type: mutual ? 'gt' : 'follow',
          title: mutual ? 'Karşılıklı takip' : 'Yeni takipçi',
          body: mutual
              ? 'Karşılıklı takipleştiniz. Artık mesajlaşabilirsiniz.'
              : 'Seni takip etti. Mesajlaşmak için sen de geri takip et.',
          relatedUserUid: uid,
        );
        if (mutual) {
          await createNotification(
            userUid: uid,
            type: 'gt',
            title: 'Karşılıklı takip',
            body: 'Karşılıklı takipleştiniz. Artık mesajlaşabilirsiniz.',
            relatedUserUid: followedUid,
          );
        }
      } catch (_) {}
      return;
    }
    final db = _db;
    if (db == null) return;

    try {
      await db.collection(_followsCollection).doc(followId).set({
        'followerUid': uid,
        'followedUid': followedUid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      try {
        final mutual = await areMutualFollowers(followedUid, currentUid: uid);
        await createNotification(
          userUid: followedUid,
          type: mutual ? 'gt' : 'follow',
          title: mutual ? 'Karşılıklı takip' : 'Yeni takipçi',
          body: mutual
              ? 'Karşılıklı takipleştiniz. Artık mesajlaşabilirsiniz.'
              : 'Seni takip etti. Mesajlaşmak için sen de geri takip et.',
          relatedUserUid: uid,
        );
        if (mutual) {
          await createNotification(
            userUid: uid,
            type: 'gt',
            title: 'Karşılıklı takip',
            body: 'Karşılıklı takipleştiniz. Artık mesajlaşabilirsiniz.',
            relatedUserUid: followedUid,
          );
        }
      } catch (_) {}
    } catch (_) {}
  }

  static Future<void> unfollowUser(String followedUid,
      {String? currentUid}) async {
    final uid = currentUid ?? _auth?.currentUser?.uid ?? restUid;
    if (uid == null || uid.isEmpty || followedUid.isEmpty) return;

    final followId = '${uid}_$followedUid';
    if (_rest) {
      await FirestoreRest.deleteDoc(_followsCollection, followId);
      return;
    }
    final db = _db;
    if (db == null) return;

    try {
      await db.collection(_followsCollection).doc(followId).delete();
    } catch (_) {}
  }

  static Future<bool> isFollowing(String otherUid, {String? currentUid}) async {
    final uid = currentUid ?? _auth?.currentUser?.uid ?? restUid;
    if (uid == null || uid.isEmpty || otherUid.isEmpty) return false;

    final followId = '${uid}_$otherUid';
    if (_rest) {
      final doc = await FirestoreRest.getDoc(_followsCollection, followId);
      return doc != null;
    }
    final db = _db;
    if (db == null) return false;

    try {
      final doc = await db.collection(_followsCollection).doc(followId).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> areMutualFollowers(String otherUid,
      {String? currentUid}) async {
    final uid = currentUid ?? _auth?.currentUser?.uid ?? restUid;
    if (uid == null || uid.isEmpty || otherUid.isEmpty) return false;
    if (uid == otherUid) return true; // Kendi kendisiyle konuşabilir

    final followId1 = '${uid}_$otherUid';
    final followId2 = '${otherUid}_$uid';

    if (_rest) {
      final doc1 = await FirestoreRest.getDoc(_followsCollection, followId1);
      final doc2 = await FirestoreRest.getDoc(_followsCollection, followId2);
      return doc1 != null && doc2 != null;
    }
    final db = _db;
    if (db == null) return false;

    try {
      final doc1 = await db.collection(_followsCollection).doc(followId1).get();
      final doc2 = await db.collection(_followsCollection).doc(followId2).get();
      return doc1.exists && doc2.exists;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> getFollowers(String uid) async {
    if (_rest) {
      final res = await FirestoreRest.query(_followsCollection, where: [
        ['followedUid', '==', uid]
      ]);
      final uids = res
          .map((d) => '${d['followerUid'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      return await fetchUsersByIds(uids);
    }
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_followsCollection)
          .where('followedUid', isEqualTo: uid)
          .get();

      final followers = <Map<String, dynamic>>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final userDoc = await db
            .collection(_usersCollection)
            .doc(data['followerUid'])
            .get();
        if (userDoc.exists && userDoc.data() != null) {
          followers.add(userDoc.data()!);
        }
      }
      return followers;
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getFollowing(String uid) async {
    if (_rest) {
      final res = await FirestoreRest.query(_followsCollection, where: [
        ['followerUid', '==', uid]
      ]);
      final uids = res
          .map((d) => '${d['followedUid'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      return await fetchUsersByIds(uids);
    }
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_followsCollection)
          .where('followerUid', isEqualTo: uid)
          .get();

      final following = <Map<String, dynamic>>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final userDoc = await db
            .collection(_usersCollection)
            .doc(data['followedUid'])
            .get();
        if (userDoc.exists && userDoc.data() != null) {
          following.add(userDoc.data()!);
        }
      }
      return following;
    } catch (_) {
      return [];
    }
  }

  // ========== CONTACTS SYNC OPERATIONS ==========

  static Future<void> saveUserContact(String contactUid,
      {String? currentUid}) async {
    final uid = currentUid ?? _auth?.currentUser?.uid ?? restUid;
    if (uid == null || uid.isEmpty || contactUid.isEmpty || uid == contactUid) {
      return;
    }

    final contactDocId = '${uid}_$contactUid';
    final data = {
      'ownerUid': uid,
      'contactUid': contactUid,
      'savedAt': DateTime.now(),
    };
    if (_rest) {
      await FirestoreRest.setDoc(_contactsCollection, contactDocId, data);
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_contactsCollection).doc(contactDocId).set(data);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> fetchUserContacts(
      String uid) async {
    if (uid.isEmpty) return [];
    if (_rest) {
      final res = await FirestoreRest.query(_contactsCollection, where: [
        ['ownerUid', '==', uid]
      ]);
      final uids = res
          .map((c) => '${c['contactUid'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      return await fetchUsersByIds(uids);
    }
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_contactsCollection)
          .where('ownerUid', isEqualTo: uid)
          .get();
      final uids = snapshot.docs
          .map((d) => '${d.data()['contactUid'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      return await fetchUsersByIds(uids);
    } catch (_) {
      return [];
    }
  }

  // ========== BLOCK OPERATIONS ==========

  static Future<void> blockUser(String blockedUid) async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty || blockedUid.isEmpty) return;
    final blockId = '${uid}_$blockedUid';
    if (_rest) {
      await FirestoreRest.setDoc(_blocksCollection, blockId, {
        'blockerUid': uid,
        'blockedUid': blockedUid,
        'createdAt': DateTime.now(),
      });
      return;
    }
    final db = _db;
    if (db == null) return;

    try {
      await db.collection(_blocksCollection).doc(blockId).set({
        'blockerUid': uid,
        'blockedUid': blockedUid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  static Future<void> unblockUser(String blockedUid) async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty || blockedUid.isEmpty) return;
    final blockId = '${uid}_$blockedUid';
    if (_rest) {
      await FirestoreRest.deleteDoc(_blocksCollection, blockId);
      return;
    }
    final db = _db;
    if (db == null) return;

    try {
      await db.collection(_blocksCollection).doc(blockId).delete();
    } catch (_) {}
  }

  static Future<bool> isBlocked(String otherUid) async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty || otherUid.isEmpty) return false;
    final blockId = '${uid}_$otherUid';
    if (_rest) {
      final doc = await FirestoreRest.getDoc(_blocksCollection, blockId);
      return doc != null;
    }
    final db = _db;
    if (db == null) return false;

    try {
      final doc = await db.collection(_blocksCollection).doc(blockId).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> getBlockedUsers() async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty) return [];
    if (_rest) {
      final docs = await FirestoreRest.query(_blocksCollection, where: [
        ['blockerUid', '==', uid],
      ]);
      final uids = docs
          .map((d) => '${d['blockedUid'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      return await fetchUsersByIds(uids);
    }
    final db = _db;
    if (db == null) return [];

    try {
      final snapshot = await db
          .collection(_blocksCollection)
          .where('blockerUid', isEqualTo: uid)
          .get();

      final blocked = <Map<String, dynamic>>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final userDoc =
            await db.collection(_usersCollection).doc(data['blockedUid']).get();
        if (userDoc.exists && userDoc.data() != null) {
          blocked.add(userDoc.data()!);
        }
      }
      return blocked;
    } catch (_) {
      return [];
    }
  }

  // ========== CHAT OPERATIONS (DIRECT MESSAGING) ==========

  @visibleForTesting
  static Future<String> Function(Map<String, dynamic> payload)?
      sendMessageOverrideForTesting;

  @visibleForTesting
  static Future<void> Function(String messageId, String newMessageText)?
      editMessageOverrideForTesting;

  static Future<String> sendMessage({
    required String receiverUid,
    required String messageText,
    String? mediaUrl,
    String? audioDataUri,
    int? audioDurationSec,
    String? replyToId,
    String? replyToText,
    String? replyToSender,
    String? senderUid,
    String? senderUsername,
    String? id,
    String ghostLife = '',
    DateTime? ghostExpiresAt,
    bool? isEncrypted,
  }) async {
    final defaultId = id ?? 'msg_${DateTime.now().millisecondsSinceEpoch}';
    final currentUidAny = senderUid ?? _myUid;
    if (currentUidAny == null) return defaultId;
    final msgData = <String, dynamic>{
      'id': defaultId,
      'senderUid': currentUidAny,
      'receiverUid': receiverUid,
      'senderUsername': senderUsername ?? 'hayalet',
      'messageText': messageText,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (mediaUrl != null) 'imageUrl': mediaUrl,
      if (audioDataUri != null) 'audioDataUri': audioDataUri,
      if (audioDurationSec != null) 'audioDurationSec': audioDurationSec,
      if (replyToId != null) 'replyToId': replyToId,
      if (replyToText != null) 'replyToText': replyToText,
      if (replyToSender != null) 'replyToSender': replyToSender,
      'isEdited': false,
      'reactions': <String, String>{},
      'chatId': getChatId(currentUidAny, receiverUid),
      'participants': [currentUidAny, receiverUid],
      'isRead': false,
      if (ghostLife.isNotEmpty) 'ghostLife': ghostLife,
      if (ghostExpiresAt != null)
        'ghostExpiresAt': ghostExpiresAt.toIso8601String(),
      if (isEncrypted != null) 'isEncrypted': isEncrypted,
    };
    final testOverride = sendMessageOverrideForTesting;
    if (testOverride != null) {
      return testOverride(msgData);
    }
    if (_firebaseRest) {
      await FirestoreRest.setDoc(_messagesCollection, defaultId,
          {...msgData, 'createdAt': DateTime.now()});
      return defaultId;
    }
    final db = _firebaseDb;
    if (db == null) return defaultId;

    try {
      await db
          .collection(_messagesCollection)
          .doc(defaultId)
          .set({...msgData, 'createdAt': FieldValue.serverTimestamp()});
      return defaultId;
    } catch (e) {
      debugPrint('FirestoreService.sendMessage hatası: $e');
      rethrow;
    }
  }

  static Future<void> consumeGhostMessage(String messageId) async {
    if (messageId.isEmpty) return;
    final fields = {
      'messageText': '·',
      'ghostOpenedAt': DateTime.now().toIso8601String(),
      'mediaUrl': '',
      'imageUrl': '',
      'audioDataUri': '',
      'isRead': true,
    };
    if (_firebaseRest) {
      await FirestoreRest.setDoc(_messagesCollection, messageId, fields,
          merge: true);
      return;
    }
    final db = _firebaseDb;
    if (db == null) return;
    try {
      await db
          .collection(_messagesCollection)
          .doc(messageId)
          .set(fields, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Mesajı düzenler ve `isEdited: true` işaretler.
  static Future<void> editMessage(
    String messageId,
    String newMessageText, {
    bool? isEncrypted,
  }) async {
    if (messageId.isEmpty) return;
    final testOverride = editMessageOverrideForTesting;
    if (testOverride != null) {
      await testOverride(messageId, newMessageText);
      return;
    }
    if (_firebaseRest) {
      await FirestoreRest.setDoc(
        _messagesCollection,
        messageId,
        {
          'messageText': newMessageText,
          'isEdited': true,
          'editedAt': DateTime.now().toIso8601String(),
          if (isEncrypted != null) 'isEncrypted': isEncrypted,
        },
        merge: true,
      );
      return;
    }
    try {
      await _firebaseDb?.collection(_messagesCollection).doc(messageId).update({
        'messageText': newMessageText,
        'isEdited': true,
        'editedAt': FieldValue.serverTimestamp(),
        if (isEncrypted != null) 'isEncrypted': isEncrypted,
      });
    } catch (_) {}
  }

  /// Mesajı siler.
  static Future<void> deleteMessage(String messageId) async {
    if (messageId.isEmpty) return;
    if (_firebaseRest) {
      await FirestoreRest.deleteDoc(_messagesCollection, messageId);
      return;
    }
    try {
      await _firebaseDb
          ?.collection(_messagesCollection)
          .doc(messageId)
          .delete();
    } catch (_) {}
  }

  /// Mesaja emoji tepkisi ekler veya aynı emoji ise kaldırır.
  static Future<void> toggleMessageReaction(
      String messageId, String uid, String emoji) async {
    if (messageId.isEmpty || uid.isEmpty) return;
    if (_firebaseRest) {
      final doc = await FirestoreRest.getDoc(_messagesCollection, messageId);
      final current = Map<String, dynamic>.from(
          (doc?['reactions'] as Map?) ?? <String, dynamic>{});
      if (current[uid] == emoji) {
        current.remove(uid);
      } else {
        current[uid] = emoji;
      }
      await FirestoreRest.setDoc(
        _messagesCollection,
        messageId,
        {'reactions': current},
        merge: true,
      );
      return;
    }
    final db = _firebaseDb;
    if (db == null) return;
    try {
      final ref = db.collection(_messagesCollection).doc(messageId);
      final snap = await ref.get();
      final reactions = Map<String, dynamic>.from(
          (snap.data()?['reactions'] as Map?) ?? <String, dynamic>{});
      if (reactions[uid] == emoji) {
        reactions.remove(uid);
      } else {
        reactions[uid] = emoji;
      }
      await ref.update({'reactions': reactions});
    } catch (_) {}
  }

  /// Karşı taraftan gelen okunmamış tüm mesajları okundu (`isRead: true`) işaretler.
  static Future<void> markConversationRead(String otherUid) async {
    final myUid = _myUid;
    if (myUid == null || myUid.isEmpty || otherUid.isEmpty) return;
    final chatId = getChatId(myUid, otherUid);

    if (_firebaseRest) {
      try {
        final docs = await FirestoreRest.query(
          _messagesCollection,
          where: [
            ['chatId', '==', chatId]
          ],
        );
        for (final d in docs) {
          if (d['senderUid'] == otherUid && d['isRead'] != true) {
            final id = '${d['id'] ?? d['_id'] ?? ''}';
            if (id.isNotEmpty) {
              unawaited(FirestoreRest.setDoc(
                  _messagesCollection, id, {'isRead': true},
                  merge: true));
            }
          }
        }
      } catch (_) {}
      return;
    }

    final db = _firebaseDb;
    if (db == null) return;
    try {
      final snap = await db
          .collection(_messagesCollection)
          .where('chatId', isEqualTo: chatId)
          .where('isRead', isEqualTo: false)
          .get();
      for (final doc in snap.docs) {
        if (doc.data()['senderUid'] == otherUid) {
          unawaited(doc.reference.update({'isRead': true}));
        }
      }
    } catch (_) {}
  }

  /// Sohbette gerçek zamanlı "yazıyor..." durumunu günceller.
  static Future<void> setTypingStatus(String otherUid, bool isTyping) async {
    final myUid = _myUid;
    if (myUid == null || myUid.isEmpty || otherUid.isEmpty) return;
    final chatId = getChatId(myUid, otherUid);
    final ts = isTyping
        ? DateTime.now().toIso8601String()
        : DateTime.fromMillisecondsSinceEpoch(0).toIso8601String();
    final payload = <String, dynamic>{
      'participants': [myUid, otherUid],
      'typing_$myUid': ts,
    };

    if (_firebaseRest) {
      await FirestoreRest.setDoc('chats', chatId, payload, merge: true);
      return;
    }
    try {
      await _firebaseDb
          ?.collection('chats')
          .doc(chatId)
          .set(payload, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Karşı tarafın yazıyor durumunu canlı izler (son 5 sn içinde güncellendiyse `true`).
  static Stream<bool> watchPartnerTyping(String otherUid) {
    final myUid = _myUid;
    if (myUid == null || myUid.isEmpty || otherUid.isEmpty) {
      return Stream.value(false);
    }
    final chatId = getChatId(myUid, otherUid);
    final field = 'typing_$otherUid';

    bool parseActive(Map<String, dynamic>? data) {
      final raw = data?[field];
      if (raw is! String) return false;
      final dt = DateTime.tryParse(raw);
      if (dt == null) return false;
      return DateTime.now().difference(dt).inSeconds.abs() < 6;
    }

    final db = _firebaseDb;
    if (!_firebaseRest && db != null) {
      return db
          .collection('chats')
          .doc(chatId)
          .snapshots()
          .map((snap) => parseActive(snap.data()));
    }

    final controller = StreamController<bool>.broadcast();
    final timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (controller.isClosed) return;
      final doc = await FirestoreRest.getDoc('chats', chatId);
      if (!controller.isClosed) {
        controller.add(parseActive(doc));
      }
    });
    controller.onCancel = timer.cancel;
    return controller.stream;
  }

  static Stream<QuerySnapshot> getChatMessagesStream(String otherUid,
      {String? currentUid}) {
    final db = _firebaseDb;
    if (db == null) return const Stream.empty();

    final myUid = currentUid ?? _myUid;
    if (myUid == null || myUid.isEmpty) return const Stream.empty();

    final chatId = getChatId(myUid, otherUid);

    try {
      return db
          .collection(_messagesCollection)
          .where('chatId', isEqualTo: chatId)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Stream<QuerySnapshot> getUserAllMessagesStream(String uid) {
    final db = _firebaseDb;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_messagesCollection)
          .where('participants', arrayContains: uid)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Future<void> markMessageAsRead(String messageId) async {
    if (messageId.isEmpty) return;
    if (_firebaseRest) {
      await FirestoreRest.setDoc(
          _messagesCollection, messageId, {'isRead': true},
          merge: true);
      return;
    }
    final db = _firebaseDb;
    if (db == null) return;
    try {
      await db.collection(_messagesCollection).doc(messageId).update({
        'isRead': true,
      });
    } catch (_) {}
  }

  static Future<int> getUnreadMessageCount(String otherUid) async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty || otherUid.isEmpty) return 0;
    if (_firebaseRest) {
      final docs = await FirestoreRest.query(_messagesCollection, where: [
        ['senderUid', '==', otherUid],
        ['receiverUid', '==', uid],
        ['isRead', '==', false],
      ]);
      return docs.length;
    }
    final db = _firebaseDb;
    if (db == null) return 0;

    try {
      final snapshot = await db
          .collection(_messagesCollection)
          .where('senderUid', isEqualTo: otherUid)
          .where('receiverUid', isEqualTo: uid)
          .where('isRead', isEqualTo: false)
          .get();

      return snapshot.docs.length;
    } catch (_) {
      return 0;
    }
  }

  // ========== NOTIFICATION OPERATIONS ==========

  static Future<void> createNotification({
    required String userUid,
    required String type,
    required String title,
    String? body,
    String? relatedUserUid,
    String? relatedEntityId,
    bool sendPush = true,
  }) async {
    final fromUid = _auth?.currentUser?.uid ?? restUid ?? '';
    final payload = <String, dynamic>{
      'userUid': userUid,
      'type': type,
      'title': title,
      'body': body,
      'relatedUserUid': relatedUserUid,
      if (relatedEntityId != null) 'relatedEntityId': relatedEntityId,
      if (fromUid.isNotEmpty) 'fromUid': fromUid,
      'isRead': false,
    };
    if (_firebaseRest) {
      await FirestoreRest.addDoc(_notificationsCollection, {
        ...payload,
        'createdAt': DateTime.now(),
      });
    } else {
      final db = _firebaseDb;
      if (db == null) return;
      await db.collection(_notificationsCollection).add({
        ...payload,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    if (sendPush && fromUid.isNotEmpty && fromUid != userUid) {
      unawaited(PushNotificationService.instance.sendPushToUser(
        targetUid: userUid,
        title: title,
        body: body ?? '',
        fromUid: fromUid,
      ));
    }
  }

  /// Oturum açmış kullanıcının bildirimleri. Sıralama istemcide; ek index gerekmez.
  static Stream<List<Map<String, dynamic>>> watchNotifications(String uid) {
    final db = _firebaseDb;
    if (_firebaseRest || db == null || uid.isEmpty) return const Stream.empty();
    return db
        .collection(_notificationsCollection)
        .where('userUid', isEqualTo: uid)
        .limit(40)
        .snapshots()
        .map((snap) => snap.docs.map((d) {
              final m = Map<String, dynamic>.from(d.data());
              m['_docId'] = d.id;
              return m;
            }).toList());
  }

  static Stream<QuerySnapshot> getNotificationsStream() {
    final db = _firebaseDb;
    final auth = _auth;
    if (db == null || auth == null) return const Stream.empty();
    try {
      final uid = auth.currentUser?.uid;
      if (uid == null) return const Stream.empty();
      return db
          .collection(_notificationsCollection)
          .where('userUid', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(50)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Future<int> getUnreadNotificationCount() async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty) return 0;
    if (_firebaseRest) {
      final docs = await FirestoreRest.query(_notificationsCollection, where: [
        ['userUid', '==', uid],
        ['isRead', '==', false],
      ]);
      return docs.length;
    }
    final db = _firebaseDb;
    if (db == null) return 0;
    try {
      final snapshot = await db
          .collection(_notificationsCollection)
          .where('userUid', isEqualTo: uid)
          .where('isRead', isEqualTo: false)
          .get();
      return snapshot.docs.length;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> markNotificationAsRead(String notificationId) async {
    if (_firebaseRest) {
      await FirestoreRest.setDoc(
          _notificationsCollection, notificationId, {'isRead': true},
          merge: true);
      return;
    }
    final db = _firebaseDb;
    if (db == null) return;
    try {
      await db.collection(_notificationsCollection).doc(notificationId).update({
        'isRead': true,
      });
    } catch (_) {}
  }

  static Future<void> markAllNotificationsAsRead() async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty) return;
    if (_firebaseRest) {
      try {
        final docs = await FirestoreRest.query(
          _notificationsCollection,
          where: [
            ['userUid', '==', uid],
            ['isRead', '==', false],
          ],
        );
        for (final doc in docs) {
          final id = '${doc['_docId'] ?? doc['id'] ?? ''}';
          if (id.isNotEmpty) {
            await FirestoreRest.setDoc(
              _notificationsCollection,
              id,
              {'isRead': true},
              merge: true,
            );
          }
        }
      } catch (_) {}
      return;
    }
    final db = _firebaseDb;
    if (db == null) return;
    try {
      final snapshot = await db
          .collection(_notificationsCollection)
          .where('userUid', isEqualTo: uid)
          .where('isRead', isEqualTo: false)
          .get();
      final batch = db.batch();
      for (final doc in snapshot.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();
    } catch (_) {}
  }

  // ========== SERVER & CHANNEL OPERATIONS ==========

  static Future<void> createServer({
    required String id,
    required String name,
    required String iconEmoji,
    required String description,
    required String ownerId,
    String? imageUrl,
    String? bannerUrl,
    String? category,
    String? code,
    List<Map<String, String>>? channels,
  }) async {
    final searchTokens = SearchText.indexTokens([
      name,
      description,
      code,
      category ?? 'Topluluk',
    ]);
    final specs = (channels != null && channels.isNotEmpty)
        ? channels
        : [
            {'id': '${id}_0_genel', 'name': 'genel', 'type': 'text'},
            {'id': '${id}_1_ses-odası', 'name': 'ses-odası', 'type': 'voice'},
          ];
    if (_rest) {
      final now = DateTime.now();
      final serverOk = await FirestoreRest.setDoc(_serversCollection, id, {
        'id': id,
        'name': name,
        'iconEmoji': iconEmoji,
        'description': description,
        'ownerId': ownerId,
        if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
        if (bannerUrl != null && bannerUrl.isNotEmpty) 'bannerUrl': bannerUrl,
        if (code != null && code.isNotEmpty) 'code': code,
        'memberCount': 1,
        'category': category ?? 'Topluluk',
        'searchTokens': searchTokens,
        'createdAt': now,
      });
      if (!serverOk) {
        throw StateError('Sunucu buluta yazılamadı');
      }
      var pos = 0;
      for (final ch in specs) {
        final chId = ch['id'] ?? '${id}_$pos';
        await FirestoreRest.setDoc(_channelsCollection, chId, {
          'id': chId,
          'serverId': id,
          'name': ch['name'] ?? 'kanal',
          'type': ch['type'] ?? 'text',
          'position': pos,
          'createdAt': now,
        });
        pos++;
      }
      await FirestoreRest.setDoc(_serverMembersCollection, '${id}_$ownerId', {
        'id': '${id}_$ownerId',
        'serverId': id,
        'userId': ownerId,
        'nickname': '',
        'roleIds': ['owner'],
        'joinedAt': now,
      });
      return;
    }
    final db = _db;
    if (db == null) throw StateError('bulut kapalı');
    final now = FieldValue.serverTimestamp();
    await db.collection(_serversCollection).doc(id).set({
      'id': id,
      'name': name,
      'iconEmoji': iconEmoji,
      'description': description,
      'ownerId': ownerId,
      if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      if (bannerUrl != null && bannerUrl.isNotEmpty) 'bannerUrl': bannerUrl,
      if (code != null && code.isNotEmpty) 'code': code,
      'memberCount': 1,
      'category': category ?? 'Topluluk',
      'searchTokens': searchTokens,
      'createdAt': now,
    });
    var pos = 0;
    for (final ch in specs) {
      final chId = ch['id'] ?? '${id}_$pos';
      await db.collection(_channelsCollection).doc(chId).set({
        'id': chId,
        'serverId': id,
        'name': ch['name'] ?? 'kanal',
        'type': ch['type'] ?? 'text',
        'position': pos,
        'createdAt': now,
      });
      pos++;
    }
    final memberId = '${id}_$ownerId';
    await db.collection(_serverMembersCollection).doc(memberId).set({
      'id': memberId,
      'serverId': id,
      'userId': ownerId,
      'nickname': '',
      'roleIds': ['owner'],
      'joinedAt': now,
    });
  }

  static Stream<QuerySnapshot> getServersStream() {
    final db = _db;
    if (db == null) return const Stream.empty();
    try {
      return db.collection(_serversCollection).snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Future<void> joinServer({
    required String serverId,
    required String userId,
    String? nickname,
  }) async {
    if (_rest) {
      await FirestoreRest.setDoc(
          _serverMembersCollection,
          '${serverId}_$userId',
          {
            'id': '${serverId}_$userId',
            'serverId': serverId,
            'userId': userId,
            'nickname': nickname ?? '',
            'roleIds': <String>[],
            'joinedAt': DateTime.now(),
          },
          merge: true);
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      final memberId = '${serverId}_$userId';
      await db.collection(_serverMembersCollection).doc(memberId).set({
        'id': memberId,
        'serverId': serverId,
        'userId': userId,
        'nickname': nickname ?? '',
        'roleIds': <String>[],
        'joinedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Ses odasına girmeden önce `server_members/{serverId}_{uid}` kaydının
  /// gerçekten var olduğunu doğrular; yoksa oluşturur.
  ///
  /// LiveKit token worker'ı bu kaydı Firestore'dan okur. Katılım sırasında
  /// yazma sessizce başarısız olduysa (çevrimdışı, kota, ağ) kullanıcı SFU'dan
  /// reddedilip Mesh'e düşüyordu. Sahip için kayıt gerekmez.
  static Future<bool> ensureServerMembership({
    required String serverId,
    required String userId,
    String ownerId = '',
  }) async {
    if (serverId.isEmpty || userId.isEmpty) return false;
    if (ownerId.isNotEmpty && ownerId == userId) return true;
    final memberId = '${serverId}_$userId';
    final data = <String, dynamic>{
      'id': memberId,
      'serverId': serverId,
      'userId': userId,
      'nickname': '',
      'roleIds': <String>[],
    };
    try {
      if (_rest) {
        final existing =
            await FirestoreRest.getDoc(_serverMembersCollection, memberId);
        if (existing != null) return true;
        return await FirestoreRest.setDoc(_serverMembersCollection, memberId,
            {...data, 'joinedAt': DateTime.now()});
      }
      final db = _db;
      if (db == null) return false;
      final ref = db.collection(_serverMembersCollection).doc(memberId);
      final snap = await ref.get();
      if (snap.exists) return true;
      // merge'siz set: kayıt yoksa "create" kuralı uygulanır.
      await ref.set({...data, 'joinedAt': FieldValue.serverTimestamp()});
      return true;
    } catch (e) {
      debugPrint('ensureServerMembership $memberId: $e');
      return false;
    }
  }

  static Future<void> leaveServer({
    required String serverId,
    required String userId,
  }) async {
    if (_rest) {
      return FirestoreRest.deleteDoc(
          _serverMembersCollection, '${serverId}_$userId');
    }
    final db = _db;
    if (db == null) return;
    try {
      final memberId = '${serverId}_$userId';
      await db.collection(_serverMembersCollection).doc(memberId).delete();
    } catch (_) {}
  }

  static Future<String?> _uploadServerAssetViaRest({
    required String objectPath,
    required Uint8List bytes,
    required String contentType,
    required String uid,
  }) async {
    try {
      final idToken = await AuthTokenManager.instance.getValidIdToken();
      if (idToken == null || idToken.isEmpty) return null;

      final bucket = DefaultFirebaseOptions.currentPlatform.storageBucket ??
          'ghost-chat-ae9f9.firebasestorage.app';
      final boundary = 'ghost_srv_${DateTime.now().microsecondsSinceEpoch}';
      final metaJson = jsonEncode({
        'name': objectPath,
        'contentType': contentType,
        'metadata': {'uploadedBy': uid},
      });

      final bodyBuilder = BytesBuilder(copy: false)
        ..add(utf8.encode(
          '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '$metaJson\r\n'
          '--$boundary\r\n'
          'Content-Type: $contentType\r\n\r\n',
        ))
        ..add(bytes)
        ..add(utf8.encode('\r\n--$boundary--\r\n'));

      final uri = Uri.parse(
        'https://firebasestorage.googleapis.com/v0/b/$bucket/o?uploadType=multipart',
      );
      final resp = await SecureHttp.client
          .post(
            uri,
            headers: {
              'Content-Type': 'multipart/related; boundary=$boundary',
              'Authorization': 'Bearer $idToken',
            },
            body: bodyBuilder.takeBytes(),
          )
          .timeout(const Duration(seconds: 20));

      if (resp.statusCode != 200 && resp.statusCode != 201) {
        return null;
      }
      final data = jsonDecode(resp.body);
      final encodedPath = Uri.encodeComponent(objectPath);
      final rawTokens = data is Map ? data['downloadTokens']?.toString() : null;
      final token = rawTokens
          ?.split(',')
          .map((t) => t.trim())
          .firstWhere((t) => t.isNotEmpty, orElse: () => '');
      final base =
          'https://firebasestorage.googleapis.com/v0/b/$bucket/o/$encodedPath?alt=media';
      return (token != null && token.isNotEmpty)
          ? '$base&token=${Uri.encodeQueryComponent(token)}'
          : base;
    } catch (e) {
      debugPrint('FirestoreService._uploadServerAssetViaRest error: $e');
      return null;
    }
  }

  /// Upload server banner image to Firebase Storage.
  /// Returns the download URL on success, null on failure/offline.
  static Future<String?> uploadServerBanner(
      String serverId, File imageFile) async {
    try {
      // Validate banner dimensions (must be landscape, 3:1 to 5:1 aspect ratio)
      final bytes = await imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();

      final aspectRatio = width / height;
      if (aspectRatio < 3.0 || aspectRatio > 5.0) {
        throw ArgumentError(
            'Banner görseli yatay ve 3:1 ile 5:1 oranında olmalıdır. Yüklenen: ${width}x$height');
      }

      final uid = _myUid ?? AuthTokenManager.instance.uid;
      if (uid == null || uid.isEmpty) return null;

      final path = 'servers/$serverId/banner.jpg';
      if (!_rest && isAvailable) {
        try {
          final storage = FirebaseStorage.instance;
          final ref = storage.ref().child(path);
          final uploadTask = await ref.putFile(
            imageFile,
            SettableMetadata(
              contentType: 'image/jpeg',
              customMetadata: {'uploadedBy': uid},
            ),
          );
          return await uploadTask.ref.getDownloadURL();
        } catch (e) {
          debugPrint('Native uploadServerBanner failed, trying REST: $e');
        }
      }

      return await _uploadServerAssetViaRest(
        objectPath: path,
        bytes: bytes,
        contentType: 'image/jpeg',
        uid: uid,
      );
    } on ArgumentError {
      rethrow;
    } catch (e) {
      debugPrint('FirestoreService.uploadServerBanner error: $e');
      return null;
    }
  }

  /// Upload server logo image to Firebase Storage.
  /// Returns the download URL on success, null on failure/offline.
  static Future<String?> uploadServerLogo(
      String serverId, File imageFile) async {
    try {
      // Validate logo dimensions (must be square, 0.9:1 to 1.1:1 aspect ratio)
      final bytes = await imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();

      final aspectRatio = width / height;
      if (aspectRatio < 0.9 || aspectRatio > 1.1) {
        throw ArgumentError(
            'Logo görseli kare (yaklaşık 1:1 oran) olmalıdır. Yüklenen: ${width}x$height');
      }

      final uid = _myUid ?? AuthTokenManager.instance.uid;
      if (uid == null || uid.isEmpty) return null;

      final path = 'servers/$serverId/logo.png';
      if (!_rest && isAvailable) {
        try {
          final storage = FirebaseStorage.instance;
          final ref = storage.ref().child(path);
          final uploadTask = await ref.putFile(
            imageFile,
            SettableMetadata(
              contentType: 'image/png',
              customMetadata: {'uploadedBy': uid},
            ),
          );
          return await uploadTask.ref.getDownloadURL();
        } catch (e) {
          debugPrint('Native uploadServerLogo failed, trying REST: $e');
        }
      }

      return await _uploadServerAssetViaRest(
        objectPath: path,
        bytes: bytes,
        contentType: 'image/png',
        uid: uid,
      );
    } on ArgumentError {
      rethrow;
    } catch (e) {
      debugPrint('FirestoreService.uploadServerLogo error: $e');
      return null;
    }
  }

  /// Update server banner and/or logo URLs in Firestore.
  static Future<void> updateServerImages(
    String serverId, {
    String? bannerUrl,
    String? logoUrl,
  }) async {
    if (_rest) {
      final updates = <String, dynamic>{};
      if (bannerUrl != null) updates['bannerUrl'] = bannerUrl;
      if (logoUrl != null) updates['logoUrl'] = logoUrl;
      if (updates.isEmpty) return;

      await FirestoreRest.setDoc(_serversCollection, serverId, updates,
          merge: true);
      return;
    }

    final db = _db;
    if (db == null) return;

    try {
      final updates = <String, dynamic>{};
      if (bannerUrl != null) updates['bannerUrl'] = bannerUrl;
      if (logoUrl != null) updates['logoUrl'] = logoUrl;
      if (updates.isEmpty) return;

      await db.collection(_serversCollection).doc(serverId).update(updates);
    } catch (e) {
      debugPrint('FirestoreService.updateServerImages error: $e');
    }
  }

  static Future<void> createChannel({
    required String channelId,
    required String serverId,
    required String name,
    required String type,
    required int position,
    String world = '',
  }) async {
    if (_rest) {
      await FirestoreRest.setDoc(_channelsCollection, channelId, {
        'id': channelId,
        'serverId': serverId,
        'name': name,
        'type': type,
        'position': position,
        'world': world,
        'createdAt': DateTime.now(),
      });
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_channelsCollection).doc(channelId).set({
        'id': channelId,
        'serverId': serverId,
        'name': name,
        'type': type,
        'position': position,
        'world': world,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('FirestoreService.createChannel hatası: $e');
    }
  }

  /// Sunucunun kanallarını canlı olarak dinler (yeni açılan ses/metin kanalları
  /// tüm üyelerde anında görünür).
  static Stream<List<Map<String, dynamic>>> watchServerChannels(
      String serverId) {
    if (serverId.isEmpty) return const Stream.empty();
    if (_rest) {
      final controller =
          StreamController<List<Map<String, dynamic>>>.broadcast();
      Timer? timer;
      Future<void> fetch() async {
        if (controller.isClosed) return;
        final docs = await FirestoreRest.query(
          _channelsCollection,
          where: [
            ['serverId', '==', serverId],
          ],
        );
        if (!controller.isClosed) {
          controller.add(docs);
        }
      }

      fetch();
      timer = Timer.periodic(const Duration(seconds: 6), (_) => fetch());
      controller.onCancel = () {
        timer?.cancel();
        if (!controller.isClosed) controller.close();
      };
      return controller.stream;
    }
    final db = _db;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_channelsCollection)
          .where('serverId', isEqualTo: serverId)
          .snapshots()
          .map((snap) => snap.docs
              .map((d) => <String, dynamic>{'_docId': d.id, ...d.data()})
              .toList());
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Future<void> deleteChannel(String channelId) async {
    if (_rest) {
      await FirestoreRest.deleteDoc(_channelsCollection, channelId);
      final msgs =
          await FirestoreRest.query(_channelMessagesCollection, where: [
        ['channelId', '==', channelId]
      ]);
      for (final m in msgs) {
        await FirestoreRest.deleteDoc(_channelMessagesCollection, m['_docId']);
      }
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_channelsCollection).doc(channelId).delete();
      final msgs = await db
          .collection(_channelMessagesCollection)
          .where('channelId', isEqualTo: channelId)
          .get();
      final batch = db.batch();
      for (final doc in msgs.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (_) {}
  }

  static Stream<QuerySnapshot> getServerChannelsStream(String serverId) {
    final db = _db;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_channelsCollection)
          .where('serverId', isEqualTo: serverId)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Future<void> sendChannelMessage({
    required String channelId,
    required String text,
    required String senderUid,
    required String senderUsername,
    String? id,
    String? replyToText,
    String? replyToSender,
  }) async {
    final msgId = id ?? 'cmsg_${DateTime.now().millisecondsSinceEpoch}';
    final payload = <String, dynamic>{
      'id': msgId,
      'channelId': channelId,
      'text': text,
      'senderUid': senderUid,
      'senderUsername': senderUsername,
      'createdAt': DateTime.now(),
      if (replyToText != null && replyToText.isNotEmpty)
        'replyToText': replyToText,
      if (replyToSender != null && replyToSender.isNotEmpty)
        'replyToSender': replyToSender,
    };
    if (_firebaseRest) {
      final ok = await FirestoreRest.setDoc(
          _channelMessagesCollection, msgId, payload);
      if (!ok) throw Exception('bulut yazması reddedildi');
      return;
    }
    final db = _firebaseDb;
    if (db == null) throw Exception('bulut kapalı');
    payload['createdAt'] = FieldValue.serverTimestamp();
    await db.collection(_channelMessagesCollection).doc(msgId).set(payload);
  }

  static Stream<QuerySnapshot> getChannelMessagesStream(String channelId) {
    final db = _firebaseDb;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_channelMessagesCollection)
          .where('channelId', isEqualTo: channelId)
          .orderBy('createdAt', descending: false)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Stream<QuerySnapshot> getServerMembersStream(String serverId) {
    final db = _db;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_serverMembersCollection)
          .where('serverId', isEqualTo: serverId)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  // ========== CALL & SIGNALING OPERATIONS ==========

  /// Eski / askıda kalmış 'ringing' çağrıları temizle (yalnızca arayan kendi çağrılarını iptal eder)
  static Future<void> cancelOldRingingCalls({
    required String callerUid,
    required String receiverUid,
  }) async {
    final currentUid = _myUid;
    final effectiveCallerUid =
        (currentUid != null && currentUid.isNotEmpty) ? currentUid : callerUid;
    if (effectiveCallerUid.isEmpty) return;

    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap = await db
            .collection(_callsCollection)
            .where('callerUid', isEqualTo: effectiveCallerUid)
            .where('status', isEqualTo: 'ringing')
            .get();
        for (final doc in snap.docs) {
          await doc.reference
              .set({'status': 'cancelled'}, SetOptions(merge: true));
        }
        return;
      } catch (_) {}
    }

    try {
      final docs = await FirestoreRest.query(_callsCollection, where: [
        ['callerUid', '==', effectiveCallerUid],
        ['status', '==', 'ringing'],
      ]);
      for (final d in docs) {
        final id = '${d['callId'] ?? d['_docId'] ?? d['id'] ?? ''}';
        if (id.isNotEmpty) {
          await FirestoreRest.setDoc(
            _callsCollection,
            id,
            {'status': 'cancelled'},
            merge: true,
          );
        }
      }
    } catch (_) {}
  }

  static Future<String> initiateCall({
    required String callId,
    required String callerUid,
    required String callerName,
    String? callerAvatar,
    required String receiverUid,
    required String callType, // 'voice' or 'video'
    bool sfuDisabled = false,
  }) async {
    // 1. Önceki askıda kalan çağrıları iptal et
    await cancelOldRingingCalls(callerUid: callerUid, receiverUid: receiverUid);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final callData = {
      'callId': callId,
      'callerUid': callerUid,
      'callerName': callerName,
      'callerAvatar': callerAvatar,
      'receiverUid': receiverUid,
      'callType': callType,
      'sfuDisabled': sfuDisabled,
      'status': 'ringing',
      'timestamp': nowMs,
      'createdAt': DateTime.now().toIso8601String(),
    };

    final db = _db;
    if (!_rest && db != null) {
      try {
        await db.collection(_callsCollection).doc(callId).set({
          ...callData,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        return callId;
      } catch (e) {
        debugPrint('initiateCall db error: $e');
      }
    }
    try {
      await FirestoreRest.setDoc(_callsCollection, callId, callData,
          merge: true);
    } catch (_) {}

    return callId;
  }

  /// Evrensel Arama Güncelleme Dinleyicisi (Native Firestore veya REST Polling)
  static Stream<Map<String, dynamic>> listenToCallUpdates(String callId) {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    Timer? pollTimer;
    StreamSubscription? nativeSub;

    final db = _db;
    if (!_rest && db != null) {
      try {
        bool hadExisted = false;
        nativeSub = db
            .collection(_callsCollection)
            .doc(callId)
            .snapshots()
            .listen((snap) {
          if (controller.isClosed) return;
          if (snap.exists && snap.data() != null) {
            hadExisted = true;
            controller.add(Map<String, dynamic>.from(snap.data()!));
          } else if (hadExisted) {
            // Sadece daha önce var olup daha sonra silindiyse sonlandı bildir
            controller.add({'status': 'ended'});
          }
        }, onError: (_) {});
      } catch (_) {}
    } else {
      // REST: 1.5 sn aralıklarla çağrı durumunu kontrol eder
      String lastStatus = '';
      pollTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) async {
        if (controller.isClosed) {
          pollTimer?.cancel();
          return;
        }
        try {
          final doc = await FirestoreRest.getDoc(_callsCollection, callId);
          if (controller.isClosed) return;
          if (doc != null) {
            final status = doc['status']?.toString() ?? '';
            if (status != lastStatus ||
                doc.containsKey('answer') ||
                doc.containsKey('acceptedAt')) {
              lastStatus = status;
              controller.add(doc);
            }
          }
        } catch (_) {}
      });
    }

    controller.onCancel = () {
      nativeSub?.cancel();
      pollTimer?.cancel();
    };

    return controller.stream;
  }

  /// Evrensel Gelen Arama Dinleyicisi (Tüm platformlar, REST + Native)
  static Stream<Map<String, dynamic>?> listenToIncomingCallsStream(
      String receiverUid) {
    final controller = StreamController<Map<String, dynamic>?>.broadcast();
    Timer? pollTimer;
    StreamSubscription? nativeSub;

    final db = _db;
    if (!_rest && db != null) {
      try {
        nativeSub = db
            .collection(_callsCollection)
            .where('receiverUid', isEqualTo: receiverUid)
            .where('status', isEqualTo: 'ringing')
            .snapshots()
            .listen((snap) {
          if (controller.isClosed) return;
          if (snap.docs.isNotEmpty) {
            final now = DateTime.now().millisecondsSinceEpoch;
            // 60 saniyeden eski çağrıları filtrele
            final validDocs = snap.docs.where((d) {
              final data = d.data();
              final ts = data['timestamp'] as num? ??
                  (data['createdAt'] is Timestamp
                      ? (data['createdAt'] as Timestamp).millisecondsSinceEpoch
                      : 0);
              return ts == 0 || (now - ts) < 60000;
            }).toList();

            if (validDocs.isNotEmpty) {
              // En yenisini al (son gelen çağrı)
              validDocs.sort((a, b) {
                final ta = (a.data())['timestamp'] as num? ?? 0;
                final tb = (b.data())['timestamp'] as num? ?? 0;
                return tb.compareTo(ta);
              });
              final newestDoc = validDocs.first;
              final data = Map<String, dynamic>.from(newestDoc.data());
              data['callId'] = newestDoc.id;
              controller.add(data);
              return;
            }
          }
          controller.add(null);
        }, onError: (_) {});
      } catch (_) {}
    } else {
      // REST Polling: Yalnızca yerel SDK yoksa 2.5 sn aralıklarla sorgular
      String lastRingingCallId = '';
      pollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) async {
        if (controller.isClosed) {
          pollTimer?.cancel();
          return;
        }
        try {
          final docs = await FirestoreRest.query(_callsCollection, where: [
            ['receiverUid', '==', receiverUid],
            ['status', '==', 'ringing'],
          ]);
          if (controller.isClosed) return;
          if (docs.isNotEmpty) {
            final now = DateTime.now().millisecondsSinceEpoch;
            final validDocs = docs.where((d) {
              final ts = d['timestamp'] as num? ?? 0;
              return ts == 0 || (now - ts) < 60000;
            }).toList();

            if (validDocs.isNotEmpty) {
              validDocs.sort((a, b) {
                final ta = a['timestamp'] as num? ?? 0;
                final tb = b['timestamp'] as num? ?? 0;
                return tb.compareTo(ta);
              });
              final first = Map<String, dynamic>.from(validDocs.first);
              final cid = first['callId']?.toString() ??
                  first['_docId']?.toString() ??
                  '';
              first['callId'] = cid;
              if (cid != lastRingingCallId) {
                lastRingingCallId = cid;
                controller.add(first);
              }
              return;
            }
          }
          if (lastRingingCallId.isNotEmpty) {
            lastRingingCallId = '';
            controller.add(null);
          }
        } catch (_) {}
      });
    }

    controller.onCancel = () {
      nativeSub?.cancel();
      pollTimer?.cancel();
    };

    return controller.stream;
  }

  static Stream<DocumentSnapshot>? listenToCall(String callId) {
    final db = _db;
    if (db == null) return null;
    try {
      return db.collection(_callsCollection).doc(callId).snapshots();
    } catch (_) {
      return null;
    }
  }

  static Stream<QuerySnapshot> listenToIncomingCalls(String receiverUid) {
    final db = _db;
    if (db == null) return const Stream.empty();
    try {
      return db
          .collection(_callsCollection)
          .where('receiverUid', isEqualTo: receiverUid)
          .where('status', isEqualTo: 'ringing')
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Future<void> _setCallStatus(
    String callId,
    String status, {
    Map<String, dynamic> extra = const {},
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> updateData = {
      'status': status,
      ...extra,
    };
    if (status == 'inCall' || status == 'accepted') {
      updateData['acceptedAt'] = nowMs;
    } else if (status == 'ended' ||
        status == 'rejected' ||
        status == 'cancelled') {
      updateData['endedAt'] = nowMs;
    }

    final db = _db;
    if (db != null) {
      try {
        final nativeData = Map<String, dynamic>.from(updateData);
        if (status == 'inCall' || status == 'accepted') {
          nativeData['acceptedAt'] = FieldValue.serverTimestamp();
        } else if (status == 'ended' ||
            status == 'rejected' ||
            status == 'cancelled') {
          nativeData['endedAt'] = FieldValue.serverTimestamp();
        }
        await db
            .collection(_callsCollection)
            .doc(callId)
            .set(nativeData, SetOptions(merge: true));
      } catch (e) {
        debugPrint('setCallStatus db error: $e');
      }
    }
    try {
      await FirestoreRest.setDoc(_callsCollection, callId, updateData,
          merge: true);
    } catch (_) {}
  }

  static Future<void> acceptCall(
    String callId, {
    bool sfuDisabled = false,
  }) async {
    await _setCallStatus(
      callId,
      'inCall',
      extra: sfuDisabled ? {'sfuDisabled': true} : const {},
    );
  }

  static Future<void> rejectCall(String callId) async {
    await _setCallStatus(callId, 'rejected');
  }

  static Future<void> endCall(String callId) async {
    await _setCallStatus(callId, 'ended');
  }

  // ========== CLOUD SYNC OKUMA YARDIMCILARI (REST, tüm platformlar) ==========
  // Kurallar açık olduğu için REST her platformda çalışır. AppDataService
  // periyodik senkronizasyonda bunları kullanır.

  static Future<List<Map<String, dynamic>>> fetchFeedPosts({int limit = 60}) =>
      FirestoreRest.query(_postsCollection,
          orderBy: 'createdAt', descending: true, limit: limit);

  static Future<Set<String>> fetchLikedPostIds(String uid) async {
    final likes = await FirestoreRest.query(_likesCollection, where: [
      ['userUid', '==', uid]
    ]);
    return likes.map((l) => '${l['postId']}').toSet();
  }

  static Future<List<Map<String, dynamic>>> fetchCommentsForPosts(
      List<String> postIds) async {
    final rows =
        await FirestoreRest.queryIn(_commentsCollection, 'postId', postIds);
    return rows.map((r) => normalizeCommentDoc(r)).toList();
  }

  static Future<List<Map<String, dynamic>>> fetchUserMessages(String uid) =>
      FirestoreRest.query(_messagesCollection, where: [
        ['participants', 'array-contains', uid]
      ]);

  static Future<void> markMessagesReadRemote(List<String> messageIds) async {
    for (final id in messageIds) {
      await FirestoreRest.setDoc(_messagesCollection, id, {'isRead': true},
          merge: true);
    }
  }

  static Future<List<Map<String, dynamic>>> fetchNotifications(
      String uid) async {
    final db = _firebaseDb;
    if (!_firebaseRest && db != null) {
      try {
        final snap = await db
            .collection(_notificationsCollection)
            .where('userUid', isEqualTo: uid)
            .limit(50)
            .get();
        return snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['_docId'] = d.id;
          return m;
        }).toList();
      } catch (e) {
        debugPrint('fetchNotifications native error: $e');
      }
    }
    return FirestoreRest.query(_notificationsCollection, where: [
      ['userUid', '==', uid]
    ]);
  }

  static Future<List<Map<String, dynamic>>> fetchRecentUsers(
      {int limit = 50}) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap = await db.collection(_usersCollection).limit(limit).get();
        return snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['uid'] ??= d.id;
          m['_docId'] = d.id;
          return m;
        }).toList();
      } catch (_) {}
    }
    final all = await FirestoreRest.query(_usersCollection, limit: limit);
    return all.map((u) {
      u['uid'] ??= u['_docId'];
      return u;
    }).toList();
  }

  /// Aktif olarak çevrim içi olan kullanıcıları getirir.
  static Future<List<Map<String, dynamic>>> fetchOnlineUsers(
      {int limit = 100}) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap = await db
            .collection(_usersCollection)
            .where('isOnline', isEqualTo: true)
            .limit(limit)
            .get();
        return snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['uid'] ??= d.id;
          m['_docId'] = d.id;
          return m;
        }).toList();
      } catch (_) {}
    }
    final all = await FirestoreRest.query(_usersCollection, limit: limit);
    return all.where((u) => u['isOnline'] == true).map((u) {
      u['uid'] ??= u['_docId'];
      return u;
    }).toList();
  }

  static Future<List<Map<String, dynamic>>> fetchServers() async {
    final merged = <String, Map<String, dynamic>>{};
    void take(List<Map<String, dynamic>> rows) {
      for (final row in rows) {
        final id = '${row['id'] ?? row['_docId'] ?? ''}';
        if (id.isEmpty) continue;
        merged[id] = row;
      }
    }

    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap = await db
            .collection(_serversCollection)
            .orderBy('createdAt', descending: true)
            .limit(80)
            .get();
        take(snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['_docId'] = d.id;
          m['id'] ??= d.id;
          return m;
        }).toList());
      } catch (e) {
        debugPrint('fetchServers native: $e');
      }
    }
    if (merged.isEmpty) {
      take(await FirestoreRest.query(
        _serversCollection,
        orderBy: 'createdAt',
        descending: true,
        limit: 80,
      ));
    }
    take(await FirestoreRest.query(_serversCollection, limit: 80));
    return merged.values.toList();
  }

  static Future<List<Map<String, dynamic>>> fetchChannels(
          List<String> serverIds) =>
      FirestoreRest.queryIn(_channelsCollection, 'serverId', serverIds);

  static Future<List<Map<String, dynamic>>> fetchMembers(
          List<String> serverIds) =>
      FirestoreRest.queryIn(_serverMembersCollection, 'serverId', serverIds);

  static Future<List<Map<String, dynamic>>> fetchChannelMessages(
          List<String> channelIds) =>
      FirestoreRest.queryIn(
          _channelMessagesCollection, 'channelId', channelIds);

  static Future<List<Map<String, dynamic>>> fetchUsersByIds(
      List<String> uids) async {
    final out = <Map<String, dynamic>>[];
    for (final uid in uids) {
      final u = await FirestoreRest.getDoc(_usersCollection, uid);
      if (u != null) out.add(u..['uid'] ??= uid);
    }
    return out;
  }

  static Future<List<Map<String, dynamic>>> fetchRingingCalls(String uid) =>
      FirestoreRest.query(_callsCollection, where: [
        ['receiverUid', '==', uid],
        ['status', '==', 'ringing'],
      ]);

  // ========== REALTIME DATABASE SIGNALING F  // ========== UNIVERSAL WEBRTC SIGNALING (FIRESTORE NATIVE & REST FALLBACK) ==========

  static final Map<String, Future<void>> _restIceChains = {};

  /// Write call signaling data (supports both native Firestore SDK for Mobile and REST for Linux)
  static Future<void> writeCallSignal(
    String callId,
    String path,
    dynamic data,
  ) async {
    // 1. Native Cloud Firestore SDK (Android & iOS için gerçek zamanlı anında yazım)
    final db = _db;
    if (!_rest && db != null) {
      try {
        if (path.contains('IceCandidates')) {
          await db.collection(_callsCollection).doc(callId).set({
            path: FieldValue.arrayUnion([data]),
          }, SetOptions(merge: true));
        } else {
          await db.collection(_callsCollection).doc(callId).set({
            path: data,
          }, SetOptions(merge: true));
        }
        debugPrint('WebRTC Native: Sinyal kaydedildi ($callId -> $path)');
      } catch (e) {
        debugPrint('Firestore native writeCallSignal error: $e');
      }
    } else {
      // 2. Firestore REST fallback (Linux ve masaüstü - yalnızca native yoksa)
      try {
        if (path.contains('IceCandidates')) {
          // REST'te atomik arrayUnion yok: eşzamanlı oku-değiştir-yaz işlemleri
          // birbirinin adaylarını siliyordu. Yazımları çağrı+yol bazında sıraya al.
          final key = '$callId/$path';
          final prev = _restIceChains[key] ?? Future<void>.value();
          final next = prev.then((_) async {
            final currentDoc =
                await FirestoreRest.getDoc(_callsCollection, callId) ?? {};
            final List existing = List.from(currentDoc[path] ?? []);
            existing.add(data);
            await FirestoreRest.setDoc(
              _callsCollection,
              callId,
              {path: existing},
              merge: true,
            );
          }).catchError((_) {});
          _restIceChains[key] = next;
          await next;
          if (identical(_restIceChains[key], next)) _restIceChains.remove(key);
        } else {
          await FirestoreRest.setDoc(
            _callsCollection,
            callId,
            {path: data},
            merge: true,
          );
        }
      } catch (_) {}
    }

    // 3. Realtime Database (varsa)
    final rtdb = _callRtdb;
    if (rtdb != null) {
      try {
        final ref = rtdb.ref('calls/$callId/$path');
        if (path.contains('IceCandidates')) {
          await ref.push().set(data);
        } else {
          await ref.set(data);
        }
      } catch (_) {}
    }
  }

  /// Listen to call signaling data (offer/answer)
  static Stream<Map<String, dynamic>> listenToCallSignal(
      String callId, String path) {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    StreamSubscription? nativeSub;
    Timer? pollTimer;

    // 1. Native Cloud Firestore SDK (Android & iOS anlık dinleme)
    final db = _db;
    if (!_rest && db != null) {
      try {
        nativeSub = db
            .collection(_callsCollection)
            .doc(callId)
            .snapshots()
            .listen((snap) {
          if (controller.isClosed) return;
          if (snap.exists && snap.data() != null) {
            final data = snap.data()!;
            if (data.containsKey(path) && data[path] != null) {
              final val = Map<String, dynamic>.from(data[path] as Map);
              controller.add(val);
            }
          }
        }, onError: (e) {
          debugPrint('Native listenToCallSignal error: $e');
        });
      } catch (_) {}
    } else {
      // 2. Periyodik Firestore REST polling (Linux / masaüstü - yalnızca native yoksa)
      String lastSignalSig = '';
      pollTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) async {
        if (controller.isClosed) {
          pollTimer?.cancel();
          return;
        }
        try {
          final doc = await FirestoreRest.getDoc(_callsCollection, callId);
          if (doc != null && doc.containsKey(path) && doc[path] != null) {
            final val = Map<String, dynamic>.from(doc[path] as Map);
            final sig = val.toString();
            if (sig != lastSignalSig) {
              lastSignalSig = sig;
              if (!controller.isClosed) controller.add(val);
            }
          }
        } catch (_) {}
      });
    }

    // 3. RTDB (varsa)
    StreamSubscription? rtdbSub;
    final rtdb = _callRtdb;
    if (rtdb != null) {
      try {
        rtdbSub = rtdb.ref('calls/$callId/$path').onValue.listen((event) {
          if (event.snapshot.value != null && !controller.isClosed) {
            controller
                .add(Map<String, dynamic>.from(event.snapshot.value as Map));
          }
        });
      } catch (_) {}
    }

    controller.onCancel = () {
      nativeSub?.cancel();
      pollTimer?.cancel();
      rtdbSub?.cancel();
    };

    return controller.stream;
  }

  /// Listen to ICE candidates (callerIceCandidates / answererIceCandidates)
  static Stream<Map<String, dynamic>> listenToIceCandidates(
      String callId, String path) {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    StreamSubscription? nativeSub;
    Timer? pollTimer;
    final seenCandidates = <String>{};

    // 1. Native Cloud Firestore SDK (Android & iOS anlık ICE adayları dinleme)
    final db = _db;
    if (!_rest && db != null) {
      try {
        nativeSub = db
            .collection(_callsCollection)
            .doc(callId)
            .snapshots()
            .listen((snap) {
          if (controller.isClosed) return;
          if (snap.exists && snap.data() != null) {
            final data = snap.data()!;
            if (data.containsKey(path) && data[path] is List) {
              final list = data[path] as List;
              for (final item in list) {
                if (item is Map) {
                  final val = Map<String, dynamic>.from(item);
                  final key = '${val['candidate']}_${val['sdpMLineIndex']}';
                  if (!seenCandidates.contains(key)) {
                    seenCandidates.add(key);
                    controller.add(val);
                  }
                }
              }
            }
          }
        }, onError: (e) {
          debugPrint('Native listenToIceCandidates error: $e');
        });
      } catch (_) {}
    } else {
      // 2. Periyodik Firestore REST polling (Linux / masaüstü - yalnızca native yoksa)
      pollTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) async {
        if (controller.isClosed) {
          pollTimer?.cancel();
          return;
        }
        try {
          final doc = await FirestoreRest.getDoc(_callsCollection, callId);
          if (doc != null && doc.containsKey(path) && doc[path] is List) {
            final list = doc[path] as List;
            for (final item in list) {
              if (item is Map) {
                final val = Map<String, dynamic>.from(item);
                final key = '${val['candidate']}_${val['sdpMLineIndex']}';
                if (!seenCandidates.contains(key)) {
                  seenCandidates.add(key);
                  if (!controller.isClosed) controller.add(val);
                }
              }
            }
          }
        } catch (_) {}
      });
    }

    // 3. RTDB (varsa)
    StreamSubscription? rtdbSub;
    final rtdb = _callRtdb;
    if (rtdb != null) {
      try {
        rtdbSub = rtdb.ref('calls/$callId/$path').onChildAdded.listen((event) {
          if (event.snapshot.value != null) {
            final val = Map<String, dynamic>.from(event.snapshot.value as Map);
            final key = '${val['candidate']}_${val['sdpMLineIndex']}';
            if (!seenCandidates.contains(key)) {
              seenCandidates.add(key);
              if (!controller.isClosed) controller.add(val);
            }
          }
        });
      } catch (_) {}
    }

    controller.onCancel = () {
      nativeSub?.cancel();
      pollTimer?.cancel();
      rtdbSub?.cancel();
    };

    return controller.stream;
  }

  /// Clean up call signaling data
  static Future<void> cleanupCallSignaling(String callId) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        await db.collection(_callsCollection).doc(callId).delete();
      } catch (_) {}
    }

    final rtdb = _callRtdb;
    if (rtdb != null) {
      try {
        await rtdb.ref('calls/$callId').remove();
      } catch (_) {}
    }

    try {
      await FirestoreRest.deleteDoc(_callsCollection, callId);
    } catch (_) {}
  }

  // ========== PAGINATION, REPORTS & ACCOUNT DELETION ==========

  /// Büyük veri setleri için imleç (cursor) tabanlı gönderi sayfalama.
  static Future<({List<Map<String, dynamic>> posts, DocumentSnapshot? lastDoc})>
      getPostsPaginated({
    int limit = 20,
    DocumentSnapshot? startAfter,
  }) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        var q = db
            .collection(_postsCollection)
            .orderBy('createdAt', descending: true)
            .limit(limit);
        if (startAfter != null) {
          q = q.startAfterDocument(startAfter);
        }
        final snap = await q.get();
        final items = snap.docs.map((d) {
          final map = Map<String, dynamic>.from(d.data());
          map['id'] ??= d.id;
          return map;
        }).toList();
        return (
          posts: items,
          lastDoc: snap.docs.isNotEmpty ? snap.docs.last : null,
        );
      } catch (e) {
        debugPrint('getPostsPaginated error: $e');
      }
    }

    final restDocs = await FirestoreRest.query(
      _postsCollection,
      limit: limit,
    );
    return (posts: restDocs, lastDoc: null);
  }

  /// İçerik veya kullanıcı şikayeti gönder (Google Play / App Store UGC zorunluluğu).
  static Future<bool> submitReport({
    required String targetId,
    required String targetType,
    required String reason,
    String? details,
    String? targetLabel,
  }) async {
    final uid = _myUid;
    if (uid == null || uid.isEmpty) return false;

    final reportId = 'rep_${uid}_${DateTime.now().millisecondsSinceEpoch}';
    final payload = <String, dynamic>{
      'id': reportId,
      'reporterUid': uid,
      'targetId': targetId,
      'targetType': targetType,
      'targetLabel': targetLabel ?? '',
      'reason': reason.length > 500 ? reason.substring(0, 500) : reason,
      'details': (details ?? '').length > 1000
          ? details!.substring(0, 1000)
          : (details ?? ''),
      'status': 'open',
      'createdAt': DateTime.now().toIso8601String(),
    };

    if (_rest) {
      return FirestoreRest.setDoc(_reportsCollection, reportId, payload);
    }
    final db = _db;
    if (db == null) {
      return FirestoreRest.setDoc(_reportsCollection, reportId, payload);
    }
    try {
      await db.collection(_reportsCollection).doc(reportId).set({
        ...payload,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (e) {
      debugPrint('submitReport error: $e');
      return FirestoreRest.setDoc(_reportsCollection, reportId, payload);
    }
  }

  /// Admin Paneli için şikayet kayıtlarını getirir.
  static Future<List<Map<String, dynamic>>> fetchReports(
      {int limit = 50}) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap = await db.collection(_reportsCollection).limit(limit).get();
        return snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['id'] ??= d.id;
          return m;
        }).toList();
      } catch (e) {
        debugPrint('fetchReports error: $e');
      }
    }
    try {
      return await FirestoreRest.query(_reportsCollection, limit: limit);
    } catch (_) {
      return [];
    }
  }

  /// Admin Paneli için şikayet durumunu günceller ('resolved' | 'dismissed').
  static Future<bool> resolveReport(String reportId, String status) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        await db.collection(_reportsCollection).doc(reportId).update({
          'status': status,
          'resolvedAt': FieldValue.serverTimestamp(),
        });
        return true;
      } catch (_) {}
    }
    return FirestoreRest.setDoc(
      _reportsCollection,
      reportId,
      {
        'status': status,
        'resolvedAt': DateTime.now().toIso8601String(),
      },
      merge: true,
    );
  }

  /// Kullanıcının Firestore üzerindeki profil ve özel alt dokümanlarını kalıcı siler.
  static Future<void> deleteUserData(String uid) async {
    if (uid.isEmpty) return;
    final db = _db;
    if (!_rest && db != null) {
      for (final privDoc in const [
        'mfa',
        'e2ee_backup',
        'push',
        'server_folders'
      ]) {
        try {
          await db.collection('users/$uid/private').doc(privDoc).delete();
        } catch (_) {}
      }
      for (final subCol in const ['sessions', 'inventory']) {
        try {
          final snap = await db.collection('users/$uid/$subCol').get();
          for (final doc in snap.docs) {
            await doc.reference.delete();
          }
        } catch (_) {}
      }
      for (final querySpec in <({String col, String field})>[
        (col: _contactsCollection, field: 'ownerUid'),
        (col: _followsCollection, field: 'followerUid'),
        (col: _blocksCollection, field: 'blockerUid'),
      ]) {
        try {
          final snap = await db
              .collection(querySpec.col)
              .where(querySpec.field, isEqualTo: uid)
              .get();
          for (final doc in snap.docs) {
            await doc.reference.delete();
          }
        } catch (_) {}
      }
      try {
        await db.collection('user_desk').doc(uid).delete();
      } catch (_) {}
      try {
        final posts = await db
            .collection(_postsCollection)
            .where('authorUid', isEqualTo: uid)
            .limit(50)
            .get();
        for (final doc in posts.docs) {
          await doc.reference.delete();
        }
      } catch (_) {}
      try {
        await db.collection(_usersCollection).doc(uid).delete();
        return;
      } catch (_) {}
    }

    for (final privDoc in const [
      'mfa',
      'e2ee_backup',
      'push',
      'server_folders'
    ]) {
      try {
        await FirestoreRest.deleteDoc('users/$uid/private', privDoc);
      } catch (_) {}
    }
    for (final subCol in const ['sessions', 'inventory']) {
      try {
        final docs = await FirestoreRest.queryUnder('users/$uid', subCol);
        for (final doc in docs) {
          final id = '${doc['_docId'] ?? doc['id'] ?? doc['itemId'] ?? ''}';
          if (id.isNotEmpty) {
            await FirestoreRest.deleteDoc('users/$uid/$subCol', id);
          }
        }
      } catch (_) {}
    }
    for (final querySpec in <({String col, String field})>[
      (col: _contactsCollection, field: 'ownerUid'),
      (col: _followsCollection, field: 'followerUid'),
      (col: _blocksCollection, field: 'blockerUid'),
      (col: _postsCollection, field: 'authorUid'),
    ]) {
      try {
        final docs = await FirestoreRest.query(
          querySpec.col,
          where: [
            [querySpec.field, '==', uid],
          ],
          limit: 50,
        );
        for (final doc in docs) {
          final id = '${doc['_docId'] ?? doc['id'] ?? ''}';
          if (id.isNotEmpty) {
            await FirestoreRest.deleteDoc(querySpec.col, id);
          }
        }
      } catch (_) {}
    }
    try {
      await FirestoreRest.deleteDoc('user_desk', uid);
    } catch (_) {}
    try {
      await FirestoreRest.deleteDoc(_usersCollection, uid);
    } catch (_) {}
  }

  // ========== ENTERPRISE ADMIN & ANNOUNCEMENT OPERATIONS ==========

  /// Yönetici (Admin Custom Claim): hedef kullanıcının ayrıcalıklı alanlarını günceller.
  static Future<bool> adminUpdateUserFields(
      String targetUid, Map<String, dynamic> fields) async {
    if (targetUid.isEmpty || fields.isEmpty) return false;
    final db = _db;
    if (!_rest && db != null) {
      try {
        await db
            .collection(_usersCollection)
            .doc(targetUid)
            .set(fields, SetOptions(merge: true));
        return true;
      } catch (e) {
        debugPrint('adminUpdateUserFields db error: $e');
      }
    }
    return FirestoreRest.setDoc(
      _usersCollection,
      targetUid,
      fields,
      merge: true,
    );
  }

  /// Yönetici paneli için tüm kullanıcı profillerini getirir.
  static Future<List<Map<String, dynamic>>> fetchAllUsersForAdmin(
      {int limit = 150}) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap = await db.collection(_usersCollection).limit(limit).get();
        return snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['uid'] ??= d.id;
          return m;
        }).toList();
      } catch (e) {
        debugPrint('fetchAllUsersForAdmin error: $e');
      }
    }
    try {
      final list = await FirestoreRest.query(_usersCollection, limit: limit);
      return list.map((m) {
        final copy = Map<String, dynamic>.from(m);
        copy['uid'] ??= copy['_docId'];
        return copy;
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Yönetici: sunucu doğrulama (onaylı topluluk) durumunu günceller.
  static Future<bool> adminSetServerVerified(
      String serverId, bool isVerified) async {
    if (serverId.isEmpty) return false;
    final db = _db;
    if (!_rest && db != null) {
      try {
        await db
            .collection(_serversCollection)
            .doc(serverId)
            .set({'isVerified': isVerified}, SetOptions(merge: true));
        return true;
      } catch (_) {}
    }
    return FirestoreRest.setDoc(
      _serversCollection,
      serverId,
      {'isVerified': isVerified},
      merge: true,
    );
  }

  /// Yönetici veya sunucu sahibi: sunucuyu ve alt kanallarını siler.
  static Future<bool> deleteServer(String serverId) async {
    if (serverId.isEmpty) return false;
    final db = _db;
    if (!_rest && db != null) {
      try {
        final channels = await db
            .collection(_channelsCollection)
            .where('serverId', isEqualTo: serverId)
            .get();
        for (final ch in channels.docs) {
          await ch.reference.delete();
        }
        await db.collection(_serversCollection).doc(serverId).delete();
        return true;
      } catch (e) {
        debugPrint('deleteServer db error: $e');
      }
    }
    try {
      await FirestoreRest.deleteDoc(_serversCollection, serverId);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Küresel sistem duyurusu yayınlar (yalnızca admin).
  static Future<String?> publishAnnouncement({
    required String title,
    required String body,
    String priority = 'info',
    String? authorName,
    String? id,
  }) async {
    final uid = _myUid ?? 'admin';
    final docId = id ?? 'ann_${DateTime.now().millisecondsSinceEpoch}';
    final payload = <String, dynamic>{
      'id': docId,
      'title': title.trim(),
      'body': body.trim(),
      'priority': priority,
      'authorUid': uid,
      'authorName': authorName ?? 'GHOST Yönetim',
      'createdAt': DateTime.now().toIso8601String(),
    };
    final db = _db;
    if (!_rest && db != null) {
      try {
        await db.collection(_announcementsCollection).doc(docId).set(payload);
        return docId;
      } catch (e) {
        debugPrint('publishAnnouncement db error: $e');
      }
    }
    final ok =
        await FirestoreRest.setDoc(_announcementsCollection, docId, payload);
    return ok ? docId : null;
  }

  /// Aktif küresel sistem duyurularını getirir.
  static Future<List<Map<String, dynamic>>> fetchAnnouncements(
      {int limit = 15}) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap =
            await db.collection(_announcementsCollection).limit(limit).get();
        final list = snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['id'] ??= d.id;
          return m;
        }).toList();
        list.sort((a, b) =>
            '${b['createdAt'] ?? ''}'.compareTo('${a['createdAt'] ?? ''}'));
        return list;
      } catch (_) {}
    }
    try {
      final list =
          await FirestoreRest.query(_announcementsCollection, limit: limit);
      final mapped = list.map((m) {
        final copy = Map<String, dynamic>.from(m);
        copy['id'] ??= copy['_docId'];
        return copy;
      }).toList();
      mapped.sort((a, b) =>
          '${b['createdAt'] ?? ''}'.compareTo('${a['createdAt'] ?? ''}'));
      return mapped;
    } catch (_) {
      return [];
    }
  }

  /// Küresel duyuruyu kaldırır (yalnızca admin).
  static Future<bool> deleteAnnouncement(String id) async {
    if (id.isEmpty) return false;
    final db = _db;
    if (!_rest && db != null) {
      try {
        await db.collection(_announcementsCollection).doc(id).delete();
        return true;
      } catch (_) {}
    }
    try {
      await FirestoreRest.deleteDoc(_announcementsCollection, id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Değiştirilemez yönetici denetim kaydı (Audit Trail) yazar.
  static Future<void> logAdminAudit({
    required String action,
    required String targetLabel,
    String details = '',
    String severity = 'info',
    String? adminUsername,
  }) async {
    final uid = _myUid ?? 'admin';
    final logId = 'aud_${DateTime.now().millisecondsSinceEpoch}';
    final payload = <String, dynamic>{
      'id': logId,
      'adminUid': uid,
      'adminUsername': adminUsername ?? 'admin',
      'action': action,
      'targetLabel': targetLabel,
      'details': details,
      'severity': severity,
      'createdAt': DateTime.now().toIso8601String(),
    };
    final db = _db;
    if (!_rest && db != null) {
      try {
        await db.collection(_auditLogsCollection).doc(logId).set(payload);
        return;
      } catch (_) {}
    }
    try {
      await FirestoreRest.setDoc(_auditLogsCollection, logId, payload);
    } catch (_) {}
  }

  /// Yönetici denetim kayıtlarını getirir.
  static Future<List<Map<String, dynamic>>> fetchAdminAuditLogs(
      {int limit = 60}) async {
    final db = _db;
    if (!_rest && db != null) {
      try {
        final snap =
            await db.collection(_auditLogsCollection).limit(limit).get();
        final list = snap.docs.map((d) {
          final m = Map<String, dynamic>.from(d.data());
          m['id'] ??= d.id;
          return m;
        }).toList();
        list.sort((a, b) =>
            '${b['createdAt'] ?? ''}'.compareTo('${a['createdAt'] ?? ''}'));
        return list;
      } catch (_) {}
    }
    try {
      final list =
          await FirestoreRest.query(_auditLogsCollection, limit: limit);
      final mapped = list.map((m) {
        final copy = Map<String, dynamic>.from(m);
        copy['id'] ??= copy['_docId'];
        return copy;
      }).toList();
      mapped.sort((a, b) =>
          '${b['createdAt'] ?? ''}'.compareTo('${a['createdAt'] ?? ''}'));
      return mapped;
    } catch (_) {
      return [];
    }
  }
}
