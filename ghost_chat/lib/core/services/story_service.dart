import 'dart:async';
import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../security/explicit_content_guard.dart';
import 'ghost_guard_service.dart';
import 'firestore_rest.dart';
import 'mssql_api_service.dart';
import 'music_search_service.dart';
import 'story_policy.dart';

class GhostStory {
  final String id;
  final String authorUid;
  final String authorName;
  final String? avatarUrl;
  final String text;
  final String? imageUrl;
  final DateTime createdAt;
  final DateTime expiresAt;
  final List<String> viewerUids;
  final StoryMusic? music;
  final double? textX;
  final double? textY;
  final int textColor;
  final int textMode;
  final String? background;

  const GhostStory({
    required this.id,
    required this.authorUid,
    required this.authorName,
    this.avatarUrl,
    this.text = '',
    this.imageUrl,
    required this.createdAt,
    required this.expiresAt,
    this.viewerUids = const [],
    this.music,
    this.textX,
    this.textY,
    this.textColor = 0,
    this.textMode = 0,
    this.background,
  });

  bool isLiveAt(DateTime now) => StoryPolicy.isLive(createdAt, now);

  bool seenBy(String uid) => viewerUids.contains(uid);

  factory GhostStory.fromMap(String id, Map<String, dynamic> data) {
    final created = _asDate(data['createdAt']) ?? DateTime.now();
    final expires = _asDate(data['expiresAt']) ?? StoryPolicy.expiresAt(created);
    final viewers = data['viewerUids'];
    return GhostStory(
      id: id,
      authorUid: '${data['authorUid'] ?? ''}',
      authorName: '${data['authorName'] ?? 'Üye'}',
      avatarUrl: data['avatarUrl'] as String?,
      text: '${data['text'] ?? ''}',
      imageUrl: data['imageUrl'] as String?,
      createdAt: created,
      expiresAt: expires,
      viewerUids: viewers is List
          ? viewers.map((e) => '$e').where((e) => e.isNotEmpty).toList()
          : const [],
      music: StoryMusic.fromMap(data['music']),
      textX: (data['textX'] as num?)?.toDouble(),
      textY: (data['textY'] as num?)?.toDouble(),
      textColor: (data['textColor'] as num?)?.toInt() ?? 0,
      textMode: (data['textMode'] as num?)?.toInt() ?? 0,
      background: data['background'] as String?,
    );
  }
}

DateTime? _asDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is Timestamp) return value.toDate();
  if (value is String) return DateTime.tryParse(value);
  return null;
}

/// 24 saatlik hikayeler. Süresi dolanlar okunurken elenir.
class StoryService extends ChangeNotifier {
  StoryService._();
  static final StoryService instance = StoryService._();

  static const String collection = 'stories';

  List<GhostStory> _stories = [];
  List<GhostStory> get stories => List.unmodifiable(_stories);
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _liveSub;

  /// Durumları gerçek zamanlı olarak dinler (yeni paylaşılan durumlar herkeste
  /// anında görünür).
  void startLiveSync() {
    if (_useRest) {
      refresh();
      return;
    }
    if (_liveSub != null) return;
    try {
      _liveSub = FirebaseFirestore.instance
          .collection(collection)
          .orderBy('createdAt', descending: true)
          .limit(80)
          .snapshots()
          .listen(
        (snap) {
          final now = DateTime.now();
          final live = <GhostStory>[];
          for (final d in snap.docs) {
            final story = GhostStory.fromMap(d.id, d.data());
            if (story.authorUid.isEmpty || !story.isLiveAt(now)) continue;
            live.add(story);
          }
          live.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          _stories = live;
          notifyListeners();
        },
        onError: (_) => refresh(),
      );
    } catch (_) {
      refresh();
    }
  }

  bool get _useRest {
    if (MssqlApiService.isEnabled) return true;
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) return true;
    try {
      return Firebase.apps.isEmpty;
    } catch (_) {
      return true;
    }
  }

  List<GhostStory> liveAt(DateTime now) =>
      _stories.where((s) => s.isLiveAt(now)).toList();

  Map<String, List<GhostStory>> groupedByAuthor(DateTime now) {
    final groups = <String, List<GhostStory>>{};
    for (final story in liveAt(now)) {
      groups.putIfAbsent(story.authorUid, () => []).add(story);
    }
    for (final list in groups.values) {
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    return groups;
  }

  Future<void> refresh() async {
    try {
      final rows = await _loadRaw();
      final now = DateTime.now();
      final live = <GhostStory>[];
      for (final row in rows) {
        final story = GhostStory.fromMap(row.id, row.data);
        if (story.authorUid.isEmpty || !story.isLiveAt(now)) continue;
        live.add(story);
      }
      live.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _stories = live;
      notifyListeners();
    } catch (e) {
      debugPrint('StoryService.refresh: $e');
    }
  }

  Future<void> publish({
    required String authorUid,
    required String authorName,
    String? avatarUrl,
    String text = '',
    String? imageUrl,
    StoryMusic? music,
    double? textX,
    double? textY,
    int textColor = 0,
    int textMode = 0,
    String? background,
  }) async {
    final trimmed = text.trim();
    final image = (imageUrl ?? '').trim();
    if (authorUid.isEmpty ||
        (trimmed.isEmpty && image.isEmpty && music == null)) {
      return;
    }
    if (GhostGuardService.instance
        .isPotentiallySensitiveContent(trimmed, image)) {
      throw const ExplicitContentException();
    }
    final now = DateTime.now();
    final id = 'story_${authorUid}_${now.millisecondsSinceEpoch}';
    final data = <String, dynamic>{
      'authorUid': authorUid,
      'authorName': authorName,
      if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatarUrl': avatarUrl,
      'text': trimmed,
      if (image.isNotEmpty) 'imageUrl': image,
      if (music != null) 'music': music.toMap(),
      if (textX != null) 'textX': textX.clamp(0.05, 0.95),
      if (textY != null) 'textY': textY.clamp(0.08, 0.82),
      'textColor': textColor.clamp(0, 4),
      'textMode': textMode.clamp(0, 2),
      if (background != null && background.isNotEmpty) 'background': background,
      'createdAt': now,
      'expiresAt': StoryPolicy.expiresAt(now),
      'viewerUids': <String>[],
    };
    await _write(id, data);
    await refresh();
  }

  Future<void> markViewed(String storyId, String uid) async {
    if (storyId.isEmpty || uid.isEmpty) return;
    final index = _stories.indexWhere((s) => s.id == storyId);
    if (index < 0) return;
    final current = _stories[index];
    if (current.viewerUids.contains(uid)) return;
    final nextViewers = StoryPolicy.addViewer(current.viewerUids, uid);
    _stories[index] = GhostStory(
      id: current.id,
      authorUid: current.authorUid,
      authorName: current.authorName,
      avatarUrl: current.avatarUrl,
      text: current.text,
      imageUrl: current.imageUrl,
      createdAt: current.createdAt,
      expiresAt: current.expiresAt,
      viewerUids: nextViewers,
      music: current.music,
      textX: current.textX,
      textY: current.textY,
      textColor: current.textColor,
      textMode: current.textMode,
      background: current.background,
    );
    notifyListeners();
    try {
      if (_useRest) {
        await FirestoreRest.setDoc(
          collection,
          storyId,
          {'viewerUids': nextViewers},
          merge: true,
        );
        return;
      }
      await FirebaseFirestore.instance.collection(collection).doc(storyId).set(
        {'viewerUids': nextViewers},
        SetOptions(merge: true),
      );
    } catch (e) {
      debugPrint('StoryService.markViewed: $e');
    }
  }

  Future<List<({String id, Map<String, dynamic> data})>> _loadRaw() async {
    if (_useRest) {
      final docs = await FirestoreRest.query(
        collection,
        orderBy: 'createdAt',
        descending: true,
        limit: 80,
      );
      return docs
          .map((d) => (id: '${d['_docId'] ?? d['id'] ?? ''}', data: d))
          .where((row) => row.id.isNotEmpty)
          .toList();
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection(collection)
          .orderBy('createdAt', descending: true)
          .limit(80)
          .get();
      return snap.docs.map((d) => (id: d.id, data: d.data())).toList();
    } catch (_) {
      final docs = await FirestoreRest.query(
        collection,
        orderBy: 'createdAt',
        descending: true,
        limit: 80,
      );
      return docs
          .map((d) => (id: '${d['_docId'] ?? d['id'] ?? ''}', data: d))
          .where((row) => row.id.isNotEmpty)
          .toList();
    }
  }

  Future<void> _write(String id, Map<String, dynamic> data) async {
    if (_useRest) {
      await FirestoreRest.setDoc(collection, id, data);
      return;
    }
    try {
      await FirebaseFirestore.instance.collection(collection).doc(id).set(data);
    } catch (_) {
      await FirestoreRest.setDoc(collection, id, data);
    }
  }
}
