import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class FirestoreService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  
  // Collections
  static const String _usersCollection = 'users';
  static const String _postsCollection = 'posts';
  static const String _chatsCollection = 'chats';
  static const String _messagesCollection = 'messages';
  static const String _followsCollection = 'follows';
  static const String _blocksCollection = 'blocks';
  static const String _notificationsCollection = 'notifications';
  static const String _likesCollection = 'likes';
  static const String _commentsCollection = 'comments';

  // ========== USER OPERATIONS ==========

  static Future<void> createUser({
    required String uid,
    required String username,
    required String email,
    String? profileImageUrl,
    String? bio,
  }) async {
    await _db.collection(_usersCollection).doc(uid).set({
      'uid': uid,
      'username': username,
      'email': email,
      'profileImageUrl': profileImageUrl,
      'bio': bio ?? '',
      'isOnline': true,
      'lastSeen': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<Map<String, dynamic>?> getUserByUid(String uid) async {
    final doc = await _db.collection(_usersCollection).doc(uid).get();
    return doc.data();
  }

  static Future<void> updateUserProfile({
    String? bio,
    String? profileImageUrl,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    await _db.collection(_usersCollection).doc(uid).update({
      if (bio != null) 'bio': bio,
      if (profileImageUrl != null) 'profileImageUrl': profileImageUrl,
    });
  }

  static Future<void> updateOnlineStatus(bool isOnline) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    await _db.collection(_usersCollection).doc(uid).update({
      'isOnline': isOnline,
      'lastSeen': FieldValue.serverTimestamp(),
    });
  }

  static Stream<DocumentSnapshot> getUserStream(String uid) {
    return _db.collection(_usersCollection).doc(uid).snapshots();
  }

  static Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final snapshot = await _db
        .collection(_usersCollection)
        .where('username', isGreaterThanOrEqualTo: query)
        .where('username', isLessThan: query + 'z')
        .limit(20)
        .get();

    return snapshot.docs.map((doc) => doc.data()).toList();
  }

  // ========== POST OPERATIONS ==========

  static Future<String> createPost({
    required String contentText,
    String? mediaUrl,
    String? mediaType,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('User not logged in');

    final docRef = await _db.collection(_postsCollection).add({
      'authorUid': uid,
      'contentText': contentText,
      'mediaUrl': mediaUrl,
      'mediaType': mediaType,
      'likesCount': 0,
      'commentsCount': 0,
      'createdAt': FieldValue.serverTimestamp(),
    });

    return docRef.id;
  }

  static Future<List<Map<String, dynamic>>> getFeedPosts({int limit = 20}) async {
    final snapshot = await _db
        .collection(_postsCollection)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();

    final posts = <Map<String, dynamic>>[];
    for (final doc in snapshot.docs) {
      final data = doc.data();
      data['id'] = doc.id;
      
      // Get author info
      final authorDoc = await _db
          .collection(_usersCollection)
          .doc(data['authorUid'])
          .get();
      data['author'] = authorDoc.data();
      
      posts.add(data);
    }

    return posts;
  }

  static Future<List<Map<String, dynamic>>> getUserPosts(String uid, {int limit = 20}) async {
    final snapshot = await _db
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
  }

  static Future<void> deletePost(String postId) async {
    await _db.collection(_postsCollection).doc(postId).delete();
  }

  // ========== LIKE OPERATIONS ==========

  static Future<void> likePost(String postId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    final likeId = '${uid}_$postId';
    await _db.collection(_likesCollection).doc(likeId).set({
      'userUid': uid,
      'postId': postId,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Increment likes count
    await _db.collection(_postsCollection).doc(postId).update({
      'likesCount': FieldValue.increment(1),
    });
  }

  static Future<void> unlikePost(String postId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    final likeId = '${uid}_$postId';
    await _db.collection(_likesCollection).doc(likeId).delete();

    // Decrement likes count
    await _db.collection(_postsCollection).doc(postId).update({
      'likesCount': FieldValue.increment(-1),
    });
  }

  static Future<bool> isPostLiked(String postId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return false;

    final likeId = '${uid}_$postId';
    final doc = await _db.collection(_likesCollection).doc(likeId).get();
    return doc.exists;
  }

  // ========== COMMENT OPERATIONS ==========

  static Future<String> addComment({
    required String postId,
    required String text,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('User not logged in');

    final docRef = await _db.collection(_commentsCollection).add({
      'userUid': uid,
      'postId': postId,
      'text': text,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Increment comments count
    await _db.collection(_postsCollection).doc(postId).update({
      'commentsCount': FieldValue.increment(1),
    });

    return docRef.id;
  }

  static Future<List<Map<String, dynamic>>> getPostComments(String postId) async {
    final snapshot = await _db
        .collection(_commentsCollection)
        .where('postId', isEqualTo: postId)
        .orderBy('createdAt', descending: true)
        .get();

    final comments = <Map<String, dynamic>>[];
    for (final doc in snapshot.docs) {
      final data = doc.data();
      data['id'] = doc.id;
      
      // Get user info
      final userDoc = await _db
          .collection(_usersCollection)
          .doc(data['userUid'])
          .get();
      data['user'] = userDoc.data();
      
      comments.add(data);
    }

    return comments;
  }

  // ========== FOLLOW OPERATIONS ==========

  static Future<void> followUser(String followedUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    final followId = '${uid}_$followedUid';
    await _db.collection(_followsCollection).doc(followId).set({
      'followerUid': uid,
      'followedUid': followedUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> unfollowUser(String followedUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    final followId = '${uid}_$followedUid';
    await _db.collection(_followsCollection).doc(followId).delete();
  }

  static Future<bool> isFollowing(String otherUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return false;

    final followId = '${uid}_$otherUid';
    final doc = await _db.collection(_followsCollection).doc(followId).get();
    return doc.exists;
  }

  static Future<bool> areMutualFollowers(String otherUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return false;

    final followId1 = '${uid}_$otherUid';
    final followId2 = '${otherUid}_$uid';
    
    final doc1 = await _db.collection(_followsCollection).doc(followId1).get();
    final doc2 = await _db.collection(_followsCollection).doc(followId2).get();
    
    return doc1.exists && doc2.exists;
  }

  static Future<List<Map<String, dynamic>>> getFollowers(String uid) async {
    final snapshot = await _db
        .collection(_followsCollection)
        .where('followedUid', isEqualTo: uid)
        .get();

    final followers = <Map<String, dynamic>>[];
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final userDoc = await _db
          .collection(_usersCollection)
          .doc(data['followerUid'])
          .get();
      followers.add(userDoc.data()!);
    }

    return followers;
  }

  static Future<List<Map<String, dynamic>>> getFollowing(String uid) async {
    final snapshot = await _db
        .collection(_followsCollection)
        .where('followerUid', isEqualTo: uid)
        .get();

    final following = <Map<String, dynamic>>[];
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final userDoc = await _db
          .collection(_usersCollection)
          .doc(data['followedUid'])
          .get();
      following.add(userDoc.data()!);
    }

    return following;
  }

  // ========== BLOCK OPERATIONS ==========

  static Future<void> blockUser(String blockedUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    final blockId = '${uid}_$blockedUid';
    await _db.collection(_blocksCollection).doc(blockId).set({
      'blockerUid': uid,
      'blockedUid': blockedUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> unblockUser(String blockedUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    final blockId = '${uid}_$blockedUid';
    await _db.collection(_blocksCollection).doc(blockId).delete();
  }

  static Future<bool> isBlocked(String otherUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return false;

    final blockId = '${uid}_$otherUid';
    final doc = await _db.collection(_blocksCollection).doc(blockId).get();
    return doc.exists;
  }

  static Future<List<Map<String, dynamic>>> getBlockedUsers() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return [];

    final snapshot = await _db
        .collection(_blocksCollection)
        .where('blockerUid', isEqualTo: uid)
        .get();

    final blocked = <Map<String, dynamic>>[];
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final userDoc = await _db
          .collection(_usersCollection)
          .doc(data['blockedUid'])
          .get();
      blocked.add(userDoc.data()!);
    }

    return blocked;
  }

  // ========== CHAT OPERATIONS ==========

  static Future<String> sendMessage({
    required String receiverUid,
    required String messageText,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw Exception('User not logged in');

    // Check if they are mutual followers
    final areMutual = await areMutualFollowers(receiverUid);
    if (!areMutual) {
      throw Exception('Sadece takipçilerinle mesajlaşabilirsin!');
    }

    final docRef = await _db.collection(_messagesCollection).add({
      'senderUid': uid,
      'receiverUid': receiverUid,
      'messageText': messageText,
      'isRead': false,
      'createdAt': FieldValue.serverTimestamp(),
    });

    return docRef.id;
  }

  static Stream<QuerySnapshot> getChatMessagesStream(String otherUid) {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const Stream.empty();

    return _db
        .collection(_messagesCollection)
        .where('senderUid', whereIn: [uid, otherUid])
        .where('receiverUid', whereIn: [uid, otherUid])
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  static Future<void> markMessageAsRead(String messageId) async {
    await _db.collection(_messagesCollection).doc(messageId).update({
      'isRead': true,
    });
  }

  static Future<int> getUnreadMessageCount(String otherUid) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return 0;

    final snapshot = await _db
        .collection(_messagesCollection)
        .where('senderUid', isEqualTo: otherUid)
        .where('receiverUid', isEqualTo: uid)
        .where('isRead', isEqualTo: false)
        .get();

    return snapshot.docs.length;
  }

  // ========== NOTIFICATION OPERATIONS ==========

  static Future<void> createNotification({
    required String userUid,
    required String type,
    required String title,
    String? body,
    String? relatedUserUid,
  }) async {
    await _db.collection(_notificationsCollection).add({
      'userUid': userUid,
      'type': type,
      'title': title,
      'body': body,
      'relatedUserUid': relatedUserUid,
      'isRead': false,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static Stream<QuerySnapshot> getNotificationsStream() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const Stream.empty();

    return _db
        .collection(_notificationsCollection)
        .where('userUid', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots();
  }

  static Future<int> getUnreadNotificationCount() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return 0;

    final snapshot = await _db
        .collection(_notificationsCollection)
        .where('userUid', isEqualTo: uid)
        .where('isRead', isEqualTo: false)
        .get();

    return snapshot.docs.length;
  }

  static Future<void> markNotificationAsRead(String notificationId) async {
    await _db.collection(_notificationsCollection).doc(notificationId).update({
      'isRead': true,
    });
  }

  static Future<void> markAllNotificationsAsRead() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    final snapshot = await _db
        .collection(_notificationsCollection)
        .where('userUid', isEqualTo: uid)
        .where('isRead', isEqualTo: false)
        .get();

    final batch = _db.batch();
    for (final doc in snapshot.docs) {
      batch.update(doc.reference, {'isRead': true});
    }
    await batch.commit();
  }
}