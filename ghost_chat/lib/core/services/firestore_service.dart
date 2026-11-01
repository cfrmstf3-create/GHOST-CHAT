import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'firestore_rest.dart';

class FirestoreService {
  /// Linux gibi FirebaseAuth SDK'sı olmayan platformlarda aktif kullanıcı UID'si.
  /// AppDataService tarafından ayarlanır.
  static String? restUid;

  /// Yerel SDK yoksa REST kullan.
  static bool get _rest => !isAvailable;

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

  static FirebaseFirestore? get _db {
    if (!isAvailable) return null;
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

  static String getChatId(String uid1, String uid2) {
    return uid1.compareTo(uid2) < 0 ? '${uid1}_$uid2' : '${uid2}_$uid1';
  }

  // ========== USER OPERATIONS ==========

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
      await FirestoreRest.setDoc(_usersCollection, uid, {
        'uid': uid,
        'username': username,
        'username_lower': username.toLowerCase(),
        'fullName': fullName ?? username,
        'fullName_lower': (fullName ?? username).toLowerCase(),
        'email': email,
        if (profileImageUrl != null) 'profileImageUrl': profileImageUrl,
        'bio': bio ?? '',
        'badge': badge ?? '',
        'isOnline': true,
        'lastSeen': DateTime.now(),
      }, merge: true);
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_usersCollection).doc(uid).set({
        'uid': uid,
        'username': username,
        'username_lower': username.toLowerCase(),
        'fullName': fullName ?? username,
        'fullName_lower': (fullName ?? username).toLowerCase(),
        'email': email,
        'profileImageUrl': profileImageUrl,
        'bio': bio ?? '',
        'badge': badge ?? '',
        'isOnline': true,
        'lastSeen': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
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
        if (bio != null) 'bio': bio,
        if (profileImageUrl != null) 'profileImageUrl': profileImageUrl,
        if (badge != null) 'badge': badge,
      });
    } catch (_) {}
  }

  /// E2EE: Kullanıcının X25519 açık anahtarını profil dokümanına yazar.
  /// (Gizli anahtar asla cihazdan çıkmaz.)
  static Future<void> publishE2EEPublicKey(String uid, String publicKeyB64) async {
    final data = {'e2eePublicKey': publicKeyB64, 'e2eeVersion': 1};
    if (_rest) {
      await FirestoreRest.setDoc(_usersCollection, uid, data, merge: true);
      return;
    }
    try {
      await _db?.collection(_usersCollection).doc(uid).set(
            data,
            SetOptions(merge: true),
          );
    } catch (_) {
      await FirestoreRest.setDoc(_usersCollection, uid, data, merge: true);
    }
  }

  /// E2EE: Bir kullanıcının açık anahtarını getirir (yoksa null).
  static Future<String?> fetchE2EEPublicKey(String uid) async {
    Map<String, dynamic>? doc;
    if (_rest) {
      doc = await FirestoreRest.getDoc(_usersCollection, uid);
    } else {
      try {
        final snap = await _db?.collection(_usersCollection).doc(uid).get();
        doc = snap?.data();
      } catch (_) {
        doc = await FirestoreRest.getDoc(_usersCollection, uid);
      }
    }
    final k = doc?['e2eePublicKey'];
    return (k is String && k.isNotEmpty) ? k : null;
  }

  static Future<void> updateOnlineStatus(bool isOnline) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return;
      await FirestoreRest.setDoc(_usersCollection, uid,
          {'isOnline': isOnline, 'lastSeen': DateTime.now()}, merge: true);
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

  static Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    if (_rest) {
      final q = query.trim().toLowerCase();
      if (q.isEmpty) return [];
      final all = await FirestoreRest.query(_usersCollection, limit: 500);
      return all.where((u) {
        final un = '${u['username'] ?? ''}'.toLowerCase();
        final fn = '${u['fullName'] ?? u['displayName'] ?? ''}'.toLowerCase();
        final em = '${u['email'] ?? ''}'.toLowerCase();
        return un.contains(q) || fn.contains(q) || em.startsWith(q);
      }).map((u) {
        u['uid'] ??= u['_docId'];
        return u;
      }).toList();
    }
    final db = _db;
    if (db == null || query.trim().isEmpty) return [];
    try {
      final q = query.trim().toLowerCase();
      final Set<String> seenUids = {};
      final List<Map<String, dynamic>> results = [];

      // 1. Prefix query ile ara (username_lower ve fullName_lower)
      try {
        final usernameSnap = await db
            .collection(_usersCollection)
            .where('username_lower', isGreaterThanOrEqualTo: q)
            .where('username_lower', isLessThan: '$q\uf8ff')
            .limit(20)
            .get();
        for (final doc in usernameSnap.docs) {
          final data = doc.data();
          final uid = data['uid'] as String? ?? doc.id;
          if (!seenUids.contains(uid)) {
            seenUids.add(uid);
            data['uid'] = uid;
            results.add(data);
          }
        }
      } catch (_) {}

      try {
        final nameSnap = await db
            .collection(_usersCollection)
            .where('fullName_lower', isGreaterThanOrEqualTo: q)
            .where('fullName_lower', isLessThan: '$q\uf8ff')
            .limit(20)
            .get();
        for (final doc in nameSnap.docs) {
          final data = doc.data();
          final uid = data['uid'] as String? ?? doc.id;
          if (!seenUids.contains(uid)) {
            seenUids.add(uid);
            data['uid'] = uid;
            results.add(data);
          }
        }
      } catch (_) {}

      // 2. Geniş tarama (Tüm kullanıcılarda kelime içi/alt dize eşleşmesi)
      if (results.length < 25) {
        try {
          final broadSnap = await db.collection(_usersCollection).limit(100).get();
          for (final doc in broadSnap.docs) {
            final data = doc.data();
            final uid = data['uid'] as String? ?? doc.id;
            if (seenUids.contains(uid)) continue;

            final un = '${data['username'] ?? ''}'.toLowerCase();
            final fn = '${data['fullName'] ?? data['displayName'] ?? ''}'.toLowerCase();
            final em = '${data['email'] ?? ''}'.toLowerCase();

            if (un.contains(q) || fn.contains(q) || em.contains(q)) {
              seenUids.add(uid);
              data['uid'] = uid;
              results.add(data);
            }
          }
        } catch (_) {}
      }

      return results;
    } catch (e) {
      debugPrint('Firestore searchUsers error: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getAllUsers({int limit = 50}) async {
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
        final fallback = await db.collection(_usersCollection).limit(limit).get();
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
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return defaultId;
      await FirestoreRest.setDoc(_postsCollection, defaultId, {
        'id': defaultId,
        'authorUid': uid,
        'authorName': authorName ?? 'Hayalet',
        'authorUsername': authorUsername ?? 'hayalet',
        'authorAvatar': authorAvatar,
        'contentText': contentText,
        'mediaUrl': mediaUrl,
        'mediaType': mediaType,
        'tag': tag ?? '#genel',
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
        'contentText': contentText,
        'mediaUrl': mediaUrl,
        'mediaType': mediaType,
        'tag': tag ?? '#genel',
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

  static Future<List<Map<String, dynamic>>> getFeedPosts({int limit = 20}) async {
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

  static Future<List<Map<String, dynamic>>> getUserPosts(String uid, {int limit = 20}) async {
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

  static Future<String> addComment({
    required String postId,
    required String text,
    String? username,
  }) async {
    if (_rest) {
      final uid = _myUid;
      if (uid == null) return '';
      final id = await FirestoreRest.addDoc(_commentsCollection, {
        'userUid': uid,
        'username': username ?? 'hayalet',
        'postId': postId,
        'text': text,
        'createdAt': DateTime.now(),
      });
      await FirestoreRest.increment(_postsCollection, postId, 'commentsCount', 1);
      return id ?? '';
    }
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return '';
    final uid = auth.currentUser?.uid;
    if (uid == null) return '';

    try {
      final docRef = await db.collection(_commentsCollection).add({
        'userUid': uid,
        'username': username ?? 'hayalet',
        'postId': postId,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await db.collection(_postsCollection).doc(postId).update({
        'commentsCount': FieldValue.increment(1),
      });

      return docRef.id;
    } catch (_) {
      return '';
    }
  }

  static Future<List<Map<String, dynamic>>> getPostComments(String postId) async {
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_commentsCollection)
          .where('postId', isEqualTo: postId)
          .orderBy('createdAt', descending: false)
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

  static Future<void> followUser(String followedUid, {String? currentUid}) async {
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
        await createNotification(
          userUid: followedUid,
          type: 'follow',
          title: 'Yeni Takipçi 👥',
          body: 'Seni takip etmeye başladı. Karşılıklı mesajlaşabilmek için sen de geri takip et (GT)!',
          relatedUserUid: uid,
        );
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
        await createNotification(
          userUid: followedUid,
          type: 'follow',
          title: 'Yeni Takipçi 👥',
          body: 'Seni takip etmeye başladı. Karşılıklı mesajlaşabilmek için sen de geri takip et (GT)!',
          relatedUserUid: uid,
        );
      } catch (_) {}
    } catch (_) {}
  }

  static Future<void> unfollowUser(String followedUid, {String? currentUid}) async {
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

  static Future<bool> areMutualFollowers(String otherUid, {String? currentUid}) async {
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
      final uids = res.map((d) => '${d['followerUid'] ?? ''}').where((id) => id.isNotEmpty).toList();
      return fetchUsersByIds(uids);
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
        final userDoc = await db.collection(_usersCollection).doc(data['followerUid']).get();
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
      final uids = res.map((d) => '${d['followedUid'] ?? ''}').where((id) => id.isNotEmpty).toList();
      return fetchUsersByIds(uids);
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
        final userDoc = await db.collection(_usersCollection).doc(data['followedUid']).get();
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

  static Future<void> saveUserContact(String contactUid, {String? currentUid}) async {
    final uid = currentUid ?? _auth?.currentUser?.uid ?? restUid;
    if (uid == null || uid.isEmpty || contactUid.isEmpty || uid == contactUid) return;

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

  static Future<List<Map<String, dynamic>>> fetchUserContacts(String uid) async {
    if (uid.isEmpty) return [];
    if (_rest) {
      final res = await FirestoreRest.query(_contactsCollection, where: [
        ['ownerUid', '==', uid]
      ]);
      final uids = res.map((c) => '${c['contactUid'] ?? ''}').where((id) => id.isNotEmpty).toList();
      return fetchUsersByIds(uids);
    }
    final db = _db;
    if (db == null) return [];
    try {
      final snapshot = await db
          .collection(_contactsCollection)
          .where('ownerUid', isEqualTo: uid)
          .get();
      final uids = snapshot.docs.map((d) => '${d.data()['contactUid'] ?? ''}').where((id) => id.isNotEmpty).toList();
      return fetchUsersByIds(uids);
    } catch (_) {
      return [];
    }
  }

  // ========== BLOCK OPERATIONS ==========

  static Future<void> blockUser(String blockedUid) async {
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return;
    final uid = auth.currentUser?.uid;
    if (uid == null) return;

    try {
      final blockId = '${uid}_$blockedUid';
      await db.collection(_blocksCollection).doc(blockId).set({
        'blockerUid': uid,
        'blockedUid': blockedUid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  static Future<void> unblockUser(String blockedUid) async {
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return;
    final uid = auth.currentUser?.uid;
    if (uid == null) return;

    try {
      final blockId = '${uid}_$blockedUid';
      await db.collection(_blocksCollection).doc(blockId).delete();
    } catch (_) {}
  }

  static Future<bool> isBlocked(String otherUid) async {
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return false;
    final uid = auth.currentUser?.uid;
    if (uid == null) return false;

    try {
      final blockId = '${uid}_$otherUid';
      final doc = await db.collection(_blocksCollection).doc(blockId).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> getBlockedUsers() async {
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return [];
    final uid = auth.currentUser?.uid;
    if (uid == null) return [];

    try {
      final snapshot = await db
          .collection(_blocksCollection)
          .where('blockerUid', isEqualTo: uid)
          .get();

      final blocked = <Map<String, dynamic>>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final userDoc = await db.collection(_usersCollection).doc(data['blockedUid']).get();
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

  static Future<String> sendMessage({
    required String receiverUid,
    required String messageText,
    String? mediaUrl,
    String? senderUid,
    String? senderUsername,
    String? id,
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
      'chatId': getChatId(currentUidAny, receiverUid),
      'participants': [currentUidAny, receiverUid],
      'isRead': false,
    };
    if (_rest) {
      await FirestoreRest.setDoc(_messagesCollection, defaultId,
          {...msgData, 'createdAt': DateTime.now()});
      return defaultId;
    }
    final db = _db;
    if (db == null) return defaultId;

    try {
      await db
          .collection(_messagesCollection)
          .doc(defaultId)
          .set({...msgData, 'createdAt': FieldValue.serverTimestamp()});
      return defaultId;
    } catch (_) {
      return defaultId;
    }
  }

  static Stream<QuerySnapshot> getChatMessagesStream(String otherUid, {String? currentUid}) {
    final db = _db;
    final auth = _auth;
    if (db == null) return const Stream.empty();

    final myUid = currentUid ?? auth?.currentUser?.uid;
    if (myUid == null) return const Stream.empty();

    final chatId = getChatId(myUid, otherUid);

    try {
      return db
          .collection(_messagesCollection)
          .where('chatId', isEqualTo: chatId)
          .orderBy('createdAt', descending: false)
          .snapshots();
    } catch (_) {
      return const Stream.empty();
    }
  }

  static Stream<QuerySnapshot> getUserAllMessagesStream(String uid) {
    final db = _db;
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
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_messagesCollection).doc(messageId).update({
        'isRead': true,
      });
    } catch (_) {}
  }

  static Future<int> getUnreadMessageCount(String otherUid) async {
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return 0;
    final uid = auth.currentUser?.uid;
    if (uid == null) return 0;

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
  }) async {
    if (_rest) {
      await FirestoreRest.addDoc(_notificationsCollection, {
        'userUid': userUid,
        'type': type,
        'title': title,
        'body': body,
        'relatedUserUid': relatedUserUid,
        if (relatedEntityId != null) 'relatedEntityId': relatedEntityId,
        'isRead': false,
        'createdAt': DateTime.now(),
      });
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_notificationsCollection).add({
        'userUid': userUid,
        'type': type,
        'title': title,
        'body': body,
        'relatedUserUid': relatedUserUid,
        if (relatedEntityId != null) 'relatedEntityId': relatedEntityId,
        'isRead': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  static Stream<QuerySnapshot> getNotificationsStream() {
    final db = _db;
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
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return 0;
    try {
      final uid = auth.currentUser?.uid;
      if (uid == null) return 0;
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
    if (_rest) {
      await FirestoreRest.setDoc(
          _notificationsCollection, notificationId, {'isRead': true},
          merge: true);
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_notificationsCollection).doc(notificationId).update({
        'isRead': true,
      });
    } catch (_) {}
  }

  static Future<void> markAllNotificationsAsRead() async {
    final db = _db;
    final auth = _auth;
    if (db == null || auth == null) return;
    try {
      final uid = auth.currentUser?.uid;
      if (uid == null) return;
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
  }) async {
    if (_rest) {
      final now = DateTime.now();
      await FirestoreRest.setDoc(_serversCollection, id, {
        'id': id,
        'name': name,
        'iconEmoji': iconEmoji,
        'description': description,
        'ownerId': ownerId,
        'imageUrl': imageUrl,
        'bannerUrl': bannerUrl,
        'category': category ?? 'Topluluk',
        'createdAt': now,
      });
      await FirestoreRest.setDoc(_channelsCollection, '${id}_genel', {
        'id': '${id}_genel',
        'serverId': id,
        'name': 'genel',
        'type': 'text',
        'position': 0,
        'createdAt': now,
      });
      await FirestoreRest.setDoc(_channelsCollection, '${id}_ses', {
        'id': '${id}_ses',
        'serverId': id,
        'name': 'ses-odası',
        'type': 'voice',
        'position': 1,
        'createdAt': now,
      });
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
    if (db == null) return;
    try {
      final now = FieldValue.serverTimestamp();
      await db.collection(_serversCollection).doc(id).set({
        'id': id,
        'name': name,
        'iconEmoji': iconEmoji,
        'description': description,
        'ownerId': ownerId,
        'imageUrl': imageUrl,
        'bannerUrl': bannerUrl,
        'category': category ?? 'Topluluk',
        'createdAt': now,
      });

      // Default text channel #genel
      final genChannelId = '${id}_genel';
      await db.collection(_channelsCollection).doc(genChannelId).set({
        'id': genChannelId,
        'serverId': id,
        'name': 'genel',
        'type': 'text',
        'position': 0,
        'createdAt': now,
      });

      // Default voice channel #ses-odası
      final voiceChannelId = '${id}_ses';
      await db.collection(_channelsCollection).doc(voiceChannelId).set({
        'id': voiceChannelId,
        'serverId': id,
        'name': 'ses-odası',
        'type': 'voice',
        'position': 1,
        'createdAt': now,
      });

      // Add owner as member
      final memberId = '${id}_$ownerId';
      await db.collection(_serverMembersCollection).doc(memberId).set({
        'id': memberId,
        'serverId': id,
        'userId': ownerId,
        'nickname': '',
        'roleIds': ['owner'],
        'joinedAt': now,
      });
    } catch (_) {}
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
      await FirestoreRest.setDoc(_serverMembersCollection, '${serverId}_$userId', {
        'id': '${serverId}_$userId',
        'serverId': serverId,
        'userId': userId,
        'nickname': nickname ?? '',
        'roleIds': <String>[],
        'joinedAt': DateTime.now(),
      }, merge: true);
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

  static Future<void> leaveServer({
    required String serverId,
    required String userId,
  }) async {
    if (_rest) {
      return FirestoreRest.deleteDoc(_serverMembersCollection, '${serverId}_$userId');
    }
    final db = _db;
    if (db == null) return;
    try {
      final memberId = '${serverId}_$userId';
      await db.collection(_serverMembersCollection).doc(memberId).delete();
    } catch (_) {}
  }

  static Future<void> createChannel({
    required String channelId,
    required String serverId,
    required String name,
    required String type,
    required int position,
  }) async {
    if (_rest) {
      await FirestoreRest.setDoc(_channelsCollection, channelId, {
        'id': channelId,
        'serverId': serverId,
        'name': name,
        'type': type,
        'position': position,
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
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  static Future<void> deleteChannel(String channelId) async {
    if (_rest) {
      await FirestoreRest.deleteDoc(_channelsCollection, channelId);
      final msgs = await FirestoreRest.query(_channelMessagesCollection, where: [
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
  }) async {
    final msgId = id ?? 'cmsg_${DateTime.now().millisecondsSinceEpoch}';
    if (_rest) {
      await FirestoreRest.setDoc(_channelMessagesCollection, msgId, {
        'id': msgId,
        'channelId': channelId,
        'text': text,
        'senderUid': senderUid,
        'senderUsername': senderUsername,
        'createdAt': DateTime.now(),
      });
      return;
    }
    final db = _db;
    if (db == null) return;
    try {
      await db.collection(_channelMessagesCollection).doc(msgId).set({
        'id': msgId,
        'channelId': channelId,
        'text': text,
        'senderUid': senderUid,
        'senderUsername': senderUsername,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  static Stream<QuerySnapshot> getChannelMessagesStream(String channelId) {
    final db = _db;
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

  /// Eski / askıda kalmış 'ringing' çağrıları temizle
  static Future<void> cancelOldRingingCalls({
    required String callerUid,
    required String receiverUid,
  }) async {
    final db = _db;
    if (db != null) {
      try {
        final snap1 = await db
            .collection(_callsCollection)
            .where('callerUid', isEqualTo: callerUid)
            .where('status', isEqualTo: 'ringing')
            .get();
        for (final doc in snap1.docs) {
          await doc.reference.set({'status': 'cancelled'}, SetOptions(merge: true));
        }
      } catch (_) {}
      try {
        final snap2 = await db
            .collection(_callsCollection)
            .where('receiverUid', isEqualTo: receiverUid)
            .where('status', isEqualTo: 'ringing')
            .get();
        for (final doc in snap2.docs) {
          await doc.reference.set({'status': 'cancelled'}, SetOptions(merge: true));
        }
      } catch (_) {}
    }
  }

  static Future<String> initiateCall({
    required String callId,
    required String callerUid,
    required String callerName,
    String? callerAvatar,
    required String receiverUid,
    required String callType, // 'voice' or 'video'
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
      'status': 'ringing',
      'timestamp': nowMs,
      'createdAt': DateTime.now().toIso8601String(),
    };

    final db = _db;
    if (db != null) {
      try {
        await db.collection(_callsCollection).doc(callId).set({
          ...callData,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (e) {
        debugPrint('initiateCall db error: $e');
      }
    }
    try {
      await FirestoreRest.setDoc(_callsCollection, callId, callData, merge: true);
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
        nativeSub = db.collection(_callsCollection).doc(callId).snapshots().listen((snap) {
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
            if (status != lastStatus || doc.containsKey('answer') || doc.containsKey('acceptedAt')) {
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
  static Stream<Map<String, dynamic>?> listenToIncomingCallsStream(String receiverUid) {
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
              final cid = first['callId']?.toString() ?? first['_docId']?.toString() ?? '';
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

  static Future<void> _setCallStatus(String callId, String status) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> updateData = {
      'status': status,
    };
    if (status == 'inCall' || status == 'accepted') {
      updateData['acceptedAt'] = nowMs;
    } else if (status == 'ended' || status == 'rejected' || status == 'cancelled') {
      updateData['endedAt'] = nowMs;
    }

    final db = _db;
    if (db != null) {
      try {
        final nativeData = Map<String, dynamic>.from(updateData);
        if (status == 'inCall' || status == 'accepted') {
          nativeData['acceptedAt'] = FieldValue.serverTimestamp();
        } else if (status == 'ended' || status == 'rejected' || status == 'cancelled') {
          nativeData['endedAt'] = FieldValue.serverTimestamp();
        }
        await db.collection(_callsCollection).doc(callId).set(nativeData, SetOptions(merge: true));
      } catch (e) {
        debugPrint('setCallStatus db error: $e');
      }
    }
    try {
      await FirestoreRest.setDoc(_callsCollection, callId, updateData, merge: true);
    } catch (_) {}
  }

  static Future<void> acceptCall(String callId) async {
    await _setCallStatus(callId, 'inCall');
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
          List<String> postIds) =>
      FirestoreRest.queryIn(_commentsCollection, 'postId', postIds);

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

  static Future<List<Map<String, dynamic>>> fetchNotifications(String uid) async {
    final db = _db;
    if (!_rest && db != null) {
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

  static Future<List<Map<String, dynamic>>> fetchRecentUsers({int limit = 50}) async {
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

  static Future<List<Map<String, dynamic>>> fetchServers() =>
      FirestoreRest.query(_serversCollection, limit: 200);

  static Future<List<Map<String, dynamic>>> fetchChannels(List<String> serverIds) =>
      FirestoreRest.queryIn(_channelsCollection, 'serverId', serverIds);

  static Future<List<Map<String, dynamic>>> fetchMembers(List<String> serverIds) =>
      FirestoreRest.queryIn(_serverMembersCollection, 'serverId', serverIds);

  static Future<List<Map<String, dynamic>>> fetchChannelMessages(
          List<String> channelIds) =>
      FirestoreRest.queryIn(_channelMessagesCollection, 'channelId', channelIds);

  static Future<List<Map<String, dynamic>>> fetchUsersByIds(List<String> uids) async {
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
            final currentDoc = await FirestoreRest.getDoc(_callsCollection, callId) ?? {};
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
    final rtdb = _rtdb;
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
  static Stream<Map<String, dynamic>> listenToCallSignal(String callId, String path) {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    StreamSubscription? nativeSub;
    Timer? pollTimer;

    // 1. Native Cloud Firestore SDK (Android & iOS anlık dinleme)
    final db = _db;
    if (!_rest && db != null) {
      try {
        nativeSub = db.collection(_callsCollection).doc(callId).snapshots().listen((snap) {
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
    final rtdb = _rtdb;
    if (rtdb != null) {
      try {
        rtdb.ref('calls/$callId/$path').onValue.listen((event) {
          if (event.snapshot.value != null && !controller.isClosed) {
            controller.add(Map<String, dynamic>.from(event.snapshot.value as Map));
          }
        });
      } catch (_) {}
    }

    controller.onCancel = () {
      nativeSub?.cancel();
      pollTimer?.cancel();
    };

    return controller.stream;
  }

  /// Listen to ICE candidates (callerIceCandidates / answererIceCandidates)
  static Stream<Map<String, dynamic>> listenToIceCandidates(String callId, String path) {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    StreamSubscription? nativeSub;
    Timer? pollTimer;
    final seenCandidates = <String>{};

    // 1. Native Cloud Firestore SDK (Android & iOS anlık ICE adayları dinleme)
    final db = _db;
    if (!_rest && db != null) {
      try {
        nativeSub = db.collection(_callsCollection).doc(callId).snapshots().listen((snap) {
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
    final rtdb = _rtdb;
    if (rtdb != null) {
      try {
        rtdb.ref('calls/$callId/$path').onChildAdded.listen((event) {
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

    final rtdb = _rtdb;
    if (rtdb != null) {
      try {
        await rtdb.ref('calls/$callId').remove();
      } catch (_) {}
    }

    try {
      await FirestoreRest.deleteDoc(_callsCollection, callId);
    } catch (_) {}
  }
}
