import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';

class DataConnectService {
  static const String _endpoint = 
      'https://firebasedataconnect.googleapis.com/v1beta/projects/ghost-chat-ae9f9/locations/us-east4/services/ghost-chat-ae9f9-service:executeSql';
  
  // Singleton pattern
  static final DataConnectService _instance = DataConnectService._internal();
  factory DataConnectService() => _instance;
  DataConnectService._internal();

  Future<Map<String, String>> _getHeaders() async {
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${token ?? ""}',
    };
  }

  // Execute GraphQL query
  Future<Map<String, dynamic>?> _executeQuery(
    String query,
    Map<String, dynamic>? variables,
  ) async {
    try {
      final headers = await _getHeaders();
      final response = await http.post(
        Uri.parse(_endpoint),
        headers: headers,
        body: jsonEncode({
          'query': query,
          'variables': variables,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'];
      }
      
      print('Query error: ${response.body}');
      return null;
    } catch (e) {
      print('Error executing query: $e');
      return null;
    }
  }

  // ========== USER OPERATIONS ==========

  Future<Map<String, dynamic>?> createUser({
    required String username,
    required String email,
    String? profileImageUrl,
    String? bio,
  }) async {
    const query = '''
      mutation CreateUser(
        \$username: String!
        \$email: String!
        \$profileImageUrl: String
        \$bio: String
      ) {
        user_insert(data: {
          username: \$username
          email: \$email
          profileImageUrl: \$profileImageUrl
          bio: \$bio
        }) {
          username
          email
          createdAt
        }
      }
    ''';

    return _executeQuery(query, {
      'username': username,
      'email': email,
      'profileImageUrl': profileImageUrl,
      'bio': bio,
    });
  }

  Future<Map<String, dynamic>?> getUserByEmail(String email) async {
    const query = '''
      query GetUserByEmail(\$email: String!) {
        users(where: { email: { eq: \$email } }) {
          username
          email
          bio
          profileImageUrl
          createdAt
        }
      }
    ''';

    return _executeQuery(query, {'email': email});
  }

  Future<Map<String, dynamic>?> getUserByUsername(String username) async {
    const query = '''
      query GetUserByUsername(\$username: String!) {
        users(where: { username: { eq: \$username } }) {
          username
          email
          bio
          profileImageUrl
          createdAt
        }
      }
    ''';

    return _executeQuery(query, {'username': username});
  }

  Future<Map<String, dynamic>?> updateUserProfile({
    required String username,
    String? bio,
    String? profileImageUrl,
  }) async {
    const query = '''
      mutation UpdateUserProfile(
        \$username: String!
        \$bio: String
        \$profileImageUrl: String
      ) {
        user_update(
          key: { username: \$username }
          data: {
            bio: \$bio
            profileImageUrl: \$profileImageUrl
          }
        ) {
          username
          bio
          profileImageUrl
        }
      }
    ''';

    return _executeQuery(query, {
      'username': username,
      'bio': bio,
      'profileImageUrl': profileImageUrl,
    });
  }

  // ========== POST OPERATIONS ==========

  Future<Map<String, dynamic>?> createPost({
    required String authorUsername,
    required String contentText,
    String? mediaUrl,
    String? mediaType,
  }) async {
    const query = '''
      mutation CreatePost(
        \$authorUsername: String!
        \$contentText: String!
        \$mediaUrl: String
        \$mediaType: String
      ) {
        post_insert(data: {
          author: { username: \$authorUsername }
          contentText: \$contentText
          mediaUrl: \$mediaUrl
          mediaType: \$mediaType
        }) {
          contentText
          mediaUrl
          createdAt
          author {
            username
            profileImageUrl
          }
        }
      }
    ''';

    return _executeQuery(query, {
      'authorUsername': authorUsername,
      'contentText': contentText,
      'mediaUrl': mediaUrl,
      'mediaType': mediaType,
    });
  }

  Future<List<Map<String, dynamic>>> getFeedPosts({int limit = 20}) async {
    const query = '''
      query GetFeedPosts(\$limit: Int!) {
        posts(orderBy: [{ createdAt: DESC }], limit: \$limit) {
          contentText
          mediaUrl
          mediaType
          createdAt
          author {
            username
            profileImageUrl
          }
        }
      }
    ''';

    final result = await _executeQuery(query, {'limit': limit});
    if (result != null && result['posts'] != null) {
      return List<Map<String, dynamic>>.from(result['posts']);
    }
    return [];
  }

  Future<List<Map<String, dynamic>>> getUserPosts({
    required String username,
    int limit = 20,
  }) async {
    const query = '''
      query GetUserPosts(\$username: String!, \$limit: Int!) {
        posts(
          where: { author: { username: { eq: \$username } } }
          orderBy: [{ createdAt: DESC }]
          limit: \$limit
        ) {
          contentText
          mediaUrl
          mediaType
          createdAt
        }
      }
    ''';

    final result = await _executeQuery(query, {
      'username': username,
      'limit': limit,
    });
    
    if (result != null && result['posts'] != null) {
      return List<Map<String, dynamic>>.from(result['posts']);
    }
    return [];
  }

  // ========== LIKE OPERATIONS ==========

  Future<bool> likePost({
    required String username,
    required String postId,
  }) async {
    const query = '''
      mutation LikePost(\$username: String!, \$postId: UUID!) {
        like_insert(data: {
          user: { username: \$username }
          post: { id: \$postId }
        }) {
          createdAt
        }
      }
    ''';

    final result = await _executeQuery(query, {
      'username': username,
      'postId': postId,
    });
    
    return result != null;
  }

  // ========== COMMENT OPERATIONS ==========

  Future<Map<String, dynamic>?> addComment({
    required String username,
    required String postId,
    required String text,
  }) async {
    const query = '''
      mutation AddComment(
        \$username: String!
        \$postId: UUID!
        \$text: String!
      ) {
        comment_insert(data: {
          user: { username: \$username }
          post: { id: \$postId }
          text: \$text
        }) {
          text
          createdAt
          user {
            username
            profileImageUrl
          }
        }
      }
    ''';

    return _executeQuery(query, {
      'username': username,
      'postId': postId,
      'text': text,
    });
  }

  Future<List<Map<String, dynamic>>> getPostComments(String postId) async {
    const query = '''
      query GetPostComments(\$postId: UUID!) {
        comments(where: { post: { id: { eq: \$postId } } }) {
          text
          createdAt
          user {
            username
            profileImageUrl
          }
        }
      }
    ''';

    final result = await _executeQuery(query, {'postId': postId});
    
    if (result != null && result['comments'] != null) {
      return List<Map<String, dynamic>>.from(result['comments']);
    }
    return [];
  }

  // ========== FOLLOW OPERATIONS ==========

  Future<bool> followUser({
    required String followerUsername,
    required String followedUsername,
  }) async {
    const query = '''
      mutation FollowUser(
        \$followerUsername: String!
        \$followedUsername: String!
      ) {
        follow_insert(data: {
          follower: { username: \$followerUsername }
          followed: { username: \$followedUsername }
        }) {
          createdAt
        }
      }
    ''';

    final result = await _executeQuery(query, {
      'followerUsername': followerUsername,
      'followedUsername': followedUsername,
    });
    
    return result != null;
  }

  Future<List<Map<String, dynamic>>> getFollowers(String username) async {
    const query = '''
      query GetFollowers(\$username: String!) {
        follows(where: { followed: { username: { eq: \$username } } }) {
          createdAt
          follower {
            username
            profileImageUrl
            bio
          }
        }
      }
    ''';

    final result = await _executeQuery(query, {'username': username});
    
    if (result != null && result['follows'] != null) {
      return List<Map<String, dynamic>>.from(result['follows']);
    }
    return [];
  }

  Future<List<Map<String, dynamic>>> getFollowing(String username) async {
    const query = '''
      query GetFollowing(\$username: String!) {
        follows(where: { follower: { username: { eq: \$username } } }) {
          createdAt
          followed {
            username
            profileImageUrl
            bio
          }
        }
      }
    ''';

    final result = await _executeQuery(query, {'username': username});
    
    if (result != null && result['follows'] != null) {
      return List<Map<String, dynamic>>.from(result['follows']);
    }
    return [];
  }

  // ========== BLOCK OPERATIONS ==========

  Future<bool> blockUser({
    required String blockerUsername,
    required String blockedUsername,
  }) async {
    const query = '''
      mutation BlockUser(
        \$blockerUsername: String!
        \$blockedUsername: String!
      ) {
        block_insert(data: {
          blocker: { username: \$blockerUsername }
          blocked: { username: \$blockedUsername }
        }) {
          createdAt
        }
      }
    ''';

    final result = await _executeQuery(query, {
      'blockerUsername': blockerUsername,
      'blockedUsername': blockedUsername,
    });
    
    return result != null;
  }
}