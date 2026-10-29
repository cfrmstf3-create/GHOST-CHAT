import 'package:flutter/material.dart';

class CountryFlagTheme {
  final String code;
  final String name;
  final String emoji;
  final List<Color> bannerGradient;
  final String subtitle;
  final IconData? secondaryIcon;

  const CountryFlagTheme({
    required this.code,
    required this.name,
    required this.emoji,
    required this.bannerGradient,
    required this.subtitle,
    this.secondaryIcon,
  });
}

class CountryFlagsData {
  static const List<CountryFlagTheme> allFlags = [
    CountryFlagTheme(
      code: 'TR',
      name: 'Türkiye',
      emoji: '🇹🇷',
      bannerGradient: [
        Color(0xFFE30A17),
        Color(0xFF8B0000),
        Color(0xFF1E0005),
      ],
      subtitle: 'Ay Yıldızlı Al Bayrak',
    ),
    CountryFlagTheme(
      code: 'AZ',
      name: 'Azerbaycan',
      emoji: '🇦🇿',
      bannerGradient: [
        Color(0xFF0092BC),
        Color(0xFFE4002B),
        Color(0xFF009739),
      ],
      subtitle: 'Üçrengli Bayraq',
    ),
    CountryFlagTheme(
      code: 'KZ',
      name: 'Kazakistan',
      emoji: '🇰🇿',
      bannerGradient: [
        Color(0xFF00AFCA),
        Color(0xFF00758A),
        Color(0xFFFFD100),
      ],
      subtitle: 'Bozkırın Altın Kartalı',
    ),
    CountryFlagTheme(
      code: 'UZ',
      name: 'Özbekistan',
      emoji: '🇺🇿',
      bannerGradient: [
        Color(0xFF1EB53A),
        Color(0xFFCE1126),
        Color(0xFF0099B5),
      ],
      subtitle: 'Hilal ve 12 Yıldız',
    ),
    CountryFlagTheme(
      code: 'TM',
      name: 'Türkmenistan',
      emoji: '🇹🇲',
      bannerGradient: [
        Color(0xFF009944),
        Color(0xFF005826),
        Color(0xFF990000),
      ],
      subtitle: 'Beş Halı Göllü Yeşil Bayrak',
    ),
    CountryFlagTheme(
      code: 'KG',
      name: 'Kırgızistan',
      emoji: '🇰🇬',
      bannerGradient: [
        Color(0xFFE11C24),
        Color(0xFF8A0005),
        Color(0xFFFFD100),
      ],
      subtitle: 'Kırk Işınlı Altın Güneş',
    ),
    CountryFlagTheme(
      code: 'DE',
      name: 'Almanya',
      emoji: '🇩🇪',
      bannerGradient: [
        Color(0xFF000000),
        Color(0xFFDD0000),
        Color(0xFFFFCE00),
      ],
      subtitle: 'Schwarz-Rot-Gold',
    ),
    CountryFlagTheme(
      code: 'US',
      name: 'Amerika Birleşik Devletleri',
      emoji: '🇺🇸',
      bannerGradient: [
        Color(0xFF0A3161),
        Color(0xFFB31942),
        Color(0xFF071830),
      ],
      subtitle: 'Stars and Stripes',
    ),
    CountryFlagTheme(
      code: 'GB',
      name: 'Birleşik Krallık',
      emoji: '🇬🇧',
      bannerGradient: [
        Color(0xFF012169),
        Color(0xFFC8102E),
        Color(0xFF0B1426),
      ],
      subtitle: 'Union Jack',
    ),
    CountryFlagTheme(
      code: 'FR',
      name: 'Fransa',
      emoji: '🇫🇷',
      bannerGradient: [
        Color(0xFF002395),
        Color(0xFF384358),
        Color(0xFFED2939),
      ],
      subtitle: 'Le Tricolore',
    ),
    CountryFlagTheme(
      code: 'IT',
      name: 'İtalya',
      emoji: '🇮🇹',
      bannerGradient: [
        Color(0xFF009246),
        Color(0xFF3B443F),
        Color(0xFFCE2B37),
      ],
      subtitle: 'Il Tricolore',
    ),
    CountryFlagTheme(
      code: 'ES',
      name: 'İspanya',
      emoji: '🇪🇸',
      bannerGradient: [
        Color(0xFFAA151B),
        Color(0xFFF1BF00),
        Color(0xFFAA151B),
      ],
      subtitle: 'La Rojigualda',
    ),
    CountryFlagTheme(
      code: 'JP',
      name: 'Japonya',
      emoji: '🇯🇵',
      bannerGradient: [
        Color(0xFFFFFFFF),
        Color(0xFFBC002D),
        Color(0xFF1A1A1A),
      ],
      subtitle: 'Hinomaru (Doğan Güneş)',
    ),
    CountryFlagTheme(
      code: 'KR',
      name: 'Güney Kore',
      emoji: '🇰🇷',
      bannerGradient: [
        Color(0xFF003478),
        Color(0xFFCD2E3A),
        Color(0xFF111111),
      ],
      subtitle: 'Taegeukgi',
    ),
    CountryFlagTheme(
      code: 'BR',
      name: 'Brezilya',
      emoji: '🇧🇷',
      bannerGradient: [
        Color(0xFF009C3B),
        Color(0xFFFFDF00),
        Color(0xFF002776),
      ],
      subtitle: 'Ordem e Progresso',
    ),
    CountryFlagTheme(
      code: 'CA',
      name: 'Kanada',
      emoji: '🇨🇦',
      bannerGradient: [
        Color(0xFFFF0000),
        Color(0xFF5E0000),
        Color(0xFF151515),
      ],
      subtitle: 'The Maple Leaf',
    ),
    CountryFlagTheme(
      code: 'NL',
      name: 'Hollanda',
      emoji: '🇳🇱',
      bannerGradient: [
        Color(0xFFAE1C28),
        Color(0xFF48586E),
        Color(0xFF21468B),
      ],
      subtitle: 'Rood-Wit-Blauw',
    ),
    CountryFlagTheme(
      code: 'SE',
      name: 'İsveç',
      emoji: '🇸🇪',
      bannerGradient: [
        Color(0xFF006AA7),
        Color(0xFF023859),
        Color(0xFFFECC00),
      ],
      subtitle: 'Sveriges Flagga',
    ),
    CountryFlagTheme(
      code: 'NO',
      name: 'Norveç',
      emoji: '🇳🇴',
      bannerGradient: [
        Color(0xFFBA0C2F),
        Color(0xFF00205B),
        Color(0xFF111827),
      ],
      subtitle: 'Norges Flagg',
    ),
    CountryFlagTheme(
      code: 'CH',
      name: 'İsviçre',
      emoji: '🇨🇭',
      bannerGradient: [
        Color(0xFFFF0000),
        Color(0xFF880000),
        Color(0xFF200000),
      ],
      subtitle: 'Schweizerfahne',
    ),
    CountryFlagTheme(
      code: 'GHOST',
      name: 'Hayalet Siber (Varsayılan)',
      emoji: '👻',
      bannerGradient: [
        Color(0xFF5A189A),
        Color(0xFF9D4EDD),
        Color(0xFF10002B),
      ],
      subtitle: 'Ghost Neon Cyberpunk',
    ),
  ];

  static CountryFlagTheme getByCode(String? code) {
    if (code == null || code.isEmpty) {
      return allFlags.last; // Default Ghost
    }
    return allFlags.firstWhere(
      (f) => f.code.toUpperCase() == code.toUpperCase(),
      orElse: () => allFlags.last,
    );
  }
}
