import 'dart:math';

import 'package:flutter/foundation.dart';

import '../security/explicit_content_guard.dart';

class BurnerMessage {
  final String id;
  final String sender;
  final String text;
  final DateTime createdAt;

  const BurnerMessage({
    required this.id,
    required this.sender,
    required this.text,
    required this.createdAt,
  });
}

class BurnerRoom {
  final String code;
  final String title;
  final DateTime createdAt;
  final DateTime expiresAt;
  final List<BurnerMessage> messages;

  BurnerRoom({
    required this.code,
    required this.title,
    required this.createdAt,
    required this.expiresAt,
    List<BurnerMessage>? messages,
  }) : messages = messages ?? [];

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  Duration get remaining {
    final diff = expiresAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }
}

/// Sıfır-iz geçici "Buharlaşan Oda" (Burner Room) yöneticisi.
///
/// Yalnızca RAM üzerinde tutulur; süre dolduğunda veya imha edildiğinde
/// tüm mesajlar anında bellekten temizlenir.
class BurnerRoomService extends ChangeNotifier {
  BurnerRoomService._();
  static final BurnerRoomService instance = BurnerRoomService._();

  final Map<String, BurnerRoom> _rooms = {};

  List<BurnerRoom> get activeRooms {
    purgeExpired();
    return _rooms.values.toList();
  }

  BurnerRoom createRoom({
    String title = 'Buharlaşan Oda',
    int ttlMinutes = 60,
    Random? random,
  }) {
    purgeExpired();
    final rng = random ?? Random.secure();
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final suffix =
        List.generate(6, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
    final code = 'GHOST-$suffix';
    final now = DateTime.now();
    final room = BurnerRoom(
      code: code,
      title: title.trim().isEmpty ? 'Buharlaşan Oda' : title.trim(),
      createdAt: now,
      expiresAt: now.add(Duration(minutes: ttlMinutes.clamp(5, 360))),
    );
    _rooms[code] = room;
    notifyListeners();
    return room;
  }

  BurnerRoom? getRoom(String code) {
    purgeExpired();
    return _rooms[code.trim().toUpperCase()];
  }

  bool sendMessage(String code, {required String sender, required String text}) {
    final room = getRoom(code);
    if (room == null || room.isExpired) return false;
    final clean = text.trim();
    if (clean.isEmpty) return false;
    if (ExplicitContentGuard.textIsExplicit(clean)) return false;
    room.messages.add(BurnerMessage(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      sender: sender,
      text: clean,
      createdAt: DateTime.now(),
    ));
    notifyListeners();
    return true;
  }

  void destroyRoom(String code) {
    final room = _rooms.remove(code.trim().toUpperCase());
    if (room != null) {
      room.messages.clear();
      notifyListeners();
    }
  }

  void purgeExpired() {
    final expired = _rooms.entries
        .where((e) => e.value.isExpired)
        .map((e) => e.key)
        .toList();
    if (expired.isEmpty) return;
    for (final key in expired) {
      _rooms[key]?.messages.clear();
      _rooms.remove(key);
    }
    notifyListeners();
  }
}
