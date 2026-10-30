import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/call_signaling_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import 'feed_view.dart';
import '../../../chat/presentation/pages/call_screen.dart';
import '../../../chat/presentation/pages/desktop_chat_view.dart';
import '../../../chat/presentation/pages/mobile_chat_view.dart';
import '../../../servers/presentation/pages/servers_view.dart';
import 'notifications_view.dart';
import 'profile_view.dart';
import 'settings_view.dart';
import 'search_view.dart';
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

  @override
  void initState() {
    super.initState();
    _startIncomingCallListener();
    AppDataService.instance.addListener(_onAppDataChanged);
  }

  void _onAppDataChanged() {
    _startIncomingCallListener();
  }

  void _startIncomingCallListener() {
    _incomingCallSub?.cancel();
    _signalingIncomingCallSub?.cancel();
    final user = AppDataService.instance.currentUser;
    if (user.uid.isEmpty) return;

    // Sinyal servisini başlat (LAN UDP + MQTT)
    CallSignalingService.instance.init(user.uid, username: user.username);

    void handleIncoming(Map<String, dynamic>? callData) {
      if (!mounted) return;
      if (callData == null) {
        _activeIncomingCallId = null;
        return;
      }
      final status = callData['status'] as String?;
      final callId = callData['callId']?.toString() ?? callData['_docId']?.toString() ?? '';

      if (status != 'ringing') {
        _activeIncomingCallId = null;
        return;
      }

      if (_activeIncomingCallId != callId && callId.isNotEmpty) {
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
          _activeIncomingCallId = null;
        });
      }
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

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final unreadNotifs = data.notifications.where((n) => !n.isRead).length;

        // Okunmamış toplam direkt mesaj sayısı
        final unreadChatCount = data.totalUnreadDirectMessagesCount;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 750;

            if (isDesktop) {
              final List<Widget> desktopPages = [
                FeedView(onOpenChat: () => _navigateToIndex(1)),
                const DesktopChatView(),
                const ServersView(),
                const NotificationsView(),
                const ProfileView(),
                const SettingsView(),
              ];

              return Scaffold(
                backgroundColor: AppColors.backgroundColor,
                body: Row(
                  children: [
                    // Desktop Sidebar
                    _buildDesktopSidebar(data, unreadNotifs),

                    // Main View Content
                    Expanded(
                      child: desktopPages[_selectedIndex.clamp(0, desktopPages.length - 1)],
                    ),
                  ],
                ),
              );
            }

            // ── MOBİL ARAYÜZ (4 Sekmeli Akış / Sohbet / Sunucular / Profil) ──
            final List<Widget> mobilePages = [
              FeedView(onOpenChat: () => _navigateToIndex(1)),
              const MobileChatView(),
              const ServersView(),
              const ProfileView(),
            ];

            final mobileIndex = _selectedIndex.clamp(0, mobilePages.length - 1);

            return Scaffold(
              backgroundColor: AppColors.backgroundColor,
              appBar: mobileIndex == 1 // Sohbet sayfasının kendi özel başlığı var
                  ? null
                  : AppBar(
                      backgroundColor: AppColors.surfaceColor,
                      elevation: 0,
                      title: Row(
                        children: [
                          const GhostLogo(size: 26, showText: false),
                          const SizedBox(width: 8),
                          ShaderMask(
                            shaderCallback: (bounds) => AppColors.neonGradient.createShader(bounds),
                            child: const Text(
                              'GHOST CHAT',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      actions: [
                        // Arama & Keşfet
                        IconButton(
                          icon: const Icon(Icons.search_rounded, color: Colors.white, size: 22),
                          tooltip: 'Keşfet & Ara',
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => SearchView(
                                  onOpenChat: () => _navigateToIndex(1),
                                ),
                              ),
                            );
                          },
                        ),
                        // Bildirimler
                        IconButton(
                          icon: Badge(
                            isLabelVisible: unreadNotifs > 0,
                            label: Text('$unreadNotifs'),
                            backgroundColor: AppColors.primaryNeonPurple,
                            child: const Icon(Icons.notifications_outlined, color: Colors.white, size: 22),
                          ),
                          tooltip: 'Bildirimler',
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const NotificationsView()),
                            );
                          },
                        ),
                        // Ayarlar
                        IconButton(
                          icon: const Icon(Icons.settings_outlined, color: Colors.white, size: 22),
                          tooltip: 'Ayarlar',
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const SettingsView()),
                            );
                          },
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
              body: mobilePages[mobileIndex],
              bottomNavigationBar: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF16161A),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.4),
                      blurRadius: 16,
                      offset: const Offset(0, -4),
                    ),
                  ],
                  border: Border(
                    top: BorderSide(
                      color: AppColors.primaryNeonPurple.withOpacity(0.18),
                      width: 1.2,
                    ),
                  ),
                ),
                child: BottomNavigationBar(
                  type: BottomNavigationBarType.fixed,
                  currentIndex: mobileIndex,
                  onTap: _navigateToIndex,
                  selectedItemColor: AppColors.primaryNeonPurple,
                  unselectedItemColor: AppColors.hintText,
                  backgroundColor: Colors.transparent,
                  selectedFontSize: 11.5,
                  unselectedFontSize: 11,
                  selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold),
                  elevation: 0,
                  items: [
                    BottomNavigationBarItem(
                      icon: const Padding(
                        padding: EdgeInsets.only(bottom: 2),
                        child: Icon(Icons.home_outlined),
                      ),
                      activeIcon: Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Icon(Icons.home_rounded, color: AppColors.primaryNeonPurple),
                      ),
                      label: 'Akış',
                    ),
                    BottomNavigationBarItem(
                      icon: Badge(
                        isLabelVisible: unreadChatCount > 0,
                        label: Text('$unreadChatCount'),
                        backgroundColor: AppColors.primaryNeonPurple,
                        child: const Padding(
                          padding: EdgeInsets.only(bottom: 2),
                          child: Icon(Icons.chat_bubble_outline_rounded),
                        ),
                      ),
                      activeIcon: Badge(
                        isLabelVisible: unreadChatCount > 0,
                        label: Text('$unreadChatCount'),
                        backgroundColor: AppColors.primaryNeonPurple,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Icon(Icons.chat_bubble_rounded, color: AppColors.primaryNeonPurple),
                        ),
                      ),
                      label: 'Sohbet',
                    ),
                    BottomNavigationBarItem(
                      icon: const Padding(
                        padding: EdgeInsets.only(bottom: 2),
                        child: Icon(Icons.dns_outlined),
                      ),
                      activeIcon: Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Icon(Icons.dns_rounded, color: AppColors.primaryNeonPurple),
                      ),
                      label: 'Sunucular',
                    ),
                    BottomNavigationBarItem(
                      icon: const Padding(
                        padding: EdgeInsets.only(bottom: 2),
                        child: Icon(Icons.person_outline_rounded),
                      ),
                      activeIcon: Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Icon(Icons.person_rounded, color: AppColors.primaryNeonPurple),
                      ),
                      label: 'Profil',
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDesktopSidebar(AppDataService data, int unreadNotifs) {
    final osName = kIsWeb
        ? 'WEB'
        : Platform.isLinux
            ? 'LINUX'
            : Platform.isWindows
                ? 'WINDOWS'
                : 'DESKTOP';

    return Container(
      width: 250,
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        border: Border(
          right: BorderSide(color: AppColors.lightGray, width: 1),
        ),
      ),
      child: Column(
        children: [
          // Logo & Brand Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  child: const GhostLogo(size: 44, showText: false),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShaderMask(
                      shaderCallback: (bounds) =>
                          AppColors.neonGradient.createShader(bounds),
                      child: const Text(
                        'GHOST CHAT',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.circle, size: 6, color: AppColors.onlineIndicator),
                        SizedBox(width: 5),
                        Text(
                          'Desktop',
                          style: TextStyle(
                            color: AppColors.hintText,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(color: AppColors.lightGray, height: 1),
          const SizedBox(height: 12),

          // Nav Items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _buildNavItem(
                  index: 0,
                  icon: Icons.home_rounded,
                  label: 'Ana Akış',
                ),
                _buildNavItem(
                  index: 1,
                  icon: Icons.chat_bubble_rounded,
                  label: 'Sohbetler',
                ),
                _buildNavItem(
                  index: 2,
                  icon: Icons.dns_rounded,
                  label: 'Sunucular',
                ),
                _buildNavItem(
                  index: 3,
                  icon: Icons.notifications_rounded,
                  label: 'Bildirimler',
                  badgeCount: unreadNotifs,
                ),
                _buildNavItem(
                  index: 4,
                  icon: Icons.person_rounded,
                  label: 'Profilim',
                ),
                _buildNavItem(
                  index: 5,
                  icon: Icons.settings_rounded,
                  label: 'Ayarlar',
                ),
                Divider(color: AppColors.lightGray.withOpacity(0.4), height: 24),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.admin_panel_settings_rounded, color: Colors.amberAccent, size: 20),
                  title: const Text('Yönetici Paneli', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  hoverColor: Colors.amberAccent.withOpacity(0.15),
                  onTap: () => AdminPanelView.openWithAuth(context),
                ),
              ],
            ),
          ),

          // User Card at Bottom of Sidebar
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.darkGray,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: AppColors.lightGray.withOpacity(0.5)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primaryNeonPurple,
                  child: Text(
                    data.currentUser.fullName.isNotEmpty
                        ? data.currentUser.fullName.substring(0, 1)
                        : 'G',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.currentUser.fullName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        '@${data.currentUser.username}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.hintText,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: data.currentUser.isOnline
                        ? AppColors.onlineIndicator
                        : AppColors.offlineIndicator,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required String label,
    String? badgeText,
    int? badgeCount,
  }) {
    final isSelected = _selectedIndex == index;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.primaryNeonPurple.withOpacity(0.2)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        leading: Icon(
          icon,
          color: isSelected
              ? AppColors.primaryNeonPurple
              : AppColors.secondaryText,
          size: 22,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : AppColors.secondaryText,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            fontSize: 14,
          ),
        ),
        trailing: badgeText != null
            ? Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primaryNeonPurple,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              )
            : (badgeCount != null && badgeCount > 0)
                ? Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                      color: Colors.redAccent,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$badgeCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                : null,
        onTap: () => _navigateToIndex(index),
      ),
    );
  }
}