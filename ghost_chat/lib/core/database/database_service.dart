import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';

class DatabaseService {
  static const String _baseUrl = 'https://your-cloud-sql-endpoint.com'; // Firebase'den alacağın URL
  
  // Singleton pattern
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  // HTTP headers
  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer ${FirebaseAuth.instance.currentUser?.uid ?? ""}',
  };

  // User Operations
  Future<Map<String, dynamic>?> createUser({
    required String uid,
    required String email,
    required String username,
    String? displayName,
    String? photoUrl,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/users'),
        headers: _headers,
        body: jsonEncode({
          'uid': uid,
          'email': email,
          'username': username,
          'display_name': displayName,
          'photo_url': photoUrl,
          'created_at': DateTime.now().toIso8601String(),
        }),
      );

      if (response.statusCode == 201) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      print('Error creating user: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> getUser(String uid) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/users/$uid'),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      print('Error getting user: $e');
      return null;
    }
  }

  // Post Operations
  Future<Map<String, dynamic>?> createPost({
    required String content,
    List<String>? imageUrls,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;

      final response = await http.post(
        Uri.parse('$_baseUrl/posts'),
        headers: _headers,
        body: jsonEncode({
          'user_id': user.uid,
          'content': content,
          'image_urls': imageUrls ?? [],
          'created_at': DateTime.now().toIso8601String(),
        }),
      );

      if (response.statusCode == 201) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      print('Error creating post: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getFeedPosts({
    int page = 1,
    int limit = 20,
  }) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/posts?page=$page&limit=$limit'),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(data['posts'] ?? []);
      }
      return [];
    } catch (e) {
      print('Error getting feed posts: $e');
      return [];
    }
  }

  // Follow Operations
  Future<bool> followUser(String targetUserId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;

      final response = await http.post(
        Uri.parse('$_baseUrl/follows'),
        headers: _headers,
        body: jsonEncode({
          'follower_id': user.uid,
          'following_id': targetUserId,
          'created_at': DateTime.now().toIso8601String(),
        }),
      );

      return response.statusCode == 201;
    } catch (e) {
      print('Error following user: $e');
      return false;
    }
  }

  Future<bool> unfollowUser(String targetUserId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;

      final response = await http.delete(
        Uri.parse('$_baseUrl/follows/$targetUserId'),
        headers: _headers,
      );

      return response.statusCode == 200;
    } catch (e) {
      print('Error unfollowing user: $e');
      return false;
    }
  }

  // Like Operations
  Future<bool> likePost(String postId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;

      final response = await http.post(
        Uri.parse('$_baseUrl/likes'),
        headers: _headers,
        body: jsonEncode({
          'user_id': user.uid,
          'post_id': postId,
          'created_at': DateTime.now().toIso8601String(),
        }),
      );

      return response.statusCode == 201;
    } catch (e) {
      print('Error liking post: $e');
      return false;
    }
  }

  // Search Operations
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/search/users?q=${Uri.encodeComponent(query)}'),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(data['users'] ?? []);
      }
      return [];
    } catch (e) {
      print('Error searching users: $e');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> searchPosts(String query) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/search/posts?q=${Uri.encodeComponent(query)}'),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(data['posts'] ?? []);
      }
      return [];
    } catch (e) {
      print('Error searching posts: $e');
      return [];
    }
  }
}