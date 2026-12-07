import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../security/auth_token_manager.dart';
import 'mssql_api_service.dart';

class ChannelReadState {
  final String channelId;
  final String lastMessageId;
  final int unreadCount;
  final int mentionCount;

  const ChannelReadState({
    required this.channelId,
    required this.lastMessageId,
    required this.unreadCount,
    required this.mentionCount,
  });

  factory ChannelReadState.fromJson(String channelId, Map<String, dynamic> map) {
    return ChannelReadState(
      channelId: channelId,
      lastMessageId: (map['lastMessageId'] ?? map['last_message_id'] ?? '').toString(),
      unreadCount: int.tryParse('${map['unreadCount'] ?? map['unread_count'] ?? 0}') ?? 0,
      mentionCount: int.tryParse('${map['mentionCount'] ?? map['mention_count'] ?? 0}') ?? 0,
    );
  }
}

/// Ghost Chat - Rust Read-States (`lil` kilitli) & Redis Okunma Durumu İstemcisi.
class ReadStateService extends ChangeNotifier {
  ReadStateService._();
  static final ReadStateService instance = ReadStateService._();

  final Map<String, ChannelReadState> _states = {};
  String _activeEngine = 'local';

  @visibleForTesting
  http.Client? httpClientForTest;

  @visibleForTesting
  Future<String?> Function()? authTokenResolverForTest;

  String get activeEngine => _activeEngine;

  int unreadCountFor(String channelId) => _states[channelId]?.unreadCount ?? 0;

  int get totalUnreadCount =>
      _states.values.fold<int>(0, (sum, s) => sum + s.unreadCount);

  Future<String?> _resolveToken() async {
    if (authTokenResolverForTest != null) {
      return authTokenResolverForTest!();
    }
    try {
      if (Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null) {
        final t = await FirebaseAuth.instance.currentUser!.getIdToken();
        if (t != null && t.isNotEmpty) return t;
      }
    } catch (_) {}
    return AuthTokenManager.instance.getValidIdToken();
  }

  Future<void> syncFromServer() async {
    final token = await _resolveToken();
    if (token == null || token.isEmpty) return;
    final client = httpClientForTest ?? http.Client();
    try {
      final res = await client
          .get(
            Uri.parse('${MssqlApiService.baseUrl}/api/read-states'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        _activeEngine = (json['engine'] ?? 'rust-read-states').toString();
        final rawStates = json['states'];
        if (rawStates is Map) {
          _states.clear();
          rawStates.forEach((k, v) {
            if (v is Map) {
              _states[k.toString()] = ChannelReadState.fromJson(
                k.toString(),
                Map<String, dynamic>.from(v),
              );
            }
          });
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('ReadStateService.syncFromServer: $e');
    } finally {
      if (httpClientForTest == null) client.close();
    }
  }

  Future<bool> ackChannel(String channelId, String lastMessageId) async {
    if (channelId.isEmpty || lastMessageId.isEmpty) return false;
    _states[channelId] = ChannelReadState(
      channelId: channelId,
      lastMessageId: lastMessageId,
      unreadCount: 0,
      mentionCount: 0,
    );
    notifyListeners();

    final token = await _resolveToken();
    if (token == null || token.isEmpty) return false;
    final client = httpClientForTest ?? http.Client();
    try {
      final res = await client
          .post(
            Uri.parse(
              '${MssqlApiService.baseUrl}/api/read-states/${Uri.encodeComponent(channelId)}/ack',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'lastMessageId': lastMessageId}),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        _activeEngine = (json['engine'] ?? _activeEngine).toString();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('ReadStateService.ackChannel: $e');
      return false;
    } finally {
      if (httpClientForTest == null) client.close();
    }
  }

  void clearForTest() {
    _states.clear();
    _activeEngine = 'local';
    httpClientForTest = null;
    authTokenResolverForTest = null;
  }
}
