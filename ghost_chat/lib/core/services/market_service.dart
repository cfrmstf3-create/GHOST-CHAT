import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../data/background_data.dart';
import '../data/country_flags_data.dart';
import '../data/effect_data.dart';
import '../models/market_item_model.dart';
import '../models/user_inventory_model.dart';
import '../security/auth_token_manager.dart';
import 'firestore_rest.dart';
import 'firestore_service.dart';
import 'mssql_api_service.dart';
import 'payment_service.dart';

/// Market servisi - market ürünleri ve kullanıcı envanterini yönetir.
class MarketService extends ChangeNotifier {
  static final MarketService instance = MarketService._();
  MarketService._();

  // Lazy: Firebase başlatılana kadar erişilmez
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  bool get _useRest =>
      MssqlApiService.isEnabled ||
      !FirestoreService.isAvailable ||
      (!kIsWeb && (Platform.isWindows || Platform.isLinux));
  bool get _canRest =>
      (FirestoreService.restUid ?? AuthTokenManager.instance.uid ?? '')
          .isNotEmpty;

  List<MarketItemModel> _allItems = [];
  Map<String, UserInventoryModel> _userInventory = {};
  final Set<String> _pendingPurchases = {};
  bool _isLoading = false;
  String? _error;

  @visibleForTesting
  Future<void> Function(
          String userId, String itemId, Map<String, dynamic> payload)?
      freeInventoryWriterOverrideForTesting;

  @visibleForTesting
  Future<Map<String, dynamic>?> Function(String userId, String itemId)?
      inventoryDocFetcherOverrideForTesting;

  @visibleForTesting
  void setItemsForTesting(List<MarketItemModel> items) {
    _allItems = List<MarketItemModel>.from(items);
  }

  @visibleForTesting
  void resetForTesting() {
    _allItems = [];
    _userInventory = {};
    _pendingPurchases.clear();
    _isLoading = false;
    _error = null;
    freeInventoryWriterOverrideForTesting = null;
    inventoryDocFetcherOverrideForTesting = null;
  }

  /// Ücretsiz envanter dokümanı için `firestore.rules` ile uyumlu yazma yükü.
  @visibleForTesting
  static Map<String, dynamic> buildFreeInventoryPayload(
    String userId,
    MarketItemModel item,
    DateTime purchasedAt,
  ) {
    return <String, dynamic>{
      'itemId': item.id,
      'userId': userId,
      'purchasedAt': purchasedAt.toIso8601String(),
      'equipped': false,
      'itemType': item.type.name,
      'isFree': true,
      'price': 0,
    };
  }

  List<MarketItemModel> get allItems => List.unmodifiable(_allItems);
  List<UserInventoryModel> get userInventory => _userInventory.values.toList();
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// Tüm market ürünlerini yükler (statik veri + Firestore).
  Future<void> loadMarketItems() async {
    // Çift yüklemeyi önle — ama hata varsa tekrar dene
    if (_allItems.isNotEmpty && _error == null) return;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      // Statik verilerden ürünleri yükle
      final items = <MarketItemModel>[
        ...BackgroundData.getAllBackgrounds(),
        ...EffectData.getAllEffects(),
        ...CountryFlagsData.getAllFlags(),
      ];

      // Firestore'dan ek ürünler yüklenebilir (opsiyonel)
      try {
        if (_useRest) {
          if (_canRest) {
            final docs = await FirestoreRest.query('marketplace');
            for (final doc in docs) {
              try {
                final mapped = Map<String, dynamic>.from(doc);
                mapped['id'] ??= mapped['_docId'];
                items.add(MarketItemModel.fromJson(mapped));
              } catch (e) {
                debugPrint('Market ürünü ayrıştırma hatası: $e');
              }
            }
          }
        } else {
          final snapshot = await _firestore.collection('marketplace').get();
          for (final doc in snapshot.docs) {
            try {
              items.add(MarketItemModel.fromJson(doc.data()));
            } catch (e) {
              debugPrint('Market ürünü ayrıştırma hatası: $e');
            }
          }
        }
      } catch (e) {
        debugPrint('Firestore market yükleme hatası (devam ediliyor): $e');
      }

      _allItems = items;
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      debugPrint('Market yükleme hatası: $e');
    }
  }

  /// Kullanıcı envanterini yükler.
  Future<void> loadUserInventory(String userId) async {
    if (userId.isEmpty) return;
    try {
      if (_useRest) {
        if (_canRest) {
          final docs =
              await FirestoreRest.queryUnder('users/$userId', 'inventory');
          final loaded = <String, UserInventoryModel>{};
          for (final doc in docs) {
            final itemId = '${doc['itemId'] ?? doc['_docId'] ?? ''}';
            if (itemId.isEmpty) continue;
            loaded[itemId] = UserInventoryModel.fromJson(doc);
          }
          _userInventory = loaded;
        }
      } else {
        final snapshot = await _firestore
            .collection('users')
            .doc(userId)
            .collection('inventory')
            .get();

        _userInventory = {
          for (final doc in snapshot.docs)
            doc.id: UserInventoryModel.fromJson(doc.data())
        };
      }

      // Ücretsiz ürünleri otomatik ekle (bayraklar)
      await _autoGrantFreeItems(userId);

      notifyListeners();
    } catch (e) {
      debugPrint('Envanter yükleme hatası: $e');
    }
  }

  /// Ücretsiz ürünleri otomatik olarak kullanıcı envanterine ekler.
  Future<void> _autoGrantFreeItems(String userId) async {
    try {
      final freeItems = _allItems.where((item) => item.isFree).toList();
      for (final item in freeItems) {
        if (!_userInventory.containsKey(item.id)) {
          await purchaseFreeItem(userId, item);
        }
      }
    } catch (e) {
      debugPrint('Ücretsiz ürün otomatik ekleme hatası: $e');
    }
  }

  /// Ürüne sahip mi?
  bool isOwned(String userId, String itemId) {
    return _userInventory.containsKey(itemId);
  }

  /// Ürün kuşanılmış mı?
  bool isEquipped(String itemId) {
    return _userInventory[itemId]?.equipped ?? false;
  }

  /// Ücretsiz ürünü envantere ekle.
  Future<void> purchaseFreeItem(String userId, MarketItemModel item) async {
    assert(item.isFree, 'purchaseFreeItem yalnızca ücretsiz ürünler içindir');
    if (!item.isFree || item.price != 0) {
      throw ArgumentError(
          'Ücretsiz olmayan ürün doğrudan envantere eklenemez: ${item.id}');
    }
    try {
      final now = DateTime.now();
      final inventoryItem = UserInventoryModel(
        itemId: item.id,
        userId: userId,
        purchasedAt: now,
        equipped: false,
        itemType: item.type,
      );

      // Offline mode: sadece local state'e ekle
      _userInventory[item.id] = inventoryItem;
      notifyListeners();

      final payload = buildFreeInventoryPayload(userId, item, now);

      // Firebase'e de kaydet (offline ise sessizce fail eder)
      try {
        final writer = freeInventoryWriterOverrideForTesting;
        if (writer != null) {
          await writer(userId, item.id, payload);
        } else if (_useRest) {
          if (_canRest) {
            await FirestoreRest.setDoc(
              'users/$userId/inventory',
              item.id,
              payload,
            );
          }
        } else {
          await _firestore
              .collection('users')
              .doc(userId)
              .collection('inventory')
              .doc(item.id)
              .set(payload);
        }
      } catch (e) {
        debugPrint('Firebase offline, local olarak kaydedildi: $e');
        // Hata fırlatma, offline mode normal
      }
    } catch (e) {
      debugPrint('Ücretsiz ürün ekleme hatası: $e');
      rethrow;
    }
  }

  /// Ücretli ürünü satın al.
  Future<bool> purchasePaidItem({
    required String userId,
    required MarketItemModel item,
    required String userEmail,
    required String userName,
  }) async {
    try {
      // Ödeme servisini çağır
      final success = await PaymentService.purchaseMarketItem(
        userId: userId,
        userEmail: userEmail,
        userName: userName,
        itemId: item.id,
        itemName: item.name,
        price: item.price,
      );

      if (success) {
        // Ödeme alındı ama envantere henüz ekleme; doğrulama bekliyor
        _pendingPurchases.add(item.id);
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Ücretli ürün satın alma hatası: $e');
      rethrow;
    }
  }

  /// Ödeme doğrulandıktan sonra sunucunun (`iyzicoWebhook` Admin SDK)
  /// `users/{userId}/inventory/{itemId}` altına yazdığı kaydı sorgular ve
  /// yerel envanteri senkronize eder. İstemci ücretli ürün için `.set()` yapmaz.
  Future<void> verifyAndGrantItem(String itemId, String userId) async {
    try {
      Map<String, dynamic>? data;
      final fetcher = inventoryDocFetcherOverrideForTesting;
      if (fetcher != null) {
        data = await fetcher(userId, itemId);
      } else if (_useRest) {
        if (_canRest) {
          data = await FirestoreRest.getDoc('users/$userId/inventory', itemId);
        }
      } else {
        final snap = await _firestore
            .collection('users')
            .doc(userId)
            .collection('inventory')
            .doc(itemId)
            .get();
        if (snap.exists) {
          data = snap.data();
        }
      }

      if (data == null) {
        throw StateError(
            'Ödeme henüz sunucu tarafından doğrulanmadı: $itemId');
      }

      DateTime purchasedAt = DateTime.now();
      final rawTs = data['purchasedAt'];
      if (rawTs is Timestamp) {
        purchasedAt = rawTs.toDate();
      } else if (rawTs is DateTime) {
        purchasedAt = rawTs;
      } else if (rawTs is String) {
        purchasedAt = DateTime.tryParse(rawTs) ?? purchasedAt;
      }

      MarketItemType? resolvedType;
      final rawType = data['itemType'];
      if (rawType is String && rawType.isNotEmpty) {
        for (final t in MarketItemType.values) {
          if (t.name == rawType) {
            resolvedType = t;
            break;
          }
        }
      }
      resolvedType ??= _allItems
          .cast<MarketItemModel?>()
          .firstWhere((i) => i?.id == itemId, orElse: () => null)
          ?.type;

      final inventoryItem = UserInventoryModel(
        itemId: (data['itemId'] as String?) ?? itemId,
        userId: (data['userId'] as String?) ?? userId,
        purchasedAt: purchasedAt,
        equipped: data['equipped'] == true,
        itemType: resolvedType,
      );

      _userInventory[itemId] = inventoryItem;
      _pendingPurchases.remove(itemId);
      notifyListeners();
    } catch (e) {
      debugPrint('Ürün doğrulama/grant hatası: $e');
      rethrow;
    }
  }

  /// Ürünü kuşan.
  Future<void> equipItem(
      String userId, String itemId, MarketItemType type) async {
    try {
      // Aynı tipteki diğer ürünleri çıkar
      for (final entry in _userInventory.entries) {
        if (entry.value.itemType == type && entry.value.equipped) {
          if (_useRest) {
            if (_canRest) {
              await FirestoreRest.setDoc(
                'users/$userId/inventory',
                entry.key,
                {'equipped': false},
                merge: true,
              );
            }
          } else {
            await _firestore
                .collection('users')
                .doc(userId)
                .collection('inventory')
                .doc(entry.key)
                .update({'equipped': false});
          }

          _userInventory[entry.key] = entry.value.copyWith(equipped: false);
        }
      }

      // Yeni ürünü kuşan
      if (_useRest) {
        if (_canRest) {
          await FirestoreRest.setDoc(
            'users/$userId/inventory',
            itemId,
            {'equipped': true},
            merge: true,
          );
        }
      } else {
        await _firestore
            .collection('users')
            .doc(userId)
            .collection('inventory')
            .doc(itemId)
            .update({'equipped': true});
      }

      if (_userInventory.containsKey(itemId)) {
        _userInventory[itemId] =
            _userInventory[itemId]!.copyWith(equipped: true);
      }

      notifyListeners();
    } catch (e) {
      debugPrint('Ürün kuşanma hatası: $e');
      rethrow;
    }
  }

  /// Ürünü çıkar.
  Future<void> unequipItem(String userId, String itemId) async {
    try {
      if (_useRest) {
        if (_canRest) {
          await FirestoreRest.setDoc(
            'users/$userId/inventory',
            itemId,
            {'equipped': false},
            merge: true,
          );
        }
      } else {
        await _firestore
            .collection('users')
            .doc(userId)
            .collection('inventory')
            .doc(itemId)
            .update({'equipped': false});
      }

      if (_userInventory.containsKey(itemId)) {
        _userInventory[itemId] =
            _userInventory[itemId]!.copyWith(equipped: false);
      }

      notifyListeners();
    } catch (e) {
      debugPrint('Ürün çıkarma hatası: $e');
      rethrow;
    }
  }

  /// Belirli bir tipte kuşanılmış ürünü döndür.
  MarketItemModel? getEquippedItem(String userId, MarketItemType type) {
    for (final entry in _userInventory.entries) {
      if (entry.value.equipped && entry.value.itemType == type) {
        try {
          return _allItems.firstWhere((item) => item.id == entry.key);
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  /// Tipe göre ürünleri filtrele.
  List<MarketItemModel> getItemsByType(MarketItemType? type) {
    if (type == null) return _allItems;
    return _allItems.where((item) => item.type == type).toList();
  }

  /// Kullanıcının sahip olduğu ürünleri döndür.
  List<MarketItemModel> getUserOwnedItems() {
    return _allItems
        .where((item) => _userInventory.containsKey(item.id))
        .toList();
  }
}
