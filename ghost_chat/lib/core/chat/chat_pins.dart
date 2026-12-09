import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Birebir sohbetlerde yerel sabitleme. Kanal sabitlemesi Firestore'da durur.
class ChatPins extends ChangeNotifier {
  ChatPins._();
  static final ChatPins instance = ChatPins._();

  static const _key = 'dm_pins_v1';
  final Map<String, List<String>> _pins = {};

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      _pins.clear();
      decoded.forEach((key, value) {
        if (value is List) {
          _pins['$key'] = value.map((e) => '$e').toList();
        }
      });
      notifyListeners();
    } catch (_) {}
  }

  List<String> idsFor(String chatId) =>
      List<String>.unmodifiable(_pins[chatId] ?? const []);

  bool isPinned(String chatId, String messageId) =>
      _pins[chatId]?.contains(messageId) ?? false;

  Future<void> toggle(String chatId, String messageId) async {
    if (chatId.isEmpty || messageId.isEmpty) return;
    final list = _pins.putIfAbsent(chatId, () => []);
    if (!list.remove(messageId)) list.insert(0, messageId);
    if (list.length > 12) list.removeRange(12, list.length);
    if (list.isEmpty) _pins.remove(chatId);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(_pins));
    } catch (_) {}
  }
}
