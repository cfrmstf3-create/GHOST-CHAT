/// Market ürün tipi enum.
enum MarketItemType {
  profileBackground,
  profileEffect,
  countryFlag,
  avatarFrame,
  statusEffect,
}

/// Market ürün nadirliği enum.
enum MarketItemRarity {
  free,
  common,
  rare,
  epic,
  legendary;

  /// Nadirliklere göre varsayılan fiyat (TRY).
  double get defaultPrice {
    switch (this) {
      case MarketItemRarity.free:
        return 0;
      case MarketItemRarity.common:
        return 10;
      case MarketItemRarity.rare:
        return 25;
      case MarketItemRarity.epic:
        return 50;
      case MarketItemRarity.legendary:
        return 100;
    }
  }
}

/// Market ürün modeli.
class MarketItemModel {
  final String id;
  final String name;
  final String description;
  final MarketItemType type;
  final MarketItemRarity rarity;
  final double price;
  final String currency;
  final String assetPath;
  final String? previewUrl;
  final bool isAnimated;
  final bool isFree;
  final List<String> tags;
  final DateTime? expiresAt;

  const MarketItemModel({
    required this.id,
    required this.name,
    required this.description,
    required this.type,
    required this.rarity,
    required this.price,
    this.currency = 'TRY',
    required this.assetPath,
    this.previewUrl,
    this.isAnimated = false,
    this.isFree = false,
    this.tags = const [],
    this.expiresAt,
  });

  MarketItemModel copyWith({
    String? id,
    String? name,
    String? description,
    MarketItemType? type,
    MarketItemRarity? rarity,
    double? price,
    String? currency,
    String? assetPath,
    String? previewUrl,
    bool? isAnimated,
    bool? isFree,
    List<String>? tags,
    DateTime? expiresAt,
  }) {
    return MarketItemModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      type: type ?? this.type,
      rarity: rarity ?? this.rarity,
      price: price ?? this.price,
      currency: currency ?? this.currency,
      assetPath: assetPath ?? this.assetPath,
      previewUrl: previewUrl ?? this.previewUrl,
      isAnimated: isAnimated ?? this.isAnimated,
      isFree: isFree ?? this.isFree,
      tags: tags ?? this.tags,
      expiresAt: expiresAt ?? this.expiresAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'type': type.name,
      'rarity': rarity.name,
      'price': price,
      'currency': currency,
      'assetPath': assetPath,
      'previewUrl': previewUrl,
      'isAnimated': isAnimated,
      'isFree': isFree,
      'tags': tags,
      'expiresAt': expiresAt?.toIso8601String(),
    };
  }

  factory MarketItemModel.fromJson(Map<String, dynamic> json) {
    return MarketItemModel(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      type: MarketItemType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => MarketItemType.profileBackground,
      ),
      rarity: MarketItemRarity.values.firstWhere(
        (e) => e.name == json['rarity'],
        orElse: () => MarketItemRarity.common,
      ),
      price: (json['price'] as num?)?.toDouble() ?? 0,
      currency: json['currency'] as String? ?? 'TRY',
      assetPath: json['assetPath'] as String,
      previewUrl: json['previewUrl'] as String?,
      isAnimated: json['isAnimated'] as bool? ?? false,
      isFree: json['isFree'] as bool? ?? false,
      tags: (json['tags'] as List<dynamic>?)?.cast<String>() ?? [],
      expiresAt: json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'] as String)
          : null,
    );
  }
}
