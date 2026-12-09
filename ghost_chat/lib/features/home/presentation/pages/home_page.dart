import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/call_signaling_service.dart';
import '../../../../core/services/update_check_service.dart';
import '../../../../core/widgets/floating_call_pip.dart';
import '../../../../core/widgets/game_overlay_hud.dart';
import '../../../../core/widgets/ghost_logo.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../../core/widgets/ui/ghost_store_dialog.dart';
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

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  StreamSubscription? _incomingCallSub;
  StreamSubscription? _signalingIncomingCallSub;
  String? _activeIncomingCallId;
  bool _isCallScreenPushed = false;
  bool _isAdminClaim = false;
  int _openAdminReports = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startIncomingCallListener();
    _refreshAdminAccess();
    _checkForAppUpdate();
    AppDataService.instance.addListener(_onAppDataChanged);
  }

  Future<void> _checkForAppUpdate() async {
    final update = await UpdateCheckService.instance.checkForUpdate();
    if (update == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          'Ghost Chat v${update.version} hazır${update.notes.isNotEmpty ? ' — ${update.notes}' : ''}',
        ),
        action: SnackBarAction(
          label: 'Güncelle',
          onPressed: () {
            final uri = Uri.tryParse(update.downloadUrl);
            if (uri != null) {
              launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppDataService.instance.setAppForeground(true);
      AppDataService.instance.syncNow();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      AppDataService.instance.setAppForeground(false);
    }
  }

  String? _listeningUid;

  void _onAppDataChanged() {
    final uid = AppDataService.instance.currentUser.uid;
    if (uid == _listeningUid) return;
    _startIncomingCallListener();
    _refreshAdminAccess();
  }

  Future<void> _refreshAdminAccess() async {
    final authorized = await AdminPanelView.isCurrentUserAdmin();
    if (!mounted) return;
    int openReports = 0;
    if (authorized) {
      try {
        final list = await FirestoreService.fetchReports(limit: 40);
        openReports =
            list.where((r) => (r['status'] ?? 'open') == 'open').length;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _isAdminClaim = authorized;
      _openAdminReports = openReports;
    });
  }

  bool _canSeeAdminButton() => _isAdminClaim;

  void _openMarket() {
    showGhostStoreComingSoonDialog(context);
  }

  Future<void> _openAdminConsole() async {
    await AdminPanelView.openWithAuth(context);
    if (mounted) _refreshAdminAccess();
  }

  void _startIncomingCallListener() {
    _incomingCallSub?.cancel();
    _signalingIncomingCallSub?.cancel();
    final user = AppDataService.instance.currentUser;
    _listeningUid = user.uid;
    if (user.uid.isEmpty) return;

    CallSignalingService.instance.init(user.uid, username: user.username);

    void handleIncoming(Map<String, dynamic>? callData) {
      if (!mounted || callData == null) return;
      final status = callData['status'] as String?;
      final callId = callData['callId']?.toString() ??
          callData['_docId']?.toString() ??
          '';

      if (status != 'ringing') return;

      if (_isCallScreenPushed ||
          (_activeIncomingCallId == callId && callId.isNotEmpty)) {
        return;
      }

      _isCallScreenPushed = true;
      _activeIncomingCallId = callId;
      final callerUid = callData['callerUid'] as String? ?? '';
      final callerName =
          callData['callerName'] as String? ?? 'Bilinmeyen Kullanıcı';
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

      Navigator.of(context)
          .push(
        MaterialPageRoute(
          builder: (_) => CallScreen(
            remoteUser: callerUser,
            callType: callType,
            isIncoming: true,
            callId: callId,
          ),
        ),
      )
          .then((_) {
        _isCallScreenPushed = false;
        _activeIncomingCallId = null;
      });
    }

    _incomingCallSub = FirestoreService.listenToIncomingCallsStream(user.uid)
        .listen(handleIncoming);
    _signalingIncomingCallSub = CallSignalingService
        .instance.incomingCallsStream
        .listen(handleIncoming);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppDataService.instance.removeListener(_onAppDataChanged);
    _incomingCallSub?.cancel();
    _signalingIncomingCallSub?.cancel();
    super.dispose();
  }

  void _navigateToIndex(int index) {
    if (index == 3) {
      AppDataService.instance.markAllNotificationsAsRead();
    }
    if (mounted) setState(() => _selectedIndex = index);
  }

  List<_NavDestination> get _primaryDestinations {
    final l10n = AppL10n.instance;
    return [
      _NavDestination(
        index: 0,
        label: l10n.tr('Akış', 'Feed'),
        title: l10n.tr('Ana Akış', 'Home Feed'),
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
      ),
      _NavDestination(
        index: 1,
        label: l10n.tr('Sohbet', 'Chats'),
        title: l10n.tr('Sohbetler', 'Messages'),
        icon: Icons.chat_bubble_outline_rounded,
        activeIcon: Icons.chat_bubble_rounded,
      ),
      _NavDestination(
        index: 2,
        label: l10n.tr('Sunucular', 'Servers'),
        title: l10n.tr('Sunucular', 'Servers'),
        icon: Icons.dns_outlined,
        activeIcon: Icons.dns_rounded,
      ),
      _NavDestination(
        index: 3,
        label: l10n.tr('Bildirim', 'Alerts'),
        title: l10n.tr('Bildirimler', 'Notifications'),
        icon: Icons.notifications_none_rounded,
        activeIcon: Icons.notifications_rounded,
      ),
    ];
  }

  _NavDestination get _profileDestination {
    final l10n = AppL10n.instance;
    return _NavDestination(
      index: 4,
      label: l10n.tr('Profil', 'Profile'),
      title: l10n.tr('Profilim', 'My Profile'),
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
    );
  }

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
              FeedView(
                onOpenChat: () => _navigateToIndex(1),
                onOpenServer: () => _navigateToIndex(2),
              ),
              isNarrow
                  ? const MobileChatView()
                  : DesktopChatView(narrowScreen: isNarrow),
              const ServersView(),
              const NotificationsView(),
              const ProfileView(),
              const SettingsView(),
            ];

            final currentPage =
                pages[_selectedIndex.clamp(0, pages.length - 1)];

            if (isNarrow) {
              return _buildMobileShell(data, unreadNotifs, currentPage);
            }

            return ListenableBuilder(
              listenable: VoiceWindowMode.instance,
              builder: (context, _) {
                final mini = VoiceWindowMode.instance.mini;
                return Scaffold(
                  backgroundColor: AppColors.background,
                  body: Stack(
                    children: [
                      Offstage(
                        offstage: mini,
                        child: Row(
                          children: [
                            _buildDesktopRail(data, unreadNotifs),
                            Container(width: 1, color: AppColors.border),
                            Expanded(child: currentPage),
                          ],
                        ),
                      ),
                      FloatingCallPip(
                        fill: mini,
                        onReturnToCall: () {
                          if (mini) {
                            unawaited(VoiceWindowMode.instance.expand());
                          }
                          _navigateToIndex(2);
                        },
                      ),
                      const VoiceMiniHost(),
                      if (!mini) const GameOverlayHud(),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // MOBİL KABUK
  // ------------------------------------------------------------------

  Widget _buildMobileShell(
      AppDataService data, int unreadNotifs, Widget currentPage) {
    final showAdmin = _canSeeAdminButton();
    final l10n = AppL10n.instance;
    final titles = <int, String>{
      0: l10n.tr('Akış', 'Feed'),
      1: l10n.tr('Sohbetler', 'Messages'),
      2: l10n.tr('Sunucular', 'Servers'),
      3: l10n.tr('Bildirimler', 'Notifications'),
      4: l10n.tr('Profil', 'Profile'),
      5: l10n.tr('Ayarlar', 'Settings'),
    };

    final tabs = <_NavDestination>[
      _primaryDestinations[0],
      _NavDestination(
        index: 2,
        label: l10n.tr('Keşfet', 'Explore'),
        title: l10n.tr('Keşfet', 'Explore'),
        icon: Icons.explore_outlined,
        activeIcon: Icons.explore_rounded,
      ),
      _primaryDestinations[1],
      _profileDestination,
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selectedIndex != 0) {
          _navigateToIndex(0);
        }
      },
      child: Scaffold(
      backgroundColor: const Color(0xFF0B0B0D),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: Container(
          color: const Color(0xFF0B0B0D),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    if (_selectedIndex == 0)
                      const GhostLogo(size: 26, showText: true, glow: false)
                    else
                      Expanded(
                        child: Text(
                          titles[_selectedIndex] ?? 'GHOST CHAT',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    const Spacer(),
                    _TopIcon(
                      icon: Icons.favorite_border_rounded,
                      active: _selectedIndex == 3,
                      badge: unreadNotifs,
                      onTap: () => _navigateToIndex(3),
                    ),
                    const SizedBox(width: 6),
                    _TopIcon(
                      icon: _selectedIndex == 5
                          ? Icons.settings_rounded
                          : Icons.settings_outlined,
                      active: _selectedIndex == 5,
                      onTap: () => _navigateToIndex(5),
                    ),
                    if (showAdmin) ...[
                      const SizedBox(width: 6),
                      _TopIcon(
                        icon: Icons.admin_panel_settings_outlined,
                        badge: _openAdminReports,
                        onTap: _openAdminConsole,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          currentPage,
          FloatingCallPip(
            onReturnToCall: () => _navigateToIndex(2),
          ),
          const VoiceMiniHost(),
          const GameOverlayHud(),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xFF0B0B0D),
          border: Border(top: BorderSide(color: Color(0xFF1C1C1F))),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                for (final d in tabs)
                  Expanded(
                    child: _MobileTab(
                      destination: d,
                      selected: _selectedIndex == d.index,
                      badge: _badgeFor(d.index, data, unreadNotifs),
                      onTap: () => _navigateToIndex(d.index),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // MASAÜSTÜ NAVİGASYON RAYI
  // ------------------------------------------------------------------

  Widget _buildDesktopRail(AppDataService data, int unreadNotifs) {
    final user = data.currentUser;
    final showAdmin = _canSeeAdminButton();
    final l10n = AppL10n.instance;

    return Container(
      width: 82,
      color: AppColors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 16),
            Tooltip(
              message: 'GHOST CHAT · Ana Akış',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => _navigateToIndex(0),
                  child: Container(
                    width: 48,
                    height: 48,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.accent.withOpacity(0.22),
                          AppColors.accent.withOpacity(0.06),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: AppColors.accent.withOpacity(0.32),
                      ),
                    ),
                    child: const GhostLogo(
                        size: 34, showText: false, glow: false),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.successColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_rounded,
                      size: 10, color: AppColors.successColor),
                  SizedBox(width: 3),
                  Text(
                    'E2EE',
                    style: TextStyle(
                      color: AppColors.successColor,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: 36,
              height: 1,
              color: AppColors.border,
            ),
            const SizedBox(height: 10),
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
                    const SizedBox(height: 6),
                    Container(width: 28, height: 1, color: AppColors.border),
                    const SizedBox(height: 6),
                    _RailItem(
                      icon: Icons.lock_outline_rounded,
                      activeIcon: Icons.lock_rounded,
                      tooltip: l10n.tr('Mağaza (Çok Yakında)', 'Store (Coming Soon)'),
                      selected: false,
                      onTap: _openMarket,
                    ),
                  ],
                ),
              ),
            ),
            if (showAdmin) ...[
              _RailItem(
                icon: Icons.admin_panel_settings_outlined,
                activeIcon: Icons.admin_panel_settings_rounded,
                tooltip: l10n.tr('Yönetici Konsolu', 'Admin Console'),
                selected: false,
                highlighted: true,
                badgeCount: _openAdminReports,
                onTap: _openAdminConsole,
              ),
              const SizedBox(height: 4),
            ],
            _RailItem(
              icon: Icons.settings_outlined,
              activeIcon: Icons.settings_rounded,
              tooltip: l10n.tr('Ayarlar', 'Settings'),
              selected: _selectedIndex == 5,
              onTap: () => _navigateToIndex(5),
            ),
            const SizedBox(height: 12),
            Tooltip(
              message: user.fullName.isNotEmpty
                  ? '${user.fullName} · ${l10n.tr('Profilim', 'My Profile')}'
                  : l10n.tr('Profilim', 'My Profile'),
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
                        color: _selectedIndex == 4
                            ? AppColors.accent
                            : AppColors.border,
                        width: _selectedIndex == 4 ? 2.5 : 1.5,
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
            const SizedBox(height: 18),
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

class _MobileTab extends StatelessWidget {
  final _NavDestination destination;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  const _MobileTab({
    required this.destination,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : const Color(0xFF8E8E93);
    final icon = Icon(
      selected ? destination.activeIcon : destination.icon,
      size: 22,
      color: color,
    );
    return InkWell(
      onTap: onTap,
      child: Center(
        child: badge > 0
            ? Badge(
                label: Text(badge > 99 ? '99+' : '$badge'),
                backgroundColor: AppColors.errorColor,
                textColor: Colors.white,
                child: icon,
              )
            : icon,
      ),
    );
  }
}

class _TopIcon extends StatelessWidget {
  final IconData icon;
  final bool active;
  final int badge;
  final VoidCallback onTap;

  const _TopIcon({
    required this.icon,
    required this.onTap,
    this.active = false,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(
      icon,
      size: 24,
      color: active ? Colors.white : const Color(0xFFE8E8E8),
    );
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: badge > 0
            ? Badge(
                label: Text(badge > 99 ? '99+' : '$badge'),
                backgroundColor: const Color(0xFFFF3040),
                textColor: Colors.white,
                child: glyph,
              )
            : glyph,
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  final IconData icon;
  final IconData activeIcon;
  final String tooltip;
  final bool selected;
  final bool highlighted;
  final int badgeCount;
  final VoidCallback onTap;

  const _RailItem({
    required this.icon,
    required this.activeIcon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.highlighted = false,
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
        : (widget.highlighted
            ? AppColors.accent.withOpacity(_hovered ? 0.22 : 0.11)
            : (_hovered
                ? AppColors.surfaceHover.withOpacity(0.55)
                : Colors.transparent));
    final fg = selected || widget.highlighted
        ? AppColors.accent
        : (_hovered ? AppColors.textPrimary : AppColors.textSecondary);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: SizedBox(
        width: 76,
        height: 50,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                width: 3.5,
                height: selected ? 28 : (_hovered ? 14 : 0),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent
                      : AppColors.textSecondary.withOpacity(0.6),
                  borderRadius:
                      const BorderRadius.horizontal(right: Radius.circular(3)),
                ),
              ),
            ),
            Tooltip(
              message: widget.tooltip,
              waitDuration: const Duration(milliseconds: 350),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: GestureDetector(
                  onTap: widget.onTap,
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(14),
                      border: widget.highlighted
                          ? Border.all(
                              color: AppColors.accent.withOpacity(0.32))
                          : null,
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Icon(
                          selected || widget.highlighted
                              ? widget.activeIcon
                              : widget.icon,
                          color: fg,
                          size: 23,
                        ),
                        if (widget.badgeCount > 0)
                          Positioned(
                            top: 5,
                            right: 3,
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
