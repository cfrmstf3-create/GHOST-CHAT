import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/algorithms/trending_algorithm_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../widgets/channel_sidebar.dart';
import '../widgets/discord_create_server_dialog.dart';
import '../widgets/server_common.dart';
import '../widgets/server_dialogs.dart';
import '../widgets/server_discovery_view.dart';
import '../widgets/server_members_panel.dart';
import '../widgets/server_rail.dart';
import '../widgets/server_text_channel.dart';
import '../widgets/server_voice_room.dart';

class ServersView extends StatefulWidget {
  const ServersView({super.key});

  @override
  State<ServersView> createState() => _ServersViewState();
}

class _ServersViewState extends State<ServersView>
    with SingleTickerProviderStateMixin {
  String? _selectedServerId;
  String? _selectedChannelId;
  bool _isDiscoveryActive = true;

  // Toplantı kodu & arama kontrolleri
  final TextEditingController _meetingCodeCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  String _selectedCategory = 'Tümü';
  int _mobileTab = 0; // 0: Keşfet, 1: Katıldıklarım

  // Mobil sunucu görünümü (kanal çekmecesi / üye çekmecesi)
  final GlobalKey<ScaffoldState> _mobileScaffoldKey =
      GlobalKey<ScaffoldState>();

  // Madde 1: Sunucular arası gezerken o sunucuda baktığı son kanala dönme
  final Map<String, String> _lastVisitedChannelPerServer = {};

  // Gerçek Ses Odası WebRTC & Medya akışları
  final RTCVideoRenderer _voiceLocalRenderer = RTCVideoRenderer();
  MediaStream? _voiceLocalStream;
  MediaStream? _voiceScreenStream;

  // Ses odası durumları
  bool _isMuted = false;
  bool _isDeafened = false;
  bool _isCameraOn = false;
  bool _isScreenSharing = false;
  bool _showMembersList = false;
  final TextEditingController _voiceMsgController = TextEditingController();

  late AnimationController _voicePulseController;

  final List<String> _categories = [
    'Tümü',
    '🔥 Trendler',
    'Oyun',
    'Sohbet',
    'Destek',
    'Yazılım',
    'Yayıncı',
    'Topluluk',
  ];

  @override
  void initState() {
    super.initState();
    _voiceLocalRenderer.initialize();
    _voicePulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _meetingCodeCtrl.dispose();
    _searchCtrl.dispose();
    _msgController.dispose();
    _voiceMsgController.dispose();
    _scrollController.dispose();
    _voicePulseController.dispose();
    _voiceLocalStream?.dispose();
    _voiceScreenStream?.dispose();
    _voiceLocalRenderer.dispose();
    super.dispose();
  }

  void _openDiscovery() {
    setState(() {
      _isDiscoveryActive = true;
      _selectedServerId = null;
      _selectedChannelId = null;
    });
  }

  void _selectServer(String serverId, {String? channelId}) {
    setState(() {
      _selectedServerId = serverId;
      _isDiscoveryActive = false;
      _selectedChannelId = null;
    });

    final channels = AppDataService.instance.getChannels(serverId);
    final lastVisited = _lastVisitedChannelPerServer[serverId];

    if (channelId != null && channels.any((c) => c.id == channelId)) {
      _selectChannel(channelId);
    } else if (lastVisited != null &&
        channels.any((c) => c.id == lastVisited)) {
      // Madde 1: O sunucuda baktığı son kanala dönme
      _selectChannel(lastVisited);
    } else {
      final firstText = channels.firstWhere(
        (c) => c.type == 'text',
        orElse: () => channels.isNotEmpty
            ? channels.first
            : const GhostChannel(
                id: '', serverId: '', name: '', type: 'text', position: 0),
      );
      if (firstText.id.isNotEmpty) {
        _selectChannel(firstText.id);
      }
    }
  }

  void _selectChannel(String channelId) {
    setState(() => _selectedChannelId = channelId);
    if (_selectedServerId != null) {
      _lastVisitedChannelPerServer[_selectedServerId!] = channelId;
    }
    // Mark channel as read when user views it
    AppDataService.instance.markChannelAsRead(channelId);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  void _sendMessage() {
    final text = _msgController.text.trim();
    if (text.isEmpty || _selectedChannelId == null) return;
    AppDataService.instance.sendChannelMessage(_selectedChannelId!, text);
    _msgController.clear();
    Future.delayed(const Duration(milliseconds: 80), _scrollToBottom);

    // Madde 7: Rol etiketi ile atılan mesajlarda role sahip kullanıcılara bildirim gönderme
    if (_selectedServerId != null && text.contains('@')) {
      final roles = [
        'Kurucu',
        'Yönetici',
        'Moderatör',
        'VIP',
        'everyone',
        'here'
      ];
      for (final r in roles) {
        if (text.contains('@$r')) {
          final channels =
              AppDataService.instance.getChannels(_selectedServerId!);
          final ch = channels.firstWhere(
            (c) => c.id == _selectedChannelId,
            orElse: () => const GhostChannel(
                id: '',
                serverId: '',
                name: 'sohbet',
                type: 'text',
                position: 0),
          );
          AppDataService.instance.notifyRoleMembers(
            serverId: _selectedServerId!,
            roleName: r,
            channelName: ch.name,
            senderUsername: AppDataService.instance.currentUser.username,
            messageText: text,
          );
          break;
        }
      }
    }
  }

  Future<void> _connectWithCode() async {
    final query = _meetingCodeCtrl.text.trim();
    if (query.isEmpty) {
      showGhostToast(
        context,
        'Lütfen geçerli bir toplantı veya sunucu kodu girin.',
        type: GhostToastType.error,
      );
      return;
    }

    final data = AppDataService.instance;
    final server = data.joinServerByCode(query);

    if (server != null) {
      _selectServer(server.id);
      showGhostToast(
        context,
        '${server.name} sunucusuna başarıyla bağlanıldı!',
        type: GhostToastType.success,
      );
    } else {
      // Bulunamazsa kullanıcıya anlık toplantı odası başlatma öner
      final start = await showGhostConfirm(
        context,
        title: 'Toplantı Odası',
        message:
            '"$query" koduna sahip bir sunucu bulunamadı.\nBu kod ile anında yeni bir Toplantı & Ses Odası başlatmak ister misiniz?',
        confirmLabel: 'Odayı Başlat',
        cancelLabel: 'İptal',
      );
      if (!start || !mounted) return;
      final newName = 'Toplantı $query';
      AppDataService.instance.createServer(
        newName,
        '🎙️',
        'Kod ile açılan anlık toplantı odası ($query)',
        code: query,
        category: 'Topluluk',
      );
      final created = data.getServerByCode(query);
      if (created != null) {
        _selectServer(created.id);
      }
    }
  }

  Future<void> _showQuickMeetingDialog() async {
    final generatedCode = AppDataService.generateMeetingCode();

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => QuickMeetingDialog(generatedCode: generatedCode),
    );
    if (name == null || name.isEmpty || !mounted) return;

    AppDataService.instance.createServer(
      name,
      '⚡',
      'Hızlı toplantı odası',
      code: generatedCode,
      category: 'Topluluk',
    );
    final server = AppDataService.instance.getServerByCode(generatedCode);
    if (server != null) {
      _selectServer(server.id);
      // Ses odasına otomatik geç
      final channels = AppDataService.instance.getChannels(server.id);
      final voiceCh = channels.firstWhere(
        (c) => c.type == 'voice',
        orElse: () => channels.first,
      );
      _selectChannel(voiceCh.id);
    }
  }

  void _showCreateServerDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => DiscordCreateServerDialog(
        onServerCreated: (serverId) {
          _selectServer(serverId);
        },
      ),
    );
  }

  Future<void> _showCreateChannelDialog(
      BuildContext context, String serverId) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => const CreateChannelDialog(),
    );
    if (result == null) return;
    final (name, channelType) = result;
    if (name.isEmpty) return;
    AppDataService.instance.createChannel(serverId, name, channelType);
  }

  void _showServerPreview(BuildContext context, GhostServer server) {
    final user = AppDataService.instance.currentUser;
    final isMember = AppDataService.instance
        .getMembers(server.id)
        .any((m) => m.userId == user.uid);
    final channels = AppDataService.instance.getChannels(server.id);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      builder: (ctx) => ServerPreviewSheet(
        server: server,
        isMember: isMember,
        channels: channels,
        onEnter: () {
          Navigator.pop(ctx);
          if (!isMember) {
            AppDataService.instance.joinServer(server.id);
          }
          _selectServer(server.id);
        },
      ),
    );
  }

  void _showServerSettingsDialog(BuildContext context, GhostServer server) {
    showDialog(
      context: context,
      builder: (ctx) => ServerSettingsDialog(server: server),
    );
  }

  Future<void> _leaveServer(GhostServer server) async {
    final ok = await showGhostConfirm(
      context,
      title: 'Sunucudan ayrıl',
      message: '"${server.name}" sunucusundan ayrılmak istediğine emin misin?',
      confirmLabel: 'Ayrıl',
      destructive: true,
    );
    if (!ok || !mounted) return;
    AppDataService.instance.leaveServer(server.id);
    _openDiscovery();
  }

  bool _isMemberOf(GhostServer server, GhostUserModel user) =>
      AppDataService.instance
          .getMembers(server.id)
          .any((m) => m.userId == user.uid);

  List<GhostServer> _filteredServers(List<GhostServer> servers) {
    final query = _searchCtrl.text.trim().toLowerCase();

    List<GhostServer> filteredServers = servers.where((s) {
      final matchCat = _selectedCategory == 'Tümü' ||
          _selectedCategory == '🔥 Trendler' ||
          s.category == _selectedCategory;
      final matchQuery = query.isEmpty ||
          s.name.toLowerCase().contains(query) ||
          s.description.toLowerCase().contains(query) ||
          s.code.toLowerCase().contains(query) ||
          s.tags.any((t) => t.toLowerCase().contains(query));
      return matchCat && matchQuery;
    }).toList();

    // Hacker News & Topluluk Canlılığı Trend Algoritması Sıralaması
    if (_selectedCategory == '🔥 Trendler' || _selectedCategory == 'Tümü') {
      filteredServers = TrendingAlgorithmService.rankServers(filteredServers);
    }
    return filteredServers;
  }

  // ─────────────────────────────── BUILD METODU ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final servers = data.getServers();
        final user = data.currentUser;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= GhostBreakpoints.mobile;

            if (isDesktop) {
              return _buildDesktopLayout(servers, user, constraints.maxWidth);
            } else {
              return _buildMobileLayout(servers, user);
            }
          },
        );
      },
    );
  }

  GhostServer? _findSelectedServer(List<GhostServer> servers) {
    if (_selectedServerId == null || _isDiscoveryActive) return null;
    for (final s in servers) {
      if (s.id == _selectedServerId) return s;
    }
    return null;
  }

  GhostChannel? _findSelectedChannel(List<GhostChannel> channels) {
    if (_selectedChannelId == null) return null;
    for (final c in channels) {
      if (c.id == _selectedChannelId) return c;
    }
    return null;
  }

  // ────────────────────────────── DESKTOP DÜZENİ ────────────────────────────

  Widget _buildDesktopLayout(
      List<GhostServer> servers, GhostUserModel user, double width) {
    final selectedServer = _findSelectedServer(servers);

    final channels = selectedServer != null
        ? AppDataService.instance.getChannels(selectedServer.id)
        : <GhostChannel>[];

    final selectedChannel =
        selectedServer != null ? _findSelectedChannel(channels) : null;

    final messages = _selectedChannelId != null
        ? AppDataService.instance.getChannelMessages(_selectedChannelId!)
        : <GhostChannelMessage>[];

    final sidebarWidth = width < 900 ? 220.0 : 248.0;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        children: [
          // SOL RAY: Sunucu İkonları & Keşfet Butonu
          _buildServerRail(servers),

          // ORTA / SAĞ ALAN: Ya Keşfet Sayfası, ya da Seçili Sunucu
          Expanded(
            child: _isDiscoveryActive || selectedServer == null
                ? _buildDiscoveryView(servers, user, compact: false)
                : Row(
                    children: [
                      _buildChannelSidebar(
                          selectedServer, channels, user, sidebarWidth),
                      Expanded(
                        child: _buildContentPanel(
                          selectedServer,
                          selectedChannel,
                          channels,
                          messages,
                          user,
                          onToggleMembers: () => setState(
                              () => _showMembersList = !_showMembersList),
                        ),
                      ),
                      // Üyeler Yan Çubuğu (İsteğe bağlı)
                      if (_showMembersList)
                        ServerMembersPanel(
                          server: selectedServer,
                          width: width < 1100 ? 220 : 240,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerRail(List<GhostServer> servers,
      {VoidCallback? afterSelect}) {
    return ServerRail(
      servers: servers,
      selectedServerId: _selectedServerId,
      discoveryActive: _isDiscoveryActive,
      onDiscover: () {
        afterSelect?.call();
        _openDiscovery();
      },
      onSelectServer: _selectServer,
      onCreateServer: () => _showCreateServerDialog(context),
      onJoinWithCode: () {
        afterSelect?.call();
        _openDiscovery();
      },
    );
  }

  Widget _buildChannelSidebar(GhostServer server, List<GhostChannel> channels,
      GhostUserModel user, double width,
      {VoidCallback? afterSelect}) {
    return ChannelSidebar(
      server: server,
      channels: channels,
      selectedChannelId: _selectedChannelId,
      user: user,
      isOwner: server.ownerId == user.uid,
      isMuted: _isMuted,
      isDeafened: _isDeafened,
      width: width,
      onSelectChannel: (id) {
        _selectChannel(id);
        afterSelect?.call();
      },
      onCreateChannel: () => _showCreateChannelDialog(context, server.id),
      onCopyCode: () => copyServerCode(
        context,
        server.code,
        message: '${server.name} davet kodu kopyalandı: ${server.code}',
      ),
      onOpenSettings: () => _showServerSettingsDialog(context, server),
      onLeave: () => _leaveServer(server),
      onToggleMute: () => setState(() => _isMuted = !_isMuted),
      onToggleDeafen: () => setState(() => _isDeafened = !_isDeafened),
    );
  }

  // ────────────────────────────── MOBİL DÜZENİ ──────────────────────────────

  Widget _buildMobileLayout(List<GhostServer> servers, GhostUserModel user) {
    // Eğer bir sunucu seçiliyse, mobil için tam ekran sunucu görünümü göster
    if (!_isDiscoveryActive && _selectedServerId != null) {
      final selectedServer = _findSelectedServer(servers);

      if (selectedServer != null) {
        final channels = AppDataService.instance.getChannels(selectedServer.id);
        final selectedChannel = _findSelectedChannel(channels);
        final messages = _selectedChannelId != null
            ? AppDataService.instance.getChannelMessages(_selectedChannelId!)
            : <GhostChannelMessage>[];

        void closeDrawer() => _mobileScaffoldKey.currentState?.closeDrawer();

        final menuButton = GhostIconButton(
          icon: Icons.menu_rounded,
          size: 40,
          tooltip: 'Kanallar',
          onPressed: () => _mobileScaffoldKey.currentState?.openDrawer(),
        );

        final drawerWidth =
            (MediaQuery.sizeOf(context).width * 0.88).clamp(280.0, 340.0);

        return Scaffold(
          key: _mobileScaffoldKey,
          backgroundColor: AppColors.background,
          drawer: Drawer(
            width: drawerWidth,
            backgroundColor: AppColors.surface,
            shape: const RoundedRectangleBorder(),
            child: SafeArea(
              child: Row(
                children: [
                  _buildServerRail(servers, afterSelect: closeDrawer),
                  Expanded(
                    child: _buildChannelSidebar(
                      selectedServer,
                      channels,
                      user,
                      drawerWidth - ServerRail.width,
                      afterSelect: closeDrawer,
                    ),
                  ),
                ],
              ),
            ),
          ),
          endDrawer: Drawer(
            width: 280,
            backgroundColor: AppColors.surface,
            shape: const RoundedRectangleBorder(),
            child: SafeArea(
              child: ServerMembersPanel(server: selectedServer, width: 280),
            ),
          ),
          body: SafeArea(
            bottom: false,
            child: _buildContentPanel(
              selectedServer,
              selectedChannel,
              channels,
              messages,
              user,
              leading: menuButton,
              onToggleMembers: () =>
                  _mobileScaffoldKey.currentState?.openEndDrawer(),
            ),
          ),
        );
      }
    }

    final joinedCount = servers.where((s) => _isMemberOf(s, user)).length;

    // Mobil Keşfet Sayfası
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            // Mobil Üst Sekme: Keşfet / Katıldıklarım
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Container(
                height: 42,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    _buildMobileTab(0, Icons.explore_rounded, 'Keşfet'),
                    _buildMobileTab(
                        1, Icons.dns_rounded, 'Sunucularım ($joinedCount)'),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _mobileTab == 0
                  ? _buildDiscoveryView(servers, user, compact: true)
                  : _buildMobileJoinedServersList(servers, user),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileTab(int index, IconData icon, String label) {
    final selected = _mobileTab == index;
    return Expanded(
      child: Material(
        color: selected ? AppColors.surfaceAlt : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: () => setState(() => _mobileTab = index),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 16,
                  color: selected ? AppColors.accent : AppColors.textMuted),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileJoinedServersList(
      List<GhostServer> servers, GhostUserModel user) {
    final joined = servers.where((s) => _isMemberOf(s, user)).toList();

    if (joined.isEmpty) {
      return GhostEmptyState(
        icon: Icons.group_off_rounded,
        title: 'Henüz bir sunucuya katılmadınız',
        message:
            'Keşfet sekmesinden popüler topluluklara göz atabilir veya kod ile anında bağlanabilirsiniz.',
        action: GhostButton(
          label: 'Toplulukları Keşfet',
          icon: Icons.explore_rounded,
          compact: true,
          onPressed: () => setState(() => _mobileTab = 0),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: joined.length,
      separatorBuilder: (_, __) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final s = joined[index];
        return GhostListTile(
          leading: ServerIcon(server: s, size: 44, radius: 13),
          title: s.name,
          subtitle:
              '${s.category} • ${s.onlineCount} çevrimiçi • Kod: ${s.code}',
          trailing:
              Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          onTap: () => _selectServer(s.id),
        );
      },
    );
  }

  // ──────────────────────────── TOPLULUK KEŞFİ ───────────────────────────

  Widget _buildDiscoveryView(List<GhostServer> servers, GhostUserModel user,
      {required bool compact}) {
    return ServerDiscoveryView(
      servers: _filteredServers(servers),
      isMember: (s) => _isMemberOf(s, user),
      meetingCodeController: _meetingCodeCtrl,
      searchController: _searchCtrl,
      categories: _categories,
      selectedCategory: _selectedCategory,
      onCategorySelected: (cat) => setState(() => _selectedCategory = cat),
      onSearchChanged: () => setState(() {}),
      onConnect: _connectWithCode,
      onQuickMeeting: _showQuickMeetingDialog,
      onCreateServer: () => _showCreateServerDialog(context),
      onOpenServer: (s) => _showServerPreview(context, s),
      compact: compact,
    );
  }

  // ──────────────────────────── İÇERİK PANELİ (METİN VEYA SES) ──────────────

  Widget _buildContentPanel(
    GhostServer? server,
    GhostChannel? channel,
    List<GhostChannel> channels,
    List<GhostChannelMessage> messages,
    GhostUserModel user, {
    Widget? leading,
    required VoidCallback onToggleMembers,
  }) {
    if (server == null || channel == null) {
      final noChannels = server != null && channels.isEmpty;
      return Container(
        color: AppColors.background,
        child: Column(
          children: [
            if (leading != null)
              ChannelHeaderBar(
                icon: Icons.dns_rounded,
                title: server?.name ?? 'Sunucu',
                leading: leading,
              ),
            Expanded(
              child: noChannels
                  ? GhostEmptyState(
                      icon: Icons.tag_rounded,
                      title: 'Bu sunucuda henüz kanal yok',
                      message:
                          'Sohbete başlamak için bir metin kanalı veya ses odası oluşturun.',
                      action: GhostButton(
                        label: 'Kanal Oluştur',
                        icon: Icons.add_rounded,
                        compact: true,
                        onPressed: () =>
                            _showCreateChannelDialog(context, server.id),
                      ),
                    )
                  : GhostEmptyState(
                      icon: Icons.forum_outlined,
                      title: 'Bir kanal seçin',
                      message:
                          'Sohbete katılmak veya ses odasına girmek için kanal listesinden bir kanal seçin.',
                      action: GhostButton.secondary(
                        label: 'Topluluklara Göz At',
                        icon: Icons.explore_rounded,
                        compact: true,
                        onPressed: _openDiscovery,
                      ),
                    ),
            ),
          ],
        ),
      );
    }

    if (channel.type == 'voice') {
      return _buildVoiceMeetingRoom(channel, user, server,
          leading: leading, onToggleMembers: onToggleMembers);
    } else {
      return ServerTextChannel(
        server: server,
        channel: channel,
        messages: messages,
        user: user,
        scrollController: _scrollController,
        messageController: _msgController,
        onSend: _sendMessage,
        onAttach: () => showGhostToast(
          context,
          'Dosya yükleme yakında eklenecek.',
          duration: const Duration(seconds: 1),
        ),
        onCopyCode: () => copyServerCode(context, server.code),
        onToggleMembers: onToggleMembers,
        membersVisible: _showMembersList,
        leading: leading,
      );
    }
  }

  // ──────────────────────────── SES & TOPLANTI ODASI (LIVE) ─────────────────

  Future<void> _toggleVoiceMic() async {
    setState(() => _isMuted = !_isMuted);
    if (_voiceLocalStream != null) {
      for (final t in _voiceLocalStream!.getAudioTracks()) {
        t.enabled = !_isMuted;
      }
    } else if (!_isMuted) {
      try {
        final stream = await navigator.mediaDevices
            .getUserMedia({'audio': true, 'video': false});
        _voiceLocalStream = stream;
      } catch (e) {
        debugPrint('Mikrofon erişim hatası: $e');
      }
    }
  }

  Future<void> _toggleVoiceCamera() async {
    if (_isCameraOn) {
      for (final t in (_voiceLocalStream?.getVideoTracks() ?? [])) {
        await t.stop();
      }
      setState(() {
        _isCameraOn = false;
        if (!_isScreenSharing) {
          _voiceLocalRenderer.srcObject = null;
        }
      });
    } else {
      try {
        final camStream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {'facingMode': 'user'},
        });
        if (_voiceLocalStream != null) {
          if (camStream.getVideoTracks().isNotEmpty) {
            _voiceLocalStream!.addTrack(camStream.getVideoTracks().first);
          }
        } else {
          _voiceLocalStream = camStream;
        }
        if (!_isScreenSharing) {
          _voiceLocalRenderer.srcObject = camStream;
        }
        setState(() => _isCameraOn = true);
      } catch (e) {
        debugPrint('Kamera erişim hatası: $e');
        if (mounted) {
          showGhostToast(context, 'Kameraya erişilemedi',
              type: GhostToastType.error);
        }
      }
    }
  }

  Future<void> _toggleVoiceScreenShare() async {
    if (_isScreenSharing) {
      for (final t in (_voiceScreenStream?.getTracks() ?? [])) {
        await t.stop();
      }
      await _voiceScreenStream?.dispose();
      _voiceScreenStream = null;
      setState(() {
        _isScreenSharing = false;
        if (_isCameraOn && _voiceLocalStream != null) {
          _voiceLocalRenderer.srcObject = _voiceLocalStream;
        } else {
          _voiceLocalRenderer.srcObject = null;
        }
      });
    } else {
      try {
        final Map<String, dynamic> mediaConstraints = <String, dynamic>{
          'audio': false,
          'video': true,
        };
        if (WebRTC.platformIsDesktop) {
          try {
            final sources =
                await desktopCapturer.getSources(types: [SourceType.Screen]);
            if (sources.isNotEmpty) {
              mediaConstraints['video'] = <String, dynamic>{
                'deviceId': {'exact': sources.first.id},
                'mandatory': {'frameRate': 30},
              };
            }
          } catch (e) {
            debugPrint('desktopCapturer sources error: $e');
          }
        }
        final screen =
            await navigator.mediaDevices.getDisplayMedia(mediaConstraints);
        _voiceScreenStream = screen;
        _voiceLocalRenderer.srcObject = screen;
        setState(() => _isScreenSharing = true);
        if (screen.getVideoTracks().isNotEmpty) {
          screen.getVideoTracks().first.onEnded = () {
            if (mounted && _isScreenSharing) {
              _toggleVoiceScreenShare();
            }
          };
        }
      } catch (e) {
        debugPrint('Ekran paylaşımı hatası: $e');
        if (mounted) {
          showGhostToast(context, 'Ekran paylaşımı başlatılamadı',
              type: GhostToastType.error);
        }
      }
    }
  }

  void _leaveVoiceChannel(GhostServer server) {
    _voiceLocalStream?.dispose();
    _voiceLocalStream = null;
    _voiceScreenStream?.dispose();
    _voiceScreenStream = null;
    _voiceLocalRenderer.srcObject = null;
    setState(() {
      _isCameraOn = false;
      _isScreenSharing = false;
    });
    final channels = AppDataService.instance.getChannels(server.id);
    final firstText = channels.firstWhere(
      (c) => c.type == 'text',
      orElse: () => channels.first,
    );
    _selectChannel(firstText.id);
  }

  Widget _buildVoiceMeetingRoom(
    GhostChannel channel,
    GhostUserModel user,
    GhostServer server, {
    Widget? leading,
    required VoidCallback onToggleMembers,
  }) {
    return ServerVoiceRoom(
      server: server,
      channel: channel,
      user: user,
      localRenderer: _voiceLocalRenderer,
      pulse: _voicePulseController,
      isMuted: _isMuted,
      isDeafened: _isDeafened,
      isCameraOn: _isCameraOn,
      isScreenSharing: _isScreenSharing,
      membersVisible: _showMembersList,
      onToggleMic: _toggleVoiceMic,
      onToggleDeafen: () => setState(() => _isDeafened = !_isDeafened),
      onToggleCamera: _toggleVoiceCamera,
      onToggleScreenShare: _toggleVoiceScreenShare,
      onLeave: () => _leaveVoiceChannel(server),
      onCopyCode: () => copyServerCode(
        context,
        server.code,
        message: 'Toplantı kodu kopyalandı: ${server.code}',
      ),
      onToggleMembers: onToggleMembers,
      leading: leading,
    );
  }
}
