import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import 'feed_view.dart';
import '../../../chat/presentation/pages/call_screen.dart';
import '../../../chat/presentation/pages/desktop_chat_view.dart';
import '../../../servers/presentation/pages/servers_view.dart';
import 'search_view.dart';
import 'notifications_view.dart';
import 'profile_view.dart';
import 'settings_view.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _selectedIndex = 0;
  StreamSubscription? _incomingCallSub;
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
    final user = AppDataService.instance.currentUser;
    if (user.uid.isEmpty) return;

    final stream = FirestoreService.listenToIncomingCallsStream(user.uid);
    _incomingCallSub = stream.listen((callData) {
      if (!mounted || callData == null) return;
      final status = callData['status'] as String?;
      final callId = callData['callId']?.toString() ?? callData['_docId']?.toString() ?? '';

      if (status == 'ringing' && _activeIncomingCallId != callId && callId.isNotEmpty) {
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
    });
  }

  @override
  void dispose() {
    AppDataService.instance.removeListener(_onAppDataChanged);
    _incomingCallSub?.cancel();
    super.dispose();
  }

  void _navigateToIndex(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final unreadNotifs = data.notifications.where((n) => !n.isRead).length;

        final List<Widget> pages = [
          FeedView(onOpenChat: () => _navigateToIndex(1)),
          const DesktopChatView(),
          const ServersView(),
          SearchView(onOpenChat: () => _navigateToIndex(1)),
          const NotificationsView(),
          const ProfileView(),
          const SettingsView(),
        ];

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 750;

            if (isDesktop) {
              return Scaffold(
                backgroundColor: AppColors.backgroundColor,
                body: Row(
                  children: [
                    // Desktop Sidebar
                    _buildDesktopSidebar(data, unreadNotifs),

                    // Main View Content
                    Expanded(
                      child: pages[_selectedIndex],
                    ),
                  ],
                ),
              );
            }

            // Compact / Resized Window Mode
            return Scaffold(
              backgroundColor: AppColors.backgroundColor,
              body: pages[_selectedIndex],
              bottomNavigationBar: BottomNavigationBar(
                type: BottomNavigationBarType.fixed,
                currentIndex: _selectedIndex,
                onTap: _navigateToIndex,
                selectedItemColor: AppColors.primaryNeonPurple,
                unselectedItemColor: AppColors.hintText,
                backgroundColor: AppColors.surfaceColor,
                items: [
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.home_rounded),
                    label: 'Akış',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.chat_bubble_rounded),
                    label: 'Sohbet',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.dns_rounded),
                    label: 'Sunucular',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.search_rounded),
                    label: 'Keşfet',
                  ),
                  BottomNavigationBarItem(
                    icon: Badge(
                      isLabelVisible: unreadNotifs > 0,
                      label: Text('$unreadNotifs'),
                      child: const Icon(Icons.notifications_rounded),
                    ),
                    label: 'Bildirim',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.person_rounded),
                    label: 'Profil',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.settings_rounded),
                    label: 'Ayarlar',
                  ),
                ],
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
      decoration: const BoxDecoration(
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
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: AppColors.onlineIndicator,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '$osName GUI',
                          style: const TextStyle(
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
          const Divider(color: AppColors.lightGray, height: 1),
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
                  icon: Icons.search_rounded,
                  label: 'Keşfet & Arama',
                ),
                _buildNavItem(
                  index: 4,
                  icon: Icons.notifications_rounded,
                  label: 'Bildirimler',
                  badgeCount: unreadNotifs,
                ),
                _buildNavItem(
                  index: 5,
                  icon: Icons.person_rounded,
                  label: 'Profilim',
                ),
                _buildNavItem(
                  index: 6,
                  icon: Icons.settings_rounded,
                  label: 'Ayarlar',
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
                        style: const TextStyle(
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