import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../../../core/chat/search_text.dart';
import '../../../../core/chat/slash_commands.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/bot_api_service.dart';
import '../../../../core/services/community_desk.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/security/explicit_content_guard.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/screen_share_capture.dart';
import '../../../../core/services/server_governance_service.dart';
import '../../../../core/services/voice_mesh_service.dart';
import '../../../../core/services/voice_room_policy.dart';
import '../../../../core/algorithms/trending_algorithm_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../widgets/burner_room_dialog.dart';
import '../widgets/channel_sidebar.dart';
import '../widgets/discord_create_server_dialog.dart';
import '../widgets/server_common.dart';
import '../widgets/server_dialogs.dart';
import '../widgets/server_discovery_view.dart';
import '../widgets/server_members_panel.dart';
import '../widgets/server_rail.dart';
import '../widgets/server_text_channel.dart';
import '../../../chat/presentation/widgets/screen_source_picker.dart';
import '../widgets/server_voice_room.dart';
import '../widgets/server_games_view.dart';

class ServersView extends StatefulWidget {
  const ServersView({super.key});

  @override
  State<ServersView> createState() => _ServersViewState();
}

class _ServersViewState extends State<ServersView>
    with SingleTickerProviderStateMixin {
  bool get _supportsDesktopGames =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  String? _selectedServerId;
  String? _selectedChannelId;
  int _voiceEpoch = 0;
  bool _isDiscoveryActive = true;
  bool _gamesActive = false;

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
  bool _applyingMeshLeave = false;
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

  StreamSubscription<List<Map<String, dynamic>>>? _channelSyncSub;

  @override
  void initState() {
    super.initState();
    _voiceLocalRenderer.initialize();
    _voicePulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    HardwareKeyboard.instance.addHandler(_voiceShortcut);
    VoiceMeshService.instance.addListener(_onVoiceMesh);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pendingServer = AppDataService.instance.takePendingServerId();
      if (pendingServer != null && pendingServer.isNotEmpty) {
        AppDataService.instance.joinServer(pendingServer);
        _selectServer(pendingServer);
      }
    });
  }

  @override
  void dispose() {
    _channelSyncSub?.cancel();
    _serverSearchDebounce?.cancel();
    HardwareKeyboard.instance.removeHandler(_voiceShortcut);
    VoiceMeshService.instance.removeListener(_onVoiceMesh);
    VoiceMeshService.instance.leaveRoom();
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

  void _onVoiceMesh() {
    if (!mounted) return;
    final mesh = VoiceMeshService.instance;
    final left = mesh.takeUserLeave();
    if (!_applyingMeshLeave &&
        mesh.activeChannelId != null &&
        mesh.isMuted != _isMuted) {
      setState(() => _isMuted = mesh.isMuted);
    }
    if (_applyingMeshLeave || !left) return;
    final servers = AppDataService.instance.getServers();
    final server = _findSelectedServer(servers);
    if (server == null) return;
    final selected = _findSelectedChannel(
      AppDataService.instance.getChannels(server.id),
    );
    if (selected == null || selected.type != 'voice') return;
    _applyingMeshLeave = true;
    _leaveVoiceChannel(server);
    _applyingMeshLeave = false;
  }

  void _openDiscovery() {
    setState(() {
      _isDiscoveryActive = true;
      _selectedServerId = null;
      _selectedChannelId = null;
      _gamesActive = false;
    });
  }

  void _selectServer(String serverId, {String? channelId}) {
    CommunityDesk.instance.pull(serverId);
    _channelSyncSub?.cancel();
    _channelSyncSub = FirestoreService.watchServerChannels(serverId).listen(
      (rawChannels) {
        if (!mounted || rawChannels.isEmpty) return;
        AppDataService.instance.mergeRemoteChannels(serverId, rawChannels);
      },
      onError: (_) {},
    );
    setState(() {
      _selectedServerId = serverId;
      _isDiscoveryActive = false;
      _selectedChannelId = null;
      _gamesActive = false;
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
    final previous = _selectedChannelId;
    if (previous != null && previous != channelId) {
      AppDataService.instance.setChannelDraft(previous, _msgController.text);
    }
    _msgController.value = TextEditingValue(
      text: AppDataService.instance.channelDraft(channelId),
    );
    setState(() {
      _selectedChannelId = channelId;
      _gamesActive = false;
    });
    if (_selectedServerId != null) {
      _lastVisitedChannelPerServer[_selectedServerId!] = channelId;
      final channels = AppDataService.instance.getChannels(_selectedServerId!);
      final ch = _findSelectedChannel(channels);
      if (ch != null && ch.type == 'voice') {
        final u = AppDataService.instance.currentUser;
        final serverId = _selectedServerId!;
        _ensureVoiceMembership(serverId, u.uid).then((_) {
          // Üyelik doğrulanırken kullanıcı başka kanala geçtiyse katılma.
          if (!mounted || _selectedChannelId != ch.id) return null;
          return VoiceMeshService.instance.joinRoom(
            channelId: ch.id,
            uid: u.uid,
            name: u.fullName.isNotEmpty ? u.fullName : u.username,
            avatar: u.profileImageUrl,
            videoStream: _voiceOutgoingVideo,
            muted: _isMuted,
            cameraOn: _isCameraOn,
            screenOn: _isScreenSharing,
          );
        }).catchError((Object e) {
          if (!mounted || e is! VoiceRoomFullException) return;
          showGhostToast(
            context,
            AppL10n.of(context).tr(
              e.toString(),
              'Voice room is full. Up to ${e.maxParticipants} people can join.',
            ),
            type: GhostToastType.warning,
          );
        });
      } else if (VoiceMeshService.instance.activeChannelId != null) {
        VoiceMeshService.instance.leaveRoom();
      }
    }
    // Mark channel as read when user views it
    AppDataService.instance.markChannelAsRead(channelId);
    _scrollToBottom();
  }

  /// LiveKit token worker'ı `server_members` kaydını arar; eksikse SFU
  /// reddedilir ve oda Mesh'e düşer. Ses odasına her girişten önce çağrılır.
  /// Doğrulama başarısız olsa bile katılım Mesh ile sürer.
  Future<bool> _ensureVoiceMembership(String serverId, String uid) {
    final server = AppDataService.instance.getServerById(serverId);
    return FirestoreService.ensureServerMembership(
      serverId: serverId,
      userId: uid,
      ownerId: server?.ownerId ?? '',
    ).timeout(const Duration(seconds: 4), onTimeout: () => false);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _sendMessage() async {
    var text = _msgController.text.trim();
    if (text.isEmpty || _selectedChannelId == null) return;
    final desk = CommunityDesk.instance;
    final serverId = _selectedServerId;
    final meUid = AppDataService.instance.currentUser.uid;
    if (serverId != null &&
        ServerGovernanceService.instance.isTimedOut(serverId, meUid)) {
      final rem =
          ServerGovernanceService.instance.timeoutRemaining(serverId, meUid);
      if (mounted) {
        showGhostToast(
          context,
          'Zaman aşımındasın (${rem.inMinutes + 1} dk kaldı).',
          type: GhostToastType.error,
        );
      }
      return;
    }

    // Slash Komutları (/) yorumla
    if (SlashCommands.isCommand(text)) {
      final cmdResult = SlashCommands.execute(text);
      _msgController.clear();
      if (cmdResult == null) return;
      if (cmdResult.openBurnerMinutes != null) {
        if (mounted) {
          await showBurnerRoomDialog(
            context,
            initialMinutes: cmdResult.openBurnerMinutes!,
          );
        }
        return;
      }
      if (cmdResult.poll != null && serverId != null) {
        final (q, opts) = cmdResult.poll!;
        final err = await AppDataService.instance.sendChannelMessage(
          _selectedChannelId!,
          '📊 Anket: $q',
          threadId: desk.focusThreadId ?? '',
        );
        if (err == null) {
          final msgs =
              AppDataService.instance.getChannelMessages(_selectedChannelId!);
          final msgId = msgs.isNotEmpty
              ? msgs.last.id
              : '${DateTime.now().millisecondsSinceEpoch}';
          await desk.addPoll(
            serverId: serverId,
            messageId: msgId,
            question: q,
            options: opts,
          );
          if (mounted) {
            showGhostToast(context, 'Anket oluşturuldu: $q');
          }
        }
        return;
      }
      if (cmdResult.toastText != null) {
        if (mounted) {
          showGhostToast(context, cmdResult.toastText!);
        }
        return;
      }
      if (cmdResult.messageText == null) return;
      text = cmdResult.messageText!;
    }

    var threadId = desk.focusThreadId ?? '';
    if (serverId != null &&
        desk.kindOf(serverId, _selectedChannelId!) == 'forum' &&
        threadId.isEmpty) {
      threadId = await desk.addThread(
        serverId: serverId,
        channelId: _selectedChannelId!,
        title: text,
        author: AppDataService.instance.currentUser.username,
      );
    }
    final err = await AppDataService.instance.sendChannelMessage(
      _selectedChannelId!,
      text,
      threadId: threadId,
    );
    if (err != null) {
      if (mounted) showGhostToast(context, err, type: GhostToastType.error);
      return;
    }
    _msgController.clear();
    Future.delayed(const Duration(milliseconds: 80), _scrollToBottom);

    // 3. Parti Bot otomatik yanıtlayıcı kontrolü
    if (serverId != null) {
      final botHit = BotApiService.instance.matchAutoReply(serverId, text);
      if (botHit != null) {
        await AppDataService.instance.sendChannelMessage(
          _selectedChannelId!,
          '🤖 [${botHit.botName}] ${botHit.reply}',
          threadId: threadId,
        );
      }
    }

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
    final result = await showDialog<(String, String, String, String)>(
      context: context,
      builder: (ctx) => const CreateChannelDialog(),
    );
    if (result == null) return;
    final (name, channelType, world, kind) = result;
    if (name.isEmpty) return;
    final id = AppDataService.instance
        .createChannel(serverId, name, channelType, world: world);
    if (kind != 'text' && kind != 'voice') {
      await CommunityDesk.instance.setChannelRule(
        serverId: serverId,
        channelId: id,
        kind: kind,
        actor: AppDataService.instance.currentUser.uid,
        asOwner: true,
      );
    }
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
      variant: GhostButtonVariant.danger,
    );
    if (!ok || !mounted) return;
    _leaveVoiceChannel(server);
    AppDataService.instance.leaveServer(server.id);
    _openDiscovery();
  }

  bool _isMemberOf(GhostServer server, GhostUserModel user) =>
      AppDataService.instance
          .getMembers(server.id)
          .any((m) => m.userId == user.uid);

  Timer? _serverSearchDebounce;
  int _serverSearchSeq = 0;
  bool _serverSearchBusy = false;

  /// Keşfet arama kutusu değiştiğinde: yerel filtre anında, uzak (Firestore/
  /// MSSQL) arama kısa bir gecikmeyle çalışır; böylece yerelde yüklü olmayan
  /// sunucular da bulunur.
  void _onServerSearchChanged() {
    setState(() {});
    _serverSearchDebounce?.cancel();
    final query = _searchCtrl.text.trim();
    final seq = ++_serverSearchSeq;
    if (!SearchText.hasQuery(query)) {
      if (_serverSearchBusy) setState(() => _serverSearchBusy = false);
      return;
    }
    _serverSearchDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted || seq != _serverSearchSeq) return;
      setState(() => _serverSearchBusy = true);
      try {
        await AppDataService.instance.searchServersRemote(query);
      } catch (e) {
        debugPrint('[ServersView] uzak sunucu araması başarısız: $e');
      }
      if (!mounted || seq != _serverSearchSeq) return;
      setState(() => _serverSearchBusy = false);
    });
  }

  List<GhostServer> _filteredServers(List<GhostServer> servers) {
    final tokens = SearchText.tokens(_searchCtrl.text);

    List<GhostServer> filteredServers = servers.where((s) {
      if (s.id.startsWith('srv_topluyo_')) return false;
      final matchCat = _selectedCategory == 'Tümü' ||
          _selectedCategory == '🔥 Trendler' ||
          s.category == _selectedCategory;
      if (!matchCat) return false;
      if (tokens.isEmpty) return true;
      return SearchText.matchesAll(tokens, _serverSearchFields(s));
    }).toList();

    if (tokens.isNotEmpty) {
      // Arama varken en alakalı sonuç en üstte olsun.
      final scores = <String, int>{
        for (final s in filteredServers)
          s.id: SearchText.score(tokens,
              primary: [s.name, s.code],
              secondary: [s.description, s.category, ...s.tags]),
      };
      filteredServers.sort((a, b) {
        final c = (scores[b.id] ?? 0).compareTo(scores[a.id] ?? 0);
        if (c != 0) return c;
        return b.memberCount.compareTo(a.memberCount);
      });
      return filteredServers;
    }

    // Hacker News & Topluluk Canlılığı Trend Algoritması Sıralaması
    if (_selectedCategory == '🔥 Trendler' || _selectedCategory == 'Tümü') {
      filteredServers = TrendingAlgorithmService.rankServers(filteredServers);
    }
    return filteredServers;
  }

  static List<String> _serverSearchFields(GhostServer s) =>
      [s.name, s.description, s.code, s.category, ...s.tags];

  // ─────────────────────────────── BUILD METODU ─────────────────────────────

  void _toggleDeafen() {
    setState(() => _isDeafened = !_isDeafened);
    VoiceMeshService.instance.updateLocalMedia(deafened: _isDeafened);
  }

  List<GhostServer> _keptServers(
      List<GhostServer> servers, GhostUserModel user) {
    final data = AppDataService.instance;
    return servers
        .where((s) =>
            _isMemberOf(s, user) ||
            s.ownerId == user.uid ||
            data.isFollowingServer(s.id))
        .toList();
  }

  bool _typingInField() {
    final focus = FocusManager.instance.primaryFocus;
    final context = focus?.context;
    if (context == null) return false;
    return context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _voiceShortcut(KeyEvent event) {
    final data = AppDataService.instance;
    final altSpace = HardwareKeyboard.instance.isAltPressed &&
        event.logicalKey == LogicalKeyboardKey.space;
    if (data.pushToTalk && altSpace && !_typingInField()) {
      if (event is KeyDownEvent && _isMuted) {
        _setVoiceMuted(false);
      } else if (event is KeyUpEvent && !_isMuted) {
        _setVoiceMuted(true);
      }
      return event is KeyDownEvent || event is KeyUpEvent;
    }
    if (event is! KeyDownEvent) return false;
    if (!HardwareKeyboard.instance.isControlPressed ||
        !HardwareKeyboard.instance.isShiftPressed) {
      return false;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyM) {
      _toggleVoiceMic();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyD) {
      _toggleDeafen();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        AppDataService.instance,
        VoiceMeshService.instance,
        AppL10n.instance,
      ]),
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
          _buildServerRail(_keptServers(servers, user)),

          // ORTA / SAĞ ALAN: Ya Keşfet Sayfası, ya da Seçili Sunucu
          Expanded(
            child: _isDiscoveryActive || selectedServer == null
                ? _buildDiscoveryView(servers, user, compact: false)
                : Row(
                    children: [
                      _buildChannelSidebar(
                        selectedServer,
                        channels,
                        user,
                        sidebarWidth,
                        onOpenGames: () => setState(() => _gamesActive = true),
                      ),
                      Expanded(
                        child: _buildContentPanel(
                          selectedServer,
                          selectedChannel,
                          channels,
                          messages,
                          user,
                          onToggleMembers: () => setState(
                              () => _showMembersList = !_showMembersList),
                          allowGames: _supportsDesktopGames,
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
      {VoidCallback? afterSelect, VoidCallback? onOpenGames}) {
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
      onToggleMute: _toggleVoiceMic,
      onToggleDeafen: _toggleDeafen,
      onOpenGames: _supportsDesktopGames ? onOpenGames : null,
      gamesActive: _gamesActive,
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
                  _buildServerRail(_keptServers(servers, user),
                      afterSelect: closeDrawer),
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
    final joined = _keptServers(servers, user);

    if (joined.isEmpty) {
      if (!AppDataService.instance.hasCompletedInitialSync) {
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              SizedBox(height: 14),
              Text('Sunucular eşitleniyor…'),
            ],
          ),
        );
      }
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
      onSearchChanged: _onServerSearchChanged,
      searching: _serverSearchBusy,
      onConnect: _connectWithCode,
      onQuickMeeting: _showQuickMeetingDialog,
      onCreateServer: () => _showCreateServerDialog(context),
      onOpenServer: (s) => _showServerPreview(context, s),
      mine: servers.where((s) => _isMemberOf(s, user)).toList(),
      onOpenMine: (s) => _selectServer(s.id),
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
    bool allowGames = false,
  }) {
    if (allowGames && _gamesActive && server != null) {
      return ServerGamesView(server: server, user: user);
    }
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
              child: noChannels &&
                      !AppDataService.instance.hasCompletedInitialSync
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : noChannels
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
        onAttach: () async {
          final choice = await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('Ekle'),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, 'image'),
                  child: const Text('Görsel'),
                ),
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, 'file'),
                  child: const Text('Dosya (pdf, ofis, zip)'),
                ),
              ],
            ),
          );
          if (choice == null || _selectedChannelId == null) return;
          if (choice == 'image') {
            final file = await MediaService.pickImage();
            if (file == null) return;
            String? uploaded;
            try {
              uploaded = await MediaService.processAndUploadImage(file);
            } on ExplicitContentException catch (e) {
              if (mounted) {
                showGhostToast(context, e.message, type: GhostToastType.error);
              }
              return;
            }
            if (uploaded != null && mounted) {
              final err = await AppDataService.instance.sendChannelMessage(
                _selectedChannelId!,
                '![görsel]($uploaded)',
              );
              if (err != null && mounted) {
                showGhostToast(context, err, type: GhostToastType.error);
              }
              _scrollToBottom();
            } else if (mounted) {
              showGhostToast(context, 'Görsel yüklenemedi.',
                  type: GhostToastType.error);
            }
            return;
          }
          final file = await MediaService.pickAnyFile();
          if (file == null || !mounted) return;
          final uploaded = await MediaService.processAndUploadDocument(file);
          if (uploaded == null) {
            if (mounted) {
              showGhostToast(context, 'Dosya buluta yazılamadı.',
                  type: GhostToastType.error);
            }
            return;
          }
          final name = file.path.split(RegExp(r'[\\/]')).last;
          final err = await AppDataService.instance.sendChannelMessage(
            _selectedChannelId!,
            '[dosya:$name]($uploaded)',
          );
          if (err != null && mounted) {
            showGhostToast(context, err, type: GhostToastType.error);
          }
          _scrollToBottom();
        },
        onCopyCode: () => copyServerCode(context, server.code),
        onToggleMembers: onToggleMembers,
        membersVisible: _showMembersList,
        leading: leading,
        onOpenChannel: _selectChannel,
      );
    }
  }

  // ──────────────────────────── SES & TOPLANTI ODASI (LIVE) ─────────────────

  Future<void> _setVoiceMuted(bool muted) async {
    final serverId = _selectedServerId;
    final channelId = _selectedChannelId;
    if (!muted && serverId != null && channelId != null) {
      final me = AppDataService.instance.currentUser.uid;
      final owner =
          AppDataService.instance.getServerById(serverId)?.ownerId == me;
      if (!CommunityDesk.instance
          .canSpeakOnStage(serverId, channelId, me, owner)) {
        if (mounted) {
          showGhostToast(context, 'Sahnede söz alınca mikrofon açılır.');
        }
        muted = true;
      }
    }
    if (_isMuted == muted) return;
    setState(() => _isMuted = muted);
    // Mikrofon tamamen ses servisine aittir (Mesh'te kendi akışı, SFU'da
    // LiveKit). Burada ikinci bir mikrofon açıp servise vermek, eşlerin
    // göndericisini durdurulmuş eski track'te bırakıyor ve susturmayı
    // kaldırınca kimse sesi duymuyordu.
    await VoiceMeshService.instance.updateLocalMedia(muted: _isMuted);
  }

  /// Ses odasına gönderilecek görüntü: ekran paylaşımı > kamera > yok.
  MediaStream? get _voiceOutgoingVideo => _isScreenSharing
      ? _voiceScreenStream
      : (_isCameraOn ? _voiceLocalStream : null);

  /// SFU'da kamera/ekran LiveKit tarafından açılır; önizleme onun akışını
  /// göstermeli. Build sırasında renderer'a dokunmamak için kare sonrası.
  void _syncVoicePreview() {
    final mesh = VoiceMeshService.instance;
    if (!mesh.isUsingSfu) return;
    final stream = mesh.localPreviewStream;
    if (_voiceLocalRenderer.srcObject?.id == stream?.id) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final latest = VoiceMeshService.instance.localPreviewStream;
      if (_voiceLocalRenderer.srcObject?.id != latest?.id) {
        _voiceLocalRenderer.srcObject = latest;
      }
    });
  }

  Future<void> _toggleVoiceMic() => _setVoiceMuted(!_isMuted);

  /// Servis SFU'dan Mesh'e düştüğünde LiveKit'e ait kamera/ekran kapanmış
  /// olabilir; yerel bayrakları servisin gerçek durumuna eşitle.
  void _reconcileVoiceMediaFlags() {
    final mesh = VoiceMeshService.instance;
    if (mesh.activeChannelId == null) return;
    if (_isCameraOn && !mesh.isCameraOn) _isCameraOn = false;
    if (_isScreenSharing && !mesh.isScreenOn) _isScreenSharing = false;
  }

  Future<void> _toggleVoiceCamera() async {
    _reconcileVoiceMediaFlags();
    if (!VoiceMeshService.instance.videoAllowed) {
      showGhostToast(
        context,
        AppL10n.of(context).tr(
          'Bu odada video kapalı. En fazla ${VoiceRoomPolicy.videoParticipantLimit} kişi kamerayı açabilir.',
          'Video is off in this room. At most ${VoiceRoomPolicy.videoParticipantLimit} people can use a camera.',
        ),
        type: GhostToastType.warning,
      );
      return;
    }
    final mesh = VoiceMeshService.instance;
    if (mesh.isUsingSfu) {
      // SFU: kamerayı LiveKit açar/kapatır; ayrıca getUserMedia ile ikinci
      // kez açmak telefonda kamerayı kilitliyordu.
      final next = !_isCameraOn;
      await mesh.updateLocalMedia(cameraOn: next);
      if (!mounted) return;
      setState(() => _isCameraOn = mesh.isCameraOn);
      _voiceLocalRenderer.srcObject = mesh.localPreviewStream;
      if (next && !mesh.isCameraOn) {
        showGhostToast(context, 'Kameraya erişilemedi',
            type: GhostToastType.error);
      }
      return;
    }
    if (_isCameraOn) {
      for (final t in (_voiceLocalStream?.getVideoTracks() ?? [])) {
        await t.stop();
      }
      await _voiceLocalStream?.dispose();
      _voiceLocalStream = null;
      setState(() {
        _isCameraOn = false;
        if (!_isScreenSharing) {
          _voiceLocalRenderer.srcObject = null;
        }
      });
      await VoiceMeshService.instance.updateLocalMedia(
        videoStream: _isScreenSharing ? _voiceScreenStream : null,
        cameraOn: false,
      );
    } else {
      try {
        final camStream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {'facingMode': 'user'},
        });
        // _voiceLocalStream yalnızca kamera akışıdır (mikrofon servise aittir).
        final old = _voiceLocalStream;
        _voiceLocalStream = camStream;
        if (old != null && !identical(old, camStream)) {
          for (final t in old.getVideoTracks()) {
            await t.stop();
          }
          await old.dispose();
        }
        if (!_isScreenSharing) {
          _voiceLocalRenderer.srcObject = camStream;
        }
        setState(() => _isCameraOn = true);
        await VoiceMeshService.instance.updateLocalMedia(
          videoStream: _isScreenSharing ? _voiceScreenStream : camStream,
          cameraOn: true,
        );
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
    _reconcileVoiceMediaFlags();
    if (!VoiceMeshService.instance.videoAllowed) {
      showGhostToast(
        context,
        AppL10n.of(context).tr(
          'Bu odada ekran paylaşımı kapalı. Video en fazla ${VoiceRoomPolicy.videoParticipantLimit} kişide açık kalır.',
          'Screen share is off in this room. Video stays on for at most ${VoiceRoomPolicy.videoParticipantLimit} people.',
        ),
        type: GhostToastType.warning,
      );
      return;
    }
    final mesh = VoiceMeshService.instance;
    if (mesh.isUsingSfu) {
      // SFU: ekran paylaşımını LiveKit yakalar (Android'de MediaProjection
      // iki kez istenince paylaşım başlamıyordu).
      final next = !_isScreenSharing;
      await mesh.updateLocalMedia(screenOn: next);
      if (!mounted) return;
      setState(() => _isScreenSharing = mesh.isScreenOn);
      _voiceLocalRenderer.srcObject = mesh.localPreviewStream;
      if (next && !mesh.isScreenOn) {
        showGhostToast(context, 'Ekran paylaşımı başlatılamadı',
            type: GhostToastType.error);
      }
      return;
    }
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
      await VoiceMeshService.instance.updateLocalMedia(
        videoStream: _isCameraOn ? _voiceLocalStream : null,
        screenOn: false,
      );
    } else {
      try {
        DesktopCapturerSource? source;
        if (ScreenShareCapture.isDesktop) {
          final sources = await ScreenShareCapture.desktopSources();
          if (!mounted) return;
          if (sources.isNotEmpty) {
            source = await showScreenSourcePicker(context, sources);
            if (source == null || !mounted) return;
          }
        }
        final screen = await ScreenShareCapture.open(source: source);
        if (screen == null || !mounted) return;
        _voiceScreenStream = screen;
        _voiceLocalRenderer.srcObject = screen;
        setState(() => _isScreenSharing = true);
        await VoiceMeshService.instance.updateLocalMedia(
          videoStream: screen,
          screenOn: true,
        );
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
          final msg =
              e is StateError ? e.message : 'Ekran paylaşımı başlatılamadı';
          showGhostToast(context, msg, type: GhostToastType.error);
        }
      }
    }
  }

  void _leaveVoiceChannel(GhostServer server) {
    _voiceEpoch++;
    final channels = AppDataService.instance.getChannels(server.id);
    String? textId;
    for (final channel in channels) {
      if (channel.type == 'text') {
        textId = channel.id;
        break;
      }
    }
    setState(() {
      _isCameraOn = false;
      _isScreenSharing = false;
      _selectedChannelId = textId;
      if (textId != null && _selectedServerId != null) {
        _lastVisitedChannelPerServer[_selectedServerId!] = textId;
      }
    });
    _voiceLocalStream?.dispose();
    _voiceLocalStream = null;
    _voiceScreenStream?.dispose();
    _voiceScreenStream = null;
    _voiceLocalRenderer.srcObject = null;
    VoiceMeshService.instance.leaveRoom();
    if (textId != null) {
      AppDataService.instance.markChannelAsRead(textId);
    }
  }

  Widget _buildVoiceMeetingRoom(
    GhostChannel channel,
    GhostUserModel user,
    GhostServer server, {
    Widget? leading,
    required VoidCallback onToggleMembers,
  }) {
    final mesh = VoiceMeshService.instance;
    final epoch = _voiceEpoch;
    if (mesh.activeChannelId != channel.id && mesh.joiningId != channel.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted ||
            epoch != _voiceEpoch ||
            _selectedChannelId != channel.id) {
          return;
        }
        try {
          // LiveKit token worker'ı üyelik kaydını arar; eksikse SFU reddedilir.
          await _ensureVoiceMembership(server.id, user.uid);
          if (!mounted ||
              epoch != _voiceEpoch ||
              _selectedChannelId != channel.id) {
            return;
          }
          await VoiceMeshService.instance.joinRoom(
            channelId: channel.id,
            uid: user.uid,
            name: user.fullName.isNotEmpty ? user.fullName : user.username,
            avatar: user.profileImageUrl,
            videoStream: _voiceOutgoingVideo,
            muted: _isMuted,
            cameraOn: _isCameraOn,
            screenOn: _isScreenSharing,
          );
        } on VoiceRoomFullException catch (e) {
          if (!mounted) return;
          showGhostToast(
            context,
            AppL10n.of(context).tr(
              e.toString(),
              'Voice room is full. Up to ${e.maxParticipants} people can join.',
            ),
            type: GhostToastType.warning,
          );
          _leaveVoiceChannel(server);
        }
      });
    }

    _syncVoicePreview();
    // SFU'dan Mesh'e düşülürse LiveKit'e ait kamera/ekran kapanır; düğmeler
    // servisin gerçek durumunu göstermeli.
    final inRoom = mesh.activeChannelId == channel.id;
    final cameraOn = _isCameraOn && (!inRoom || mesh.isCameraOn);
    final screenOn = _isScreenSharing && (!inRoom || mesh.isScreenOn);

    return ServerVoiceRoom(
      server: server,
      channel: channel,
      user: user,
      localRenderer: _voiceLocalRenderer,
      remotePeers: VoiceMeshService.instance.peers,
      pulse: _voicePulseController,
      isMuted: _isMuted,
      isDeafened: _isDeafened,
      isCameraOn: cameraOn,
      isScreenSharing: screenOn,
      membersVisible: _showMembersList,
      onToggleMic: _toggleVoiceMic,
      onToggleDeafen: _toggleDeafen,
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
