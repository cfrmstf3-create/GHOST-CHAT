import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/models/market_item_model.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/market_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../widgets/item_preview_dialog.dart';
import '../widgets/market_item_card.dart';

/// Envanter sayfası - kullanıcının sahip olduğu ürünleri gösterir.
class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key});

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadInventory();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadInventory() async {
    // Önce statik ürünleri yükle
    await MarketService.instance.loadMarketItems();
    // AppDataService üzerinden uid al — platform bağımsız
    final uid = AppDataService.instance.currentUser.uid;
    if (uid.isNotEmpty) {
      await MarketService.instance.loadUserInventory(uid);
    }
    if (mounted) setState(() {});
  }

  List<MarketItemModel> _getFilteredOwnedItems() {
    final marketService = MarketService.instance;
    final ownedItems = marketService.getUserOwnedItems();

    // Tab filtreleme
    switch (_tabController.index) {
      case 1:
        return ownedItems
            .where((item) => item.type == MarketItemType.profileBackground)
            .toList();
      case 2:
        return ownedItems
            .where((item) => item.type == MarketItemType.profileEffect)
            .toList();
      case 3:
        return ownedItems
            .where((item) => item.type == MarketItemType.countryFlag)
            .toList();
      case 0:
      default:
        return ownedItems;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Envanterim'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: TabBar(
            controller: _tabController,
            labelColor: AppColors.accent,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.accent,
            onTap: (_) => setState(() {}),
            tabs: const [
              Tab(text: 'Tümü'),
              Tab(text: 'Arka Planlar'),
              Tab(text: 'Efektler'),
              Tab(text: 'Bayraklar'),
            ],
          ),
        ),
      ),
      body: AnimatedBuilder(
        animation: MarketService.instance,
        builder: (context, _) {
          final items = _getFilteredOwnedItems();

          if (items.isEmpty) {
            return const GhostEmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Envanter boş',
              message: 'Henüz hiç ürün satın almadınız. Market\'e göz atın!',
            );
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final crossAxisCount = constraints.maxWidth > 720
                  ? 3
                  : constraints.maxWidth > 480
                      ? 2
                      : 2;

              return GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  childAspectRatio: 0.75,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final isEquipped = MarketService.instance.isEquipped(item.id);

                  return Stack(
                    children: [
                      MarketItemCard(
                        item: item,
                        isOwned: true,
                        onTap: () => _showItemPreview(item),
                      ),
                      if (isEquipped)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.successColor,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                            child: const Text(
                              'AKTİF',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  void _showItemPreview(MarketItemModel item) {
    showDialog(
      context: context,
      builder: (context) => ItemPreviewDialog(
        item: item,
        isOwned: true,
      ),
    );
  }
}
