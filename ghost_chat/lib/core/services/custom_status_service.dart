import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CustomStatus {
  final String emoji;
  final String activity; // Oynuyor, Dinliyor, İzliyor, Kodluyor, Özel
  final String text;
  final DateTime? expiresAt;

  const CustomStatus({
    required this.emoji,
    required this.activity,
    required this.text,
    this.expiresAt,
  });

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  String get formatted {
    final prefix = activity == 'Özel' || activity.isEmpty ? '' : '$activity: ';
    return '${emoji.isNotEmpty ? '$emoji ' : ''}$prefix$text'.trim();
  }

  Map<String, dynamic> toMap() => {
        'emoji': emoji,
        'activity': activity,
        'text': text,
        'expiresAt': expiresAt?.toIso8601String(),
      };

  factory CustomStatus.fromMap(Map<String, dynamic> map) {
    final rawExp = map['expiresAt']?.toString();
    return CustomStatus(
      emoji: '${map['emoji'] ?? ''}',
      activity: '${map['activity'] ?? 'Özel'}',
      text: '${map['text'] ?? ''}',
      expiresAt: rawExp != null && rawExp.isNotEmpty
          ? DateTime.tryParse(rawExp)
          : null,
    );
  }
}

/// Kullanıcının "Şu an oynuyor / dinliyor / özel durum" bilgisini yönetir.
class CustomStatusService extends ChangeNotifier {
  CustomStatusService._();
  static final CustomStatusService instance = CustomStatusService._();

  static const _prefsKey = 'ghost_custom_status_v1';

  CustomStatus? _status;

  CustomStatus? get current {
    if (_status != null && _status!.isExpired) {
      _status = null;
    }
    return _status;
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final parsed = CustomStatus.fromMap(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      _status = parsed.isExpired ? null : parsed;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setStatus(CustomStatus status) async {
    _status = status;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(status.toMap()));
    } catch (_) {}
  }

  Future<void> clear() async {
    _status = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }
}
