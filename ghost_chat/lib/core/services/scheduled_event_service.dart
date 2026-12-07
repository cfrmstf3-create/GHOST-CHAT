import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync_helper.dart';

class ScheduledEvent {
  final String id;
  final String serverId;
  final String title;
  final String description;
  final String location;
  final DateTime startsAt;
  final List<String> interestedUids;

  ScheduledEvent({
    required this.id,
    required this.serverId,
    required this.title,
    required this.description,
    required this.location,
    required this.startsAt,
    List<String>? interestedUids,
  }) : interestedUids = interestedUids ?? [];

  bool get isPast => DateTime.now().isAfter(startsAt.add(const Duration(hours: 2)));

  Duration get timeUntil {
    final diff = startsAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'serverId': serverId,
        'title': title,
        'description': description,
        'location': location,
        'startsAt': startsAt.toIso8601String(),
        'interestedUids': interestedUids,
      };

  factory ScheduledEvent.fromMap(Map<String, dynamic> map) => ScheduledEvent(
        id: '${map['id'] ?? ''}',
        serverId: '${map['serverId'] ?? ''}',
        title: '${map['title'] ?? ''}',
        description: '${map['description'] ?? ''}',
        location: '${map['location'] ?? ''}',
        startsAt: DateTime.tryParse('${map['startsAt'] ?? ''}') ??
            DateTime.now().add(const Duration(hours: 1)),
        interestedUids:
            List<String>.from(map['interestedUids'] as List? ?? const []),
      );
}

/// Sunucular için planlı etkinlik (Scheduled Events) servisi.
class ScheduledEventService extends ChangeNotifier {
  ScheduledEventService._();
  static final ScheduledEventService instance = ScheduledEventService._();

  static const _prefsKey = 'ghost_scheduled_events_v1';

  final List<ScheduledEvent> _events = [];

  List<ScheduledEvent> eventsForServer(String serverId) {
    final list = _events
        .where((e) => e.serverId == serverId && !e.isPast)
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return list;
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw) as List;
      _events
        ..clear()
        ..addAll(list.map((e) =>
            ScheduledEvent.fromMap(Map<String, dynamic>.from(e as Map))));
      notifyListeners();
    } catch (_) {}
  }

  Future<ScheduledEvent> createEvent({
    required String serverId,
    required String title,
    String description = '',
    String location = 'Ses Odası',
    required DateTime startsAt,
    required String creatorUid,
  }) async {
    final ev = ScheduledEvent(
      id: 'ev_${DateTime.now().microsecondsSinceEpoch}',
      serverId: serverId,
      title: title.trim(),
      description: description.trim(),
      location: location.trim().isEmpty ? 'Ses Odası' : location.trim(),
      startsAt: startsAt,
      interestedUids: [if (creatorUid.isNotEmpty) creatorUid],
    );
    _events.add(ev);
    notifyListeners();
    await _persist();
    await CloudSyncHelper.setDoc(
      'servers/$serverId/events/${ev.id}',
      ev.toMap(),
    );
    return ev;
  }

  Future<void> syncServerEvents(String serverId) async {
    if (serverId.isEmpty) return;
    final docs = await CloudSyncHelper.queryCollection(
      'servers/$serverId/events',
    );
    if (docs.isEmpty) return;
    for (final map in docs) {
      final remote = ScheduledEvent.fromMap(map);
      if (remote.id.isEmpty) continue;
      final idx = _events.indexWhere((e) => e.id == remote.id);
      if (idx >= 0) {
        _events[idx] = remote;
      } else {
        _events.add(remote);
      }
    }
    notifyListeners();
    await _persist();
  }

  Future<void> toggleInterested(String eventId, String uid) async {
    final ev = _events.where((e) => e.id == eventId).firstOrNull;
    if (ev == null || uid.isEmpty) return;
    if (ev.interestedUids.contains(uid)) {
      ev.interestedUids.remove(uid);
    } else {
      ev.interestedUids.add(uid);
    }
    notifyListeners();
    await _persist();
    await CloudSyncHelper.setDoc(
      'servers/${ev.serverId}/events/${ev.id}',
      ev.toMap(),
    );
  }

  Future<void> deleteEvent(String eventId) async {
    ScheduledEvent? removed;
    for (final ev in _events) {
      if (ev.id == eventId) {
        removed = ev;
        break;
      }
    }
    _events.removeWhere((e) => e.id == eventId);
    notifyListeners();
    await _persist();
    if (removed != null && removed.serverId.isNotEmpty) {
      await CloudSyncHelper.deleteDoc(
        'servers/${removed.serverId}/events/${removed.id}',
      );
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_events.map((e) => e.toMap()).toList()),
      );
    } catch (_) {}
  }
}
