import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Karşı tarafın mesajını, bu cihazın okuma diline çevirir.
///
/// Ücretli anahtar yok. MyMemory'nin ücretsiz ucu kullanılır ve aynı metin
/// bellekte tekrar istenmez.
class LiveTranslate extends ChangeNotifier {
  LiveTranslate._();
  static final LiveTranslate instance = LiveTranslate._();

  static const languages = <String, String>{
    'tr': 'Türkçe',
    'en': 'English',
    'de': 'Deutsch',
    'fr': 'Français',
    'es': 'Español',
    'ar': 'العربية',
    'ru': 'Русский',
  };

  static const _prefKey = 'read_language_v1';
  String _language = 'tr';
  final Map<String, String> _cache = {};

  String get language => _language;
  String get languageLabel => languages[_language] ?? _language;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (saved != null && languages.containsKey(saved)) {
        _language = saved;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setLanguage(String code) async {
    if (!languages.containsKey(code) || code == _language) return;
    _language = code;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, code);
    } catch (_) {}
  }

  /// Harf ve kısa kelime ipuçlarıyla kaynak dili tahmin eder.
  static String detect(String text) {
    final sample = text.trim();
    if (sample.isEmpty) return 'en';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(sample)) return 'ar';
    if (RegExp(r'[\u0400-\u04FF]').hasMatch(sample)) return 'ru';
    if (RegExp(r'[ğüşıĞÜŞİ]').hasMatch(sample)) return 'tr';
    if (RegExp(r'[äöüßÄÖÜ]').hasMatch(sample)) return 'de';
    final folded = sample.toLowerCase();
    var tr = 0;
    var de = 0;
    var en = 0;
    var fr = 0;
    var es = 0;
    for (final word in folded.split(RegExp(r'[^a-zçğıöşü]+'))) {
      if (word.isEmpty) continue;
      if (_trWords.contains(word)) tr++;
      if (_deWords.contains(word)) de++;
      if (_enWords.contains(word)) en++;
      if (_frWords.contains(word)) fr++;
      if (_esWords.contains(word)) es++;
    }
    final best = [
      MapEntry('tr', tr),
      MapEntry('de', de),
      MapEntry('en', en),
      MapEntry('fr', fr),
      MapEntry('es', es),
    ]..sort((a, b) => b.value.compareTo(a.value));
    if (best.first.value == 0) return 'en';
    return best.first.key;
  }

  /// Aynı dildeyse veya çeviri alınamazsa null.
  Future<String?> translate(String text) async {
    final clean = text.trim();
    if (clean.length < 2 || clean.length > 450) return null;
    final from = detect(clean);
    if (from == _language) return null;
    final cacheKey = '$from|$_language|$clean';
    final hit = _cache[cacheKey];
    if (hit != null) return hit.isEmpty ? null : hit;
    try {
      final uri = Uri.parse(
        'https://api.mymemory.translated.net/get?q=${Uri.encodeComponent(clean)}&langpair=$from|$_language',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) {
        _cache[cacheKey] = '';
        return null;
      }
      final body = jsonDecode(response.body);
      final translated = '${body is Map ? (body['responseData']?['translatedText'] ?? '') : ''}'.trim();
      if (translated.isEmpty ||
          translated.toUpperCase().contains('MYMEMORY WARNING') ||
          translated == clean) {
        _cache[cacheKey] = '';
        return null;
      }
      if (_cache.length > 400) _cache.clear();
      _cache[cacheKey] = translated;
      return translated;
    } catch (_) {
      return null;
    }
  }
}

const _trWords = {
  'bir', 've', 'bu', 'icin', 'için', 'mi', 'mı', 'mu', 'mü', 'değil',
  'degil', 'merhaba', 'selam', 'nasılsın', 'nasilsin', 'evet', 'hayır',
  'hayir', 'tamam', 'şimdi', 'simdi', 'yarın', 'yarin', 'gel', 'çok', 'cok',
};
const _enWords = {
  'the', 'and', 'you', 'what', 'this', 'have', 'with', 'that', 'hello',
  'are', 'was', 'for', 'your', 'please', 'thanks', 'today', 'tomorrow',
};
const _deWords = {
  'und', 'ich', 'nicht', 'das', 'ein', 'ist', 'hallo', 'danke', 'bitte',
  'wir', 'morgen', 'heute',
};
const _frWords = {
  'bonjour', 'merci', 'oui', 'non', 'je', 'vous', 'nous', 'avec', 'pour',
  'aujourd', 'demain',
};
const _esWords = {
  'hola', 'gracias', 'que', 'qué', 'por', 'una', 'como', 'cómo', 'hoy',
  'mañana', 'manana', 'esto',
};
