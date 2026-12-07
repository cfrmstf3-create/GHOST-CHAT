import '../models/market_item_model.dart';

/// Profil efekt statik veri sınıfı (Lottie animasyonları).
class EffectData {
  static List<MarketItemModel> getAllEffects() {
    return [
      // Common (10₺)
      MarketItemModel(
        id: 'effect_001',
        name: 'Parıltı',
        description: 'Hafif parıltı efekti',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.common,
        price: 10,
        assetPath: 'assets/lottie/effects/effect_001.json',
        isAnimated: true,
        tags: ['parıltı', 'sparkle', 'minimal'],
      ),
      MarketItemModel(
        id: 'effect_002',
        name: 'Yıldızlar',
        description: 'Dönen küçük yıldızlar',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.common,
        price: 10,
        assetPath: 'assets/lottie/effects/effect_002.json',
        isAnimated: true,
        tags: ['yıldız', 'minimal'],
      ),

      // Rare (25₺)
      MarketItemModel(
        id: 'effect_003',
        name: 'Ateş Halkası',
        description: 'Dönen ateş halkası efekti',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.rare,
        price: 25,
        assetPath: 'assets/lottie/effects/effect_003.json',
        isAnimated: true,
        tags: ['ateş', 'halka', 'güç'],
      ),
      MarketItemModel(
        id: 'effect_004',
        name: 'Kar Taneleri',
        description: 'Yavaşça düşen kar taneleri',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.rare,
        price: 25,
        assetPath: 'assets/lottie/effects/effect_004.json',
        isAnimated: true,
        tags: ['kar', 'kış', 'beyaz'],
      ),
      MarketItemModel(
        id: 'effect_005',
        name: 'Kalp Yağmuru',
        description: 'Düşen kalp sembolleri',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.rare,
        price: 25,
        assetPath: 'assets/lottie/effects/effect_005.json',
        isAnimated: true,
        tags: ['kalp', 'aşk', 'sevgi'],
      ),

      // Epic (50₺)
      MarketItemModel(
        id: 'effect_006',
        name: 'Neon Halo',
        description: 'Parlayan neon halo efekti',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.epic,
        price: 50,
        assetPath: 'assets/lottie/effects/effect_006.json',
        isAnimated: true,
        tags: ['neon', 'halo', 'parlak'],
      ),
      MarketItemModel(
        id: 'effect_007',
        name: 'Elektrik Şarjı',
        description: 'Elektrik yüklü enerji alanı',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.epic,
        price: 50,
        assetPath: 'assets/lottie/effects/effect_007.json',
        isAnimated: true,
        tags: ['elektrik', 'enerji', 'güç'],
      ),
      MarketItemModel(
        id: 'effect_008',
        name: 'Konfeti Patlaması',
        description: 'Renkli konfeti patlaması',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.epic,
        price: 50,
        assetPath: 'assets/lottie/effects/effect_008.json',
        isAnimated: true,
        tags: ['konfeti', 'kutlama', 'parti'],
      ),

      // Legendary (100₺)
      MarketItemModel(
        id: 'effect_009',
        name: 'Aurora',
        description: 'Kuzey ışıkları aurora efekti',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.legendary,
        price: 100,
        assetPath: 'assets/lottie/effects/effect_009.json',
        isAnimated: true,
        tags: ['aurora', 'kuzey ışıkları', 'gizemli'],
      ),
      MarketItemModel(
        id: 'effect_010',
        name: 'Ejderha Alevi',
        description: 'Mitolojik ejderha alevi',
        type: MarketItemType.profileEffect,
        rarity: MarketItemRarity.legendary,
        price: 100,
        assetPath: 'assets/lottie/effects/effect_010.json',
        isAnimated: true,
        tags: ['ejderha', 'alev', 'mitoloji'],
      ),
    ];
  }
}
