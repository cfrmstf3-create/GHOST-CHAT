import 'market_item_model.dart';

/// Market kategori modeli.
class MarketCategoryModel {
  final String id;
  final String name;
  final String icon;
  final MarketItemType itemType;

  const MarketCategoryModel({
    required this.id,
    required this.name,
    required this.icon,
    required this.itemType,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'icon': icon,
      'itemType': itemType.name,
    };
  }

  factory MarketCategoryModel.fromJson(Map<String, dynamic> json) {
    return MarketCategoryModel(
      id: json['id'] as String,
      name: json['name'] as String,
      icon: json['icon'] as String,
      itemType: MarketItemType.values.firstWhere(
        (e) => e.name == json['itemType'],
        orElse: () => MarketItemType.profileBackground,
      ),
    );
  }
}
