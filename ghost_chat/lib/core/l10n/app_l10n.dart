import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n_catalog.dart';

/// Uygulama içi Çoklu Dil (TR / EN) ve Resmi Yasal Bağlantı Yöneticisi.
class AppL10n extends ChangeNotifier {
  AppL10n._();
  static final AppL10n instance = AppL10n._();

  static const String _langKey = 'ghost_app_lang_v1';

  /// Canlı Firebase Hosting web sitesi ve yasal sayfa adresleri (sürekli açık, ücretsiz SSL)
  static const String websiteUrl = 'https://ghost-chat-ae9f9.web.app';
  static const String privacyUrl = 'https://ghost-chat-ae9f9.web.app/privacy.html';
  static const String termsUrl = 'https://ghost-chat-ae9f9.web.app/terms.html';
  static const String kvkkUrl = 'https://ghost-chat-ae9f9.web.app/kvkk.html';
  static const String deleteAccountUrl =
      'https://ghost-chat-ae9f9.web.app/delete-account.html';

  String _languageCode = 'tr';
  String get languageCode => _languageCode;
  bool get isEnglish => _languageCode == 'en';

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_langKey);
      if (saved == 'en' || saved == 'tr') {
        _languageCode = saved!;
      }
    } catch (_) {}
  }

  Future<void> setLanguage(String code) async {
    if (code != 'tr' && code != 'en') return;
    if (_languageCode == code) return;
    _languageCode = code;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_langKey, code);
    } catch (_) {}
  }

  /// Seçili dile göre Türkçe veya İngilizce metni döndürür.
  String tr(String trText, String enText) => isEnglish ? enText : trText;

  /// Katalogda karşılığı varsa İngilizceye çevirir. Yoksa kaynak metin kalır.
  String s(String source) {
    if (!isEnglish || source.isEmpty) return source;
    return l10nCatalog[source] ?? source;
  }

  static AppL10n of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppL10nScope>();
    return scope?.notifier ?? instance;
  }
}

class AppL10nScope extends InheritedNotifier<AppL10n> {
  const AppL10nScope({
    super.key,
    required AppL10n notifier,
    required super.child,
  }) : super(notifier: notifier);
}
