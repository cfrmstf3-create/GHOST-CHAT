import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kanal ve sunucu bazlı süreli susturma (15 dk / 1 sa / 8 sa / 24 sa / süresiz)
/// ve okunmamış mesaj zaman damgası servisi.
class ChannelMuteService extends ChangeNotifier {
  ChannelMuteService._();
  static final ChannelMuteService instance = ChannelMuteService._();

  static const _muteKey = 'ghost_channel_mutes_v1';
  static const _readKey = 'ghost_channel_last_read_v1';

  /// targetId -> bitiş zamanı (null = süresiz susturuldu)
  final Map<String, DateTime?> _mutedUntil = {};
  final Map<String, DateTime> _lastReadAt = {};

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawMutes = prefs.getString(_muteKey);
      if (rawMutes != null && rawMutes.isNotEmpty) {
        final decoded = Map<String, dynamic>.from(jsonDecode(rawMutes) as Map);
        _mutedUntil.clear();
        for (final entry in decoded.entries) {
          final v = entry.value?.toString();
          _mutedUntil[entry.key] =
              (v == null || v == 'forever') ? null : DateTime.tryParse(v);
        }
      }
      final rawReads = prefs.getString(_readKey);
      if (rawReads != null && rawReads.isNotEmpty) {
        final decoded = Map<String, dynamic>.from(jsonDecode(rawReads) as Map);
        _lastReadAt.clear();
        for (final entry in decoded.entries) {
          final dt = DateTime.tryParse('${entry.value}');
          if (dt != null) _lastReadAt[entry.key] = dt;
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  bool isMuted(String targetId) {
    if (!_mutedUntil.containsKey(targetId)) return false;
    final until = _mutedUntil[targetId];
    if (until == null) return true; // süresiz
    if (DateTime.now().isAfter(until)) {
      _mutedUntil.remove(targetId);
      return false;
    }
    return true;
  }

  DateTime? mutedUntil(String targetId) =>
      isMuted(targetId) ? _mutedUntil[targetId] : null;

  /// [duration] null ise süresiz susturur.
  Future<void> mute(String targetId, {Duration? duration}) async {
    _mutedUntil[targetId] =
        duration == null ? null : DateTime.now().add(duration);
    notifyListeners();
    await _persist();
  }

  Future<void> unmute(String targetId) async {
    _mutedUntil.remove(targetId);
    notifyListeners();
    await _persist();
  }

  DateTime? lastReadAt(String channelId) => _lastReadAt[channelId];

  Future<void> markRead(String channelId, {DateTime? at}) async {
    _lastReadAt[channelId] = at ?? DateTime.now();
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final muteMap = _mutedUntil.map(
        (k, v) => MapEntry(k, v?.toIso8601String() ?? 'forever'),
      );
      await prefs.setString(_muteKey, jsonEncode(muteMap));
      final readMap =
          _lastReadAt.map((k, v) => MapEntry(k, v.toIso8601String()));
      await prefs.setString(_readKey, jsonEncode(readMap));
    } catch (_) {}
  }
}
