import 'market_item_model.dart';

/// Kullanıcı envanter modeli.
class UserInventoryModel {
  final String itemId;
  final DateTime purchasedAt;
  final bool equipped;
  final String userId;
  final MarketItemType? itemType;

  const UserInventoryModel({
    required this.itemId,
    required this.purchasedAt,
    this.equipped = false,
    required this.userId,
    this.itemType,
  });

  UserInventoryModel copyWith({
    String? itemId,
    DateTime? purchasedAt,
    bool? equipped,
    String? userId,
    MarketItemType? itemType,
  }) {
    return UserInventoryModel(
      itemId: itemId ?? this.itemId,
      purchasedAt: purchasedAt ?? this.purchasedAt,
      equipped: equipped ?? this.equipped,
      userId: userId ?? this.userId,
      itemType: itemType ?? this.itemType,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'itemId': itemId,
      'purchasedAt': purchasedAt.toIso8601String(),
      'equipped': equipped,
      'userId': userId,
      'itemType': itemType?.name,
    };
  }

  factory UserInventoryModel.fromJson(Map<String, dynamic> json) {
    return UserInventoryModel(
      itemId: json['itemId'] as String,
      purchasedAt: DateTime.parse(json['purchasedAt'] as String),
      equipped: json['equipped'] as bool? ?? false,
      userId: json['userId'] as String,
      itemType: json['itemType'] != null
          ? MarketItemType.values.firstWhere(
              (e) => e.name == json['itemType'],
              orElse: () => MarketItemType.profileBackground,
            )
          : null,
    );
  }
}
