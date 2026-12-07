import '../models/market_item_model.dart';

/// Ülke bayrakları statik veri sınıfı.
///
/// **Bayraklar Ne İşe Yarar?**
/// - Kullanıcılar profillerinde hangi ülkeden olduklarını gösterebilir
/// - Profil sayfasında kullanıcı adının yanında küçük bayrak ikonu görünür
/// - Chat listesinde, mesaj listesinde veya profil resmi yanında gösterilebilir
/// - Ülke rozetleri kullanıcıların kimliklerini ifade etmelerini sağlar
///
/// **Nasıl Kullanılır?**
/// 1. Market'ten istediğin ülkenin bayrağını satın al (bedava)
/// 2. Satın aldığın bayrağı "Kullan" butonu ile aktif et
/// 3. Profilinde ve sohbetlerde bayrağın görünür
///
/// NOT: İsrail bayrağı ('il') dahil edilmemiştir.
class CountryFlagsData {
  static List<MarketItemModel> getAllFlags() {
    const flags = [
      {'code': 'tr', 'name': 'Türkiye', 'emoji': '🇹🇷'},
      {'code': 'us', 'name': 'Amerika Birleşik Devletleri', 'emoji': '🇺🇸'},
      {'code': 'gb', 'name': 'Birleşik Krallık', 'emoji': '🇬🇧'},
      {'code': 'de', 'name': 'Almanya', 'emoji': '🇩🇪'},
      {'code': 'fr', 'name': 'Fransa', 'emoji': '🇫🇷'},
      {'code': 'jp', 'name': 'Japonya', 'emoji': '🇯🇵'},
      {'code': 'kr', 'name': 'Güney Kore', 'emoji': '🇰🇷'},
      {'code': 'cn', 'name': 'Çin', 'emoji': '🇨🇳'},
      {'code': 'ru', 'name': 'Rusya', 'emoji': '🇷🇺'},
      {'code': 'sa', 'name': 'Suudi Arabistan', 'emoji': '🇸🇦'},
      {'code': 'ae', 'name': 'Birleşik Arap Emirlikleri', 'emoji': '🇦🇪'},
      {'code': 'eg', 'name': 'Mısır', 'emoji': '🇪🇬'},
      {'code': 'br', 'name': 'Brezilya', 'emoji': '🇧🇷'},
      {'code': 'ca', 'name': 'Kanada', 'emoji': '🇨🇦'},
      {'code': 'au', 'name': 'Avustralya', 'emoji': '🇦🇺'},
      {'code': 'mx', 'name': 'Meksika', 'emoji': '🇲🇽'},
      {'code': 'in', 'name': 'Hindistan', 'emoji': '🇮🇳'},
      {'code': 'pk', 'name': 'Pakistan', 'emoji': '🇵🇰'},
      {'code': 'id', 'name': 'Endonezya', 'emoji': '🇮🇩'},
      {'code': 'ng', 'name': 'Nijerya', 'emoji': '🇳🇬'},
      {'code': 'za', 'name': 'Güney Afrika', 'emoji': '🇿🇦'},
      {'code': 'ar', 'name': 'Arjantin', 'emoji': '🇦🇷'},
      {'code': 'it', 'name': 'İtalya', 'emoji': '🇮🇹'},
      {'code': 'es', 'name': 'İspanya', 'emoji': '🇪🇸'},
      {'code': 'pt', 'name': 'Portekiz', 'emoji': '🇵🇹'},
      {'code': 'nl', 'name': 'Hollanda', 'emoji': '🇳🇱'},
      {'code': 'be', 'name': 'Belçika', 'emoji': '🇧🇪'},
      {'code': 'se', 'name': 'İsveç', 'emoji': '🇸🇪'},
      {'code': 'no', 'name': 'Norveç', 'emoji': '🇳🇴'},
      {'code': 'dk', 'name': 'Danimarka', 'emoji': '🇩🇰'},
      {'code': 'fi', 'name': 'Finlandiya', 'emoji': '🇫🇮'},
      {'code': 'ch', 'name': 'İsviçre', 'emoji': '🇨🇭'},
      {'code': 'at', 'name': 'Avusturya', 'emoji': '🇦🇹'},
      {'code': 'pl', 'name': 'Polonya', 'emoji': '🇵🇱'},
      {'code': 'cz', 'name': 'Çek Cumhuriyeti', 'emoji': '🇨🇿'},
      {'code': 'hu', 'name': 'Macaristan', 'emoji': '🇭🇺'},
      {'code': 'ro', 'name': 'Romanya', 'emoji': '🇷🇴'},
      {'code': 'ua', 'name': 'Ukrayna', 'emoji': '🇺🇦'},
      {'code': 'gr', 'name': 'Yunanistan', 'emoji': '🇬🇷'},
      {'code': 'az', 'name': 'Azerbaycan', 'emoji': '🇦🇿'},
      {'code': 'kz', 'name': 'Kazakistan', 'emoji': '🇰🇿'},
      {'code': 'uz', 'name': 'Özbekistan', 'emoji': '🇺🇿'},
      {'code': 'th', 'name': 'Tayland', 'emoji': '🇹🇭'},
      {'code': 'vn', 'name': 'Vietnam', 'emoji': '🇻🇳'},
      {'code': 'my', 'name': 'Malezya', 'emoji': '🇲🇾'},
      {'code': 'ph', 'name': 'Filipinler', 'emoji': '🇵🇭'},
      {'code': 'bd', 'name': 'Bangladeş', 'emoji': '🇧🇩'},
      {'code': 'ir', 'name': 'İran', 'emoji': '🇮🇷'},
      {'code': 'iq', 'name': 'Irak', 'emoji': '🇮🇶'},
      {'code': 'sy', 'name': 'Suriye', 'emoji': '🇸🇾'},
      {'code': 'lb', 'name': 'Lübnan', 'emoji': '🇱🇧'},
      {'code': 'jo', 'name': 'Ürdün', 'emoji': '🇯🇴'},
      {'code': 'kw', 'name': 'Kuveyt', 'emoji': '🇰🇼'},
      {'code': 'qa', 'name': 'Katar', 'emoji': '🇶🇦'},
      {'code': 'om', 'name': 'Umman', 'emoji': '🇴🇲'},
      {'code': 'ye', 'name': 'Yemen', 'emoji': '🇾🇪'},
    ];

    return flags.map((flag) {
      return MarketItemModel(
        id: 'flag_${flag['code']}',
        name: flag['name']!,
        description: '${flag['name']} bayrağı',
        type: MarketItemType.countryFlag,
        rarity: MarketItemRarity.free,
        price: 0,
        assetPath: flag['code']!,
        isFree: true,
        tags: ['bayrak', 'bedava', flag['code']!],
      );
    }).toList();
  }
}
