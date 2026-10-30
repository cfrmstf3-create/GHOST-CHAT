import 'package:flutter/foundation.dart';

/// Zengin Durum (Rich Presence) Türleri
enum PresenceActivityType {
  chatting,    // Ghost Chat'te Sohbet Ediyor
  coding,      // Kod Yazıyor (Cursor / VS Code)
  gaming,      // Oyunda
  listening,   // Müzik Dinliyor
  idle,        // Boşta / Dışarıda (AFK)
  custom,      // Özel Durum
}

class RichPresenceActivity {
  final PresenceActivityType type;
  final String title;
  final String details;
  final String icon;
  final DateTime startedAt;

  const RichPresenceActivity({
    required this.type,
    required this.title,
    required this.details,
    required this.icon,
    required this.startedAt,
  });

  Map<String, dynamic> toJson() => {
        'type': type.index,
        'title': title,
        'details': details,
        'icon': icon,
        'startedAt': startedAt.toIso8601String(),
      };

  factory RichPresenceActivity.fromJson(Map<String, dynamic> json) =>
      RichPresenceActivity(
        type: PresenceActivityType.values[json['type'] ?? 0],
        title: json['title'] ?? '',
        details: json['details'] ?? '',
        icon: json['icon'] ?? '👻',
        startedAt: json['startedAt'] != null
            ? DateTime.tryParse(json['startedAt']) ?? DateTime.now()
            : DateTime.now(),
      );
}

/// Zengin Durum (Rich Presence) Yöneticisi
/// Kullanıcının hangi odada olduğunu veya hangi geliştirme ortamında (Cursor/VS Code)
/// çalıştığını diğer kullanıcılara şık ve dinamik bir panelde gösterir.
class RichPresenceService extends ChangeNotifier {
  RichPresenceService._();
  static final RichPresenceService instance = RichPresenceService._();

  RichPresenceActivity _currentActivity = RichPresenceActivity(
    type: PresenceActivityType.chatting,
    title: 'GHOST CHAT',
    details: 'Sohbet Odasında Aktif',
    icon: '👻',
    startedAt: DateTime.now(),
  );

  RichPresenceActivity get currentActivity => _currentActivity;

  /// Kullanıcının durumunu dinamik olarak günceller
  void setActivity({
    required PresenceActivityType type,
    required String title,
    required String details,
    String? icon,
  }) {
    String resolvedIcon = icon ?? '👻';
    switch (type) {
      case PresenceActivityType.chatting:
        resolvedIcon = icon ?? '💬';
        break;
      case PresenceActivityType.coding:
        resolvedIcon = icon ?? '💻';
        break;
      case PresenceActivityType.gaming:
        resolvedIcon = icon ?? '🎮';
        break;
      case PresenceActivityType.listening:
        resolvedIcon = icon ?? '🎧';
        break;
      case PresenceActivityType.idle:
        resolvedIcon = icon ?? '🌙';
        break;
      case PresenceActivityType.custom:
        resolvedIcon = icon ?? '✨';
        break;
    }

    _currentActivity = RichPresenceActivity(
      type: type,
      title: title,
      details: details,
      icon: resolvedIcon,
      startedAt: DateTime.now(),
    );

    notifyListeners();
  }

  /// Hızlı Ön Ayarlar (Quick Presets)
  void setCodingStatus({String ideName = 'Cursor / VS Code', String project = 'GHOST CHAT'}) {
    setActivity(
      type: PresenceActivityType.coding,
      title: '$ideName\'de Geliştiriyor',
      details: project,
      icon: '⚡',
    );
  }

  void setGamingStatus({String gameName = 'Cyberpunk / CS2'}) {
    setActivity(
      type: PresenceActivityType.gaming,
      title: 'Oyunda: $gameName',
      details: 'Rahatsız Etmeyin',
      icon: '🎮',
    );
  }

  void setIdleStatus() {
    setActivity(
      type: PresenceActivityType.idle,
      title: 'Boşta (AFK)',
      details: 'Klavyeden uzakta',
      icon: '🌙',
    );
  }

  void setChattingRoomStatus(String roomOrChannel) {
    setActivity(
      type: PresenceActivityType.chatting,
      title: 'GHOST CHAT',
      details: '#$roomOrChannel kanalında sohbet ediyor',
      icon: '💬',
    );
  }
}
