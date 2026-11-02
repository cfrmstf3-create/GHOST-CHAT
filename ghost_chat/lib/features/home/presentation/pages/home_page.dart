import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/call_signaling_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'feed_view.dart';
import '../../../chat/presentation/pages/call_screen.dart';
import '../../../chat/presentation/pages/desktop_chat_view.dart';
import '../../../chat/presentation/pages/mobile_chat_view.dart';

import '../../../servers/presentation/pages/servers_view.dart';
import 'notifications_view.dart';
import 'profile_view.dart';
import 'settings_view.dart';
import '../../../admin/presentation/pages/admin_panel_view.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _selectedIndex = 0;
  StreamSubscription? _incomingCallSub;
  StreamSubscription? _signalingIncomingCallSub;
  String? _activeIncomingCallId;
  bool _isCallScreenPushed = false;

  @override
  void initState() {
    super.initState();
    _startIncomingCallListener();
    AppDataService.instance.addListener(_onAppDataChanged);
  }

  String? _listeningUid;

  void _onAppDataChanged() {
    // AppDataService çok sık bildirim yayınlar (her mesaj, durum vb.).
    // Dinleyiciyi yalnızca oturumdaki kullanıcı değiştiğinde yeniden kur;
    // aksi halde her bildirimde sökülüp kurulan dinleyici aramaları kaçırır.
    final uid = AppDataService.instance.currentUser.uid;
    if (uid == _listeningUid) return;
    _startIncomingCallListener();
  }

  void _startIncomingCallListener() {
    _incomingCallSub?.cancel();
    _signalingIncomingCallSub?.cancel();
    final user = AppDataService.instance.currentUser;
    _listeningUid = user.uid;
    if (user.uid.isEmpty) return;

    // Sinyal servisini başlat (LAN UDP + MQTT)
    CallSignalingService.instance.init(user.uid, username: user.username);

    void handleIncoming(Map<String, dynamic>? callData) {
      if (!mounted) return;
      if (callData == null) {
        return;
      }
      final status = callData['status'] as String?;
      final callId = callData['callId']?.toString() ?? callData['_docId']?.toString() ?? '';

      if (status != 'ringing') {
        return;
      }

      // Aynı arama için veya arama ekranı zaten açıkken ikinci kez ekran açma (WebRTC çökmesini önle)
      if (_isCallScreenPushed || (_activeIncomingCallId == callId && callId.isNotEmpty)) {
        return;
      }

      _isCallScreenPushed = true;
      _activeIncomingCallId = callId;
      final callerUid = callData['callerUid'] as String? ?? '';
      final callerName = callData['callerName'] as String? ?? 'Bilinmeyen Kullanıcı';
      final callerAvatar = callData['callerAvatar'] as String?;
      final callTypeStr = callData['callType'] as String? ?? 'voice';
      final callType = callTypeStr == 'video' ? CallType.video : CallType.voice;

      final callerUser = GhostUserModel(
        uid: callerUid,
        username: callerName.toLowerCase().replaceAll(' ', '_'),
        fullName: callerName,
        email: callData['callerEmail'] as String? ?? '$callerUid@ghostchat.im',
        profileImageUrl: callerAvatar,
        isOnline: true,
      );

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CallScreen(
            remoteUser: callerUser,
            callType: callType,
            isIncoming: true,
            callId: callId,
          ),
        ),
      ).then((_) {
        _isCallScreenPushed = false;
        _activeIncomingCallId = null;
      });
    }

    _incomingCallSub = FirestoreService.listenToIncomingCallsStream(user.uid).listen(handleIncoming);
    _signalingIncomingCallSub = CallSignalingService.instance.incomingCallsStream.listen(handleIncoming);
  }

  @override
  void dispose() {
    AppDataService.instance.removeListener(_onAppDataChanged);
    _incomingCallSub?.cancel();
    _signalingIncomingCallSub?.cancel();
    super.dispose();
  }

  void _navigateToIndex(int index) {
    if (index == 3) {
      AppDataService.instance.markAllNotificationsAsRead();
    }
    setState(() => _selectedIndex = index);
  }

  // Sekme sırası (indeksler başka kodlar tarafından kullanılabilir):
  // 0: Ana Akış, 1: Sohbetler, 2: Sunucular, 3: Bildirimler, 4: Profil, 5: Ayarlar
  static const List<_NavDestination> _primaryDestinations = [
    _NavDestination(
      index: 0,
      label: 'Akış',
      title: 'Ana Akış',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    _NavDestination(
      index: 1,
      label: 'Sohbet',
      title: 'Sohbetler',
      icon: Icons.chat_bubble_outline_rounded,
      activeIcon: Icons.chat_bubble_rounded,
    ),
    _NavDestination(
      index: 2,
      label: 'Sunucular',
      title: 'Sunucular',
      icon: Icons.dns_outlined,
      activeIcon: Icons.dns_rounded,
    ),
    _NavDestination(
      index: 3,
      label: 'Bildirim',
      title: 'Bildirimler',
      icon: Icons.notifications_none_rounded,
      activeIcon: Icons.notifications_rounded,
    ),
  ];

  static const _NavDestination _profileDestination = _NavDestination(
    index: 4,
    label: 'Profil',
    title: 'Profilim',
    icon: Icons.person_outline_rounded,
    activeIcon: Icons.person_rounded,
  );

  int _badgeFor(int index, AppDataService data, int unreadNotifs) {
    if (index == 1) return data.totalUnreadMessages;
    if (index == 3) return unreadNotifs;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final unreadNotifs = data.notifications.where((n) => !n.isRead).length;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 750;

            final List<Widget> pages = [
              FeedView(onOpenChat: () => _navigateToIndex(1)),
              isNarrow ? const MobileChatView() : DesktopChatView(narrowScreen: isNarrow),
              const ServersView(),
              const NotificationsView(),
              const ProfileView(),
              const SettingsView(),
            ];

            final currentPage = pages[_selectedIndex.clamp(0, pages.length - 1)];

            if (isNarrow) {
              return _buildMobileShell(data, unreadNotifs, currentPage);
            }

            return Scaffold(
              backgroundColor: AppColors.background,
              body: Row(
                children: [
                  _buildDesktopRail(data, unreadNotifs),
                  Container(width: 1, color: AppColors.border),
                  Expanded(child: currentPage),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // MOBİL KABUK
  // ------------------------------------------------------------------

  Widget _buildMobileShell(AppDataService data, int unreadNotifs, Widget currentPage) {
    final destinations = [..._primaryDestinations, _profileDestination];
    // Ayarlar (5) alt menüde yer almadığından, açıkken Profil sekmesi vurgulanır.
    final navIndex = _selectedIndex.clamp(0, destinations.length - 1);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 60,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    const GhostLogo(size: 32, showText: false, glow: false),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'GHOST CHAT',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          height: 1.2,
                        ),
                      ),
                    ),
                    GhostIconButton(
                      icon: Icons.admin_panel_settings_outlined,
                      tooltip: 'Yönetici Paneli',
                      onPressed: () => AdminPanelView.openWithAuth(context),
                    ),
                    const SizedBox(width: 4),
                    GhostIconButton(
                      icon: _selectedIndex == 5 ? Icons.settings_rounded : Icons.settings_outlined,
                      tooltip: 'Ayarlar',
                      active: _selectedIndex == 5,
                      onPressed: () => _navigateToIndex(5),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: currentPage,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border, width: 1)),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            indicatorColor: AppColors.accentSoft,
            elevation: 0,
            height: 68,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                height: 1.3,
                letterSpacing: 0.1,
              );
            }),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return IconThemeData(
                size: 24,
                color: selected ? AppColors.accent : AppColors.textSecondary,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: navIndex,
            onDestinationSelected: (i) => _navigateToIndex(destinations[i].index),
            destinations: [
              for (final d in destinations)
                NavigationDestination(
                  tooltip: d.title,
                  label: d.label,
                  icon: _withBadge(Icon(d.icon), _badgeFor(d.index, data, unreadNotifs)),
                  selectedIcon: _withBadge(Icon(d.activeIcon), _badgeFor(d.index, data, unreadNotifs)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _withBadge(Widget icon, int count) {
    if (count <= 0) return icon;
    return Badge(
      label: Text(count > 99 ? '99+' : '$count'),
      backgroundColor: AppColors.errorColor,
      textColor: Colors.white,
      child: icon,
    );
  }

  // ------------------------------------------------------------------
  // MASAÜSTÜ NAVİGASYON RAYI
  // ------------------------------------------------------------------

  Widget _buildDesktopRail(AppDataService data, int unreadNotifs) {
    final user = data.currentUser;
    return Container(
      width: 80,
      color: AppColors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 20),
            Tooltip(
              message: 'GHOST CHAT',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => _navigateToIndex(0),
                  child: const GhostLogo(size: 42, showText: false, glow: false),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: 36,
              height: 1,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(0.5),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (final d in _primaryDestinations)
                      _RailItem(
                        icon: d.icon,
                        activeIcon: d.activeIcon,
                        tooltip: d.title,
                        selected: _selectedIndex == d.index,
                        badgeCount: _badgeFor(d.index, data, unreadNotifs),
                        onTap: () => _navigateToIndex(d.index),
                      ),
                  ],
                ),
              ),
            ),
            _RailItem(
              icon: Icons.admin_panel_settings_outlined,
              activeIcon: Icons.admin_panel_settings_rounded,
              tooltip: 'Yönetici Paneli',
              selected: false,
              onTap: () => AdminPanelView.openWithAuth(context),
            ),
            const SizedBox(height: 4),
            _RailItem(
              icon: Icons.settings_outlined,
              activeIcon: Icons.settings_rounded,
              tooltip: 'Ayarlar',
              selected: _selectedIndex == 5,
              onTap: () => _navigateToIndex(5),
            ),
            const SizedBox(height: 12),
            Tooltip(
              message: user.fullName.isNotEmpty ? '${user.fullName} · Profilim' : 'Profilim',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => _navigateToIndex(4),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _selectedIndex == 4 ? AppColors.accent : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: ProfileAvatar(
                      imageUrl: user.profileImageUrl,
                      name: user.fullName,
                      size: 40,
                      isOnline: user.isOnline,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _NavDestination {
  final int index;
  final String label;
  final String title;
  final IconData icon;
  final IconData activeIcon;

  const _NavDestination({
    required this.index,
    required this.label,
    required this.title,
    required this.icon,
    required this.activeIcon,
  });
}

/// Navigasyon rayındaki tek bir ikon: aktif göstergesi, rozet ve ipucu içerir.
class _RailItem extends StatefulWidget {
  final IconData icon;
  final IconData activeIcon;
  final String tooltip;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _RailItem({
    required this.icon,
    required this.activeIcon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final bg = selected
        ? AppColors.accentSoft
        : (_hovered ? AppColors.surfaceHover.withOpacity(0.5) : Colors.transparent);
    final fg = selected ? AppColors.accent : (_hovered ? AppColors.textPrimary : AppColors.textSecondary);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: SizedBox(
        width: 76,
        height: 52,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            // Sol aktif göstergesi
            Positioned(
              left: 0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                width: 3,
                height: selected ? 28 : (_hovered ? 12 : 0),
                decoration: BoxDecoration(
                  color: selected ? AppColors.accent : AppColors.textSecondary.withOpacity(0.6),
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
                ),
              ),
            ),
            Tooltip(
              message: widget.tooltip,
              waitDuration: const Duration(milliseconds: 400),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: GestureDetector(
                  onTap: widget.onTap,
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Icon(selected ? widget.activeIcon : widget.icon, color: fg, size: 24),
                        if (widget.badgeCount > 0)
                          Positioned(
                            top: 6,
                            right: 4,
                            child: GhostBadge(count: widget.badgeCount),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
