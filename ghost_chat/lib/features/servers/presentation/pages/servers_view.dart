import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/algorithms/trending_algorithm_service.dart';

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
                id: '', serverId: '', name: 'sohbet', type: 'text', position: 0),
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

  void _connectWithCode() {
    final query = _meetingCodeCtrl.text.trim();
    if (query.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lütfen geçerli bir toplantı veya sunucu kodu girin.'),
          backgroundColor: AppColors.errorColor,
        ),
      );
      return;
    }

    final data = AppDataService.instance;
    final server = data.joinServerByCode(query);

    if (server != null) {
      _selectServer(server.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Text(server.iconEmoji, style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${server.name} sunucusuna başarıyla bağlanıldı!'),
              ),
            ],
          ),
          backgroundColor: AppColors.primaryNeonPurple,
        ),
      );
    } else {
      // Bulunamazsa kullanıcıya anlık toplantı odası başlatma öner
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceColor,
          title: Row(
            children: [
              Icon(Icons.video_call_rounded, color: AppColors.lightNeonPurple),
              SizedBox(width: 8),
              Text('Toplantı Odası', style: TextStyle(color: Colors.white)),
            ],
          ),
          content: Text(
            '"$query" koduna sahip bir sunucu bulunamadı.\nBu kod ile anında yeni bir Toplantı & Ses Odası başlatmak ister misiniz?',
            style: TextStyle(color: AppColors.secondaryText),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('İptal',
                  style: TextStyle(color: AppColors.hintText)),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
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
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryNeonPurple,
              ),
              child: const Text('Odayı Başlat'),
            ),
          ],
        ),
      );
    }
  }

  void _showQuickMeetingDialog() {
    final generatedCode = AppDataService.generateMeetingCode();
    final nameCtrl =
        TextEditingController(text: 'Anlık Toplantı #${generatedCode.substring(0, 3)}');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        title: const Row(
          children: [
            Icon(Icons.bolt_rounded, color: Colors.amber),
            SizedBox(width: 8),
            Text('Hızlı Toplantı Başlat',
                style: TextStyle(color: Colors.white)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Oda Adı',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: nameCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.meeting_room, color: AppColors.hintText),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Toplantı Katılım Kodu (Arkadaşlarınızla Paylaşın):',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.darkGray,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.5)),
              ),
              child: Row(
                children: [
                  Icon(Icons.key, color: AppColors.primaryNeonPurple, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    generatedCode,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                      fontSize: 16,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 18, color: Colors.white70),
                    tooltip: 'Kodu Kopyala',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: generatedCode));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Kod kopyalandı: $generatedCode'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('İptal', style: TextStyle(color: AppColors.hintText)),
          ),
          ElevatedButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              AppDataService.instance.createServer(
                name,
                '⚡',
                'Hızlı toplantı odası',
                code: generatedCode,
                category: 'Topluluk',
              );
              Navigator.pop(ctx);
              final server =
                  AppDataService.instance.getServerByCode(generatedCode);
              if (server != null) {
                _selectServer(server.id);
                // Ses odasına otomatik geç
                final channels =
                    AppDataService.instance.getChannels(server.id);
                final voiceCh = channels.firstWhere(
                  (c) => c.type == 'voice',
                  orElse: () => channels.first,
                );
                _selectChannel(voiceCh.id);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNeonPurple,
            ),
            child: const Text('Başlat ve Katıl'),
          ),
        ],
      ),
    );
  }

  void _showCreateServerDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String selectedEmoji = '👾';
    String selectedCat = 'Oyun';
    const emojis = [
      '🎮', '🎵', '📚', '💻', '🎨', '🏠',
      '⚡', '👾', '🌍', '🎯', '🔥', '🚀',
      '💖', '🐐', '🎖️', '🧠', '🛡️', '🤖',
    ];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          backgroundColor: AppColors.surfaceColor,
          title: Row(
            children: [
              Icon(Icons.add_circle_outline_rounded,
                  color: AppColors.lightNeonPurple),
              SizedBox(width: 8),
              Text('Yeni Topluluk & Sunucu Kur',
                  style: TextStyle(color: Colors.white, fontSize: 18)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sunucu İkonu',
                      style: TextStyle(
                          color: AppColors.secondaryText, fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: emojis.map((e) {
                      final sel = e == selectedEmoji;
                      return GestureDetector(
                        onTap: () => setDs(() => selectedEmoji = e),
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: sel
                                ? AppColors.primaryNeonPurple.withOpacity(0.35)
                                : AppColors.darkGray,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: sel
                                  ? AppColors.primaryNeonPurple
                                  : AppColors.lightGray,
                              width: sel ? 2 : 1,
                            ),
                          ),
                          child: Center(
                            child:
                                Text(e, style: const TextStyle(fontSize: 22)),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Sunucu / Topluluk Adı',
                      labelStyle: TextStyle(color: AppColors.hintText),
                      prefixIcon:
                          Icon(Icons.dns_rounded, color: AppColors.hintText),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedCat,
                    dropdownColor: AppColors.darkGray,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Kategori',
                      labelStyle: TextStyle(color: AppColors.hintText),
                    ),
                    items: _categories
                        .where((c) => c != 'Tümü')
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDs(() => selectedCat = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    style: const TextStyle(color: Colors.white),
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Açıklama (isteğe bağlı)',
                      labelStyle: TextStyle(color: AppColors.hintText),
                      prefixIcon: Icon(Icons.description_outlined,
                          color: AppColors.hintText),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('İptal',
                  style: TextStyle(color: AppColors.hintText)),
            ),
            ElevatedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                AppDataService.instance.createServer(
                  name,
                  selectedEmoji,
                  descCtrl.text,
                  category: selectedCat,
                );
                Navigator.pop(ctx);
                final servers = AppDataService.instance.getServers();
                if (servers.isNotEmpty) {
                  _selectServer(servers.last.id);
                }
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryNeonPurple),
              child: const Text('Oluştur'),
            ),
          ],
        ),
      ),
    );
  }

  void _showCreateChannelDialog(BuildContext context, String serverId) {
    final nameCtrl = TextEditingController();
    String channelType = 'text';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          backgroundColor: AppColors.surfaceColor,
          title: Row(
            children: [
              Icon(Icons.add_circle_outline_rounded,
                  color: AppColors.lightNeonPurple),
              SizedBox(width: 8),
              Text('Kanal Oluştur', style: TextStyle(color: Colors.white)),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Kanal Adı',
                    labelStyle: TextStyle(color: AppColors.hintText),
                    prefixIcon: Icon(Icons.tag, color: AppColors.hintText),
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  value: channelType,
                  dropdownColor: AppColors.darkGray,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Kanal Türü',
                    labelStyle: TextStyle(color: AppColors.hintText),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'text', child: Text('Metin Kanalı (#)')),
                    DropdownMenuItem(
                        value: 'voice', child: Text('Ses & Toplantı Odası (🔊)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDs(() => channelType = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('İptal',
                  style: TextStyle(color: AppColors.hintText)),
            ),
            ElevatedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                AppDataService.instance
                    .createChannel(serverId, name, channelType);
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryNeonPurple),
              child: const Text('Oluştur'),
            ),
          ],
        ),
      ),
    );
  }

  void _showServerPreview(BuildContext context, GhostServer server) {
    final user = AppDataService.instance.currentUser;
    final isMember = AppDataService.instance
        .getMembers(server.id)
        .any((m) => m.userId == user.uid);
    final channels = AppDataService.instance.getChannels(server.id);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: AppColors.darkGray,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.primaryNeonPurple.withOpacity(0.5),
                    ),
                  ),
                  child: Center(
                    child: Text(server.iconEmoji,
                        style: const TextStyle(fontSize: 32)),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              server.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          if (server.isVerified) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.verified_rounded,
                                color: Colors.blueAccent, size: 18),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primaryNeonPurple.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              server.category,
                              style: TextStyle(
                                color: AppColors.lightNeonPurple,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '● ${server.onlineCount} Çevrimiçi',
                            style: const TextStyle(
                              color: AppColors.successColor,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              server.description.isNotEmpty
                  ? server.description
                  : 'Bu topluluk için henüz detaylı bir açıklama eklenmedi.',
              style: TextStyle(
                  color: AppColors.secondaryText, fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 14),
            // Kod Alanı
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.darkGray,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Text('Toplantı / Katılım Kodu: ',
                      style: TextStyle(
                          color: AppColors.hintText, fontSize: 12)),
                  Text(
                    server.code,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 16, color: Colors.white70),
                    tooltip: 'Kodu Kopyala',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: server.code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Kod kopyalandı: ${server.code}'),
                          duration: const Duration(seconds: 1),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Mevcut Kanallar (${channels.length}):',
              style: TextStyle(
                  color: AppColors.hintText,
                  fontSize: 12,
                  fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: channels
                  .map(
                    (c) => Chip(
                      backgroundColor: AppColors.darkGray,
                      avatar: Icon(
                        c.type == 'voice' ? Icons.volume_up : Icons.tag,
                        size: 14,
                        color: AppColors.primaryNeonPurple,
                      ),
                      label: Text(
                        c.name,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  if (!isMember) {
                    AppDataService.instance.joinServer(server.id);
                  }
                  _selectServer(server.id);
                },
                icon: Icon(
                    isMember ? Icons.login_rounded : Icons.group_add_rounded),
                label: Text(
                  isMember ? 'Sunucuya Gir' : 'Topluluğa Katıl ve Gir',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryNeonPurple,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
            final isDesktop = constraints.maxWidth >= 850;

            if (isDesktop) {
              return _buildDesktopLayout(servers, user);
            } else {
              return _buildMobileLayout(servers, user);
            }
          },
        );
      },
    );
  }

  // ────────────────────────────── DESKTOP DÜZENİ ────────────────────────────

  Widget _buildDesktopLayout(List<GhostServer> servers, GhostUserModel user) {
    GhostServer? selectedServer;
    if (_selectedServerId != null && !_isDiscoveryActive) {
      try {
        selectedServer =
            servers.firstWhere((s) => s.id == _selectedServerId);
      } catch (_) {
        selectedServer = null;
      }
    }

    final channels = selectedServer != null
        ? AppDataService.instance.getChannels(selectedServer.id)
        : <GhostChannel>[];

    GhostChannel? selectedChannel;
    if (_selectedChannelId != null && selectedServer != null) {
      try {
        selectedChannel =
            channels.firstWhere((c) => c.id == _selectedChannelId);
      } catch (_) {
        selectedChannel = null;
      }
    }

    final messages = _selectedChannelId != null
        ? AppDataService.instance.getChannelMessages(_selectedChannelId!)
        : <GhostChannelMessage>[];

    final isMember = selectedServer != null &&
        AppDataService.instance
            .getMembers(selectedServer.id)
            .any((m) => m.userId == user.uid);

    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      body: Row(
        children: [
          // SOL RAY: Sunucu İkonları & Keşfet Butonu (72px)
          _buildServerListRail(servers, user),

          // ORTA / SAĞ ALAN: Ya Keşfet Sayfası, ya da Seçili Sunucu
          Expanded(
            child: _isDiscoveryActive || selectedServer == null
                ? _buildDiscoveryView(servers, user)
                : Row(
                    children: [
                      // Kanal Listesi Paneli (240px)
                      _buildChannelPanel(
                          selectedServer, channels, isMember, user),

                      // Mesaj / Ses Odası Alanı
                      Expanded(
                        child: _buildContentPanel(
                          selectedServer,
                          selectedChannel,
                          messages,
                          user,
                        ),
                      ),

                      // Üyeler Yan Çubuğu (İsteğe bağlı)
                      if (_showMembersList)
                        _buildMembersPanel(selectedServer),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  // ────────────────────────────── MOBİL DÜZENİ ──────────────────────────────

  Widget _buildMobileLayout(List<GhostServer> servers, GhostUserModel user) {
    // Eğer bir sunucu seçiliyse, mobil için tam ekran sunucu görünümü göster
    if (!_isDiscoveryActive && _selectedServerId != null) {
      GhostServer? selectedServer;
      try {
        selectedServer =
            servers.firstWhere((s) => s.id == _selectedServerId);
      } catch (_) {
        selectedServer = null;
      }

      if (selectedServer != null) {
        final channels =
            AppDataService.instance.getChannels(selectedServer.id);
        GhostChannel? selectedChannel;
        if (_selectedChannelId != null) {
          try {
            selectedChannel =
                channels.firstWhere((c) => c.id == _selectedChannelId);
          } catch (_) {
            selectedChannel = null;
          }
        }
        final messages = _selectedChannelId != null
            ? AppDataService.instance.getChannelMessages(_selectedChannelId!)
            : <GhostChannelMessage>[];

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          appBar: AppBar(
            backgroundColor: AppColors.surfaceColor,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: _openDiscovery,
              tooltip: 'Topluluklara Dön',
            ),
            title: Row(
              children: [
                Text(selectedServer.iconEmoji,
                    style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedServer.name,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Kod: ${selectedServer.code}',
                        style: TextStyle(
                            fontSize: 11, color: AppColors.hintText),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.tag, color: Colors.white70),
                tooltip: 'Kanalları Değiştir',
                onPressed: () => _showMobileChannelPicker(
                    context, selectedServer!, channels),
              ),
              IconButton(
                icon: const Icon(Icons.share_outlined, color: Colors.white70),
                tooltip: 'Kodu Kopyala',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: selectedServer!.code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Kod kopyalandı: ${selectedServer.code}'),
                    ),
                  );
                },
              ),
            ],
          ),
          body: _buildContentPanel(
            selectedServer,
            selectedChannel,
            messages,
            user,
          ),
        );
      }
    }

    // Mobil Keşfet Sayfası
    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // Mobil Üst Sekme: Keşfet / Katıldıklarım
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.darkGray,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _mobileTab = 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: _mobileTab == 0
                              ? AppColors.primaryNeonPurple
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Center(
                          child: Text(
                            '🌐 Toplulukları Keşfet',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _mobileTab = 1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: _mobileTab == 1
                              ? AppColors.primaryNeonPurple
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: Text(
                            '🛡️ Sunucularım (${servers.where((s) => AppDataService.instance.getMembers(s.id).any((m) => m.userId == user.uid)).length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: _mobileTab == 0
                  ? _buildDiscoveryView(servers, user)
                  : _buildMobileJoinedServersList(servers, user),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileJoinedServersList(
      List<GhostServer> servers, GhostUserModel user) {
    final joined = servers
        .where((s) => AppDataService.instance
            .getMembers(s.id)
            .any((m) => m.userId == user.uid))
        .toList();

    if (joined.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.group_off_rounded,
                  size: 60, color: AppColors.hintText),
              const SizedBox(height: 14),
              const Text(
                'Henüz bir sunucuya katılmadınız',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Keşfet sekmesinden popüler topluluklara göz atabilir veya kod ile anında bağlanabilirsiniz.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => setState(() => _mobileTab = 0),
                icon: const Icon(Icons.explore),
                label: const Text('Toplulukları Keşfet'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryNeonPurple),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: joined.length,
      itemBuilder: (context, index) {
        final s = joined[index];
        return Card(
          color: AppColors.surfaceColor,
          margin: const EdgeInsets.only(bottom: 10),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.darkGray,
              child: Text(s.iconEmoji, style: const TextStyle(fontSize: 22)),
            ),
            title: Text(
              s.name,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'Kod: ${s.code} • ${s.category}',
              style: TextStyle(color: AppColors.hintText, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right, color: Colors.white54),
            onTap: () => _selectServer(s.id),
          ),
        );
      },
    );
  }

  void _showMobileChannelPicker(BuildContext context, GhostServer server,
      List<GhostChannel> channels) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(server.iconEmoji, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Text(
                  server.name,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(Icons.add, color: AppColors.primaryNeonPurple),
                  tooltip: 'Kanal Ekle',
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showCreateChannelDialog(context, server.id);
                  },
                ),
              ],
            ),
            Divider(color: AppColors.lightGray),
            ...channels.map((ch) {
              final isSel = ch.id == _selectedChannelId;
              final isVoice = ch.type == 'voice';
              return ListTile(
                leading: Icon(
                  isVoice ? Icons.volume_up : Icons.tag,
                  color: isSel
                      ? AppColors.primaryNeonPurple
                      : AppColors.secondaryText,
                ),
                title: Text(
                  ch.name,
                  style: TextStyle(
                    color: isSel ? Colors.white : AppColors.secondaryText,
                    fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                trailing: isVoice
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.primaryNeonPurple.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('SES',
                            style: TextStyle(
                                color: AppColors.lightNeonPurple, fontSize: 10)),
                      )
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  _selectChannel(ch.id);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  // ──────────────────────────── TOPLUYO DISCOVERY ───────────────────────────
  // Ekran görüntüsündeki gibi Toplantı Kodu Kutusu ve Topluluklar Izgarası
  Widget _buildDiscoveryView(List<GhostServer> servers, GhostUserModel user) {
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

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // ── 1. TOPLANTI KODU İLE BAĞLAN KUTUSU ──────────────────────────
              const Text(
                'Toplantı kodu ile bağlan',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 12),

              Container(
                constraints: const BoxConstraints(maxWidth: 480),
                decoration: BoxDecoration(
                  color: AppColors.surfaceColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.lightGray.withOpacity(0.6),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _meetingCodeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                        decoration: InputDecoration(
                          hintText: '1C7-C05D-DA0',
                          hintStyle: TextStyle(
                            color: AppColors.hintText,
                            letterSpacing: 1.5,
                          ),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          prefixIcon: Icon(
                            Icons.vpn_key_rounded,
                            color: AppColors.primaryNeonPurple,
                            size: 20,
                          ),
                        ),
                        onSubmitted: (_) => _connectWithCode(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // "Bağlan" Butonu (Ekran görüntüsündeki gibi fuşya/mor degrade)
                    Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFFE91E63), // Vibrant pink
                            Color(0xFF9C27B0), // Purple
                          ],
                        ),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFE91E63).withOpacity(0.4),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: ElevatedButton(
                        onPressed: _connectWithCode,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: const Text(
                          'Bağlan',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Hızlı Aksiyon Butonları
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _showQuickMeetingDialog,
                    icon: const Icon(Icons.bolt, color: Colors.amber, size: 18),
                    label: const Text('Hızlı Toplantı Başlat'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                          color: Colors.amber.withOpacity(0.5), width: 1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showCreateServerDialog(context),
                    icon: Icon(Icons.add_circle,
                        color: AppColors.lightNeonPurple, size: 18),
                    label: const Text('Yeni Sunucu Kur'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                          color: AppColors.primaryNeonPurple.withOpacity(0.5),
                          width: 1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 28),

              // ── 2. ARAMA VE KATEGORİ FİLTRELERİ ─────────────────────────────
              Container(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Column(
                  children: [
                    // Arama Çubuğu
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'Topluluk veya sunucu ara...',
                        hintStyle: TextStyle(color: AppColors.hintText),
                        filled: true,
                        fillColor: AppColors.surfaceColor,
                        prefixIcon: Icon(Icons.search_rounded,
                            color: AppColors.hintText),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear,
                                    color: Colors.white54),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                              color: AppColors.lightGray.withOpacity(0.4)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                              color: AppColors.lightGray.withOpacity(0.4)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Kategori Çipleri
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _categories.map((cat) {
                          final isSel = cat == _selectedCategory;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(cat),
                              selected: isSel,
                              onSelected: (_) =>
                                  setState(() => _selectedCategory = cat),
                              selectedColor: AppColors.primaryNeonPurple,
                              backgroundColor: AppColors.surfaceColor,
                              labelStyle: TextStyle(
                                color: isSel ? Colors.white : AppColors.secondaryText,
                                fontWeight: isSel
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                              side: BorderSide(
                                color: isSel
                                    ? AppColors.primaryNeonPurple
                                    : AppColors.lightGray.withOpacity(0.3),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // ── 3. TOPLULUK KARTLARI IZGARASI ──────────────────────────────
              if (filteredServers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Column(
                    children: [
                      Icon(Icons.search_off_rounded,
                          size: 50, color: AppColors.hintText),
                      const SizedBox(height: 12),
                      const Text(
                        'Eşleşen topluluk bulunamadı',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '"$_selectedCategory" kategorisinde veya arama teriminizle sunucu bulunamadı.',
                        style: TextStyle(
                            color: AppColors.secondaryText, fontSize: 13),
                      ),
                    ],
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    // Genişliğe göre sütun sayısı: < 600 -> 1, < 950 -> 2, >= 950 -> 3
                    final width = constraints.maxWidth;
                    final crossAxisCount = width < 600
                        ? 1
                        : width < 950
                            ? 2
                            : 3;

                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        childAspectRatio: crossAxisCount == 1 ? 3.0 : 2.5,
                      ),
                      itemCount: filteredServers.length,
                      itemBuilder: (context, index) {
                        final s = filteredServers[index];
                        return _buildCommunityCard(s, user);
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Ekran görüntüsündeki Topluyo Kart Tasarımı
  Widget _buildCommunityCard(GhostServer server, GhostUserModel user) {
    final isMember = AppDataService.instance
        .getMembers(server.id)
        .any((m) => m.userId == user.uid);

    return InkWell(
      onTap: () => _showServerPreview(context, server),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1C22), // Koyu Discord/Topluyo arka planı
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Colors.white.withOpacity(0.06),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.25),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Sunucu Logosu / Avatarı (Ekran görüntüsündeki gibi)
            _buildTopluyoAvatar(server),
            const SizedBox(width: 12),

            // Bilgiler
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Başlık & Onay Rozeti
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          server.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (server.isVerified) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.verified,
                            color: Color(0xFF3897F0), size: 14),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),

                  // Açıklama (Ekran görüntüsündeki gibi tek/çift satır)
                  Text(
                    server.description.isNotEmpty
                        ? server.description
                        : 'Ghost Chat Topluluğu',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.65),
                      fontSize: 12,
                      height: 1.25,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 5),

                  // Çevrimiçi Rozeti (Ekran görüntüsündeki gibi: pembe/yeşil nokta + X Çevrimiçi)
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFF2D55), // Pembe çevrimiçi noktası
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${server.onlineCount} Çevrimiçi',
                        style: const TextStyle(
                          color: Color(0xFFFF2D55),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '• ${server.code}',
                        style: TextStyle(
                          color: AppColors.hintText,
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (isMember) ...[
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.successColor.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'ÜYESİN',
                            style: TextStyle(
                              color: AppColors.successColor,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopluyoAvatar(GhostServer server) {
    final nameLower = server.name.toLowerCase();

    if (nameLower.contains('destek')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFFD81B60),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Center(
          child: Text(
            '=)',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      );
    }

    if (nameLower.contains('ekip')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF261214),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.red.withOpacity(0.5)),
        ),
        child: const Center(
          child: Text(
            '♈',
            style: TextStyle(
              color: Colors.redAccent,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    }

    if (nameLower.contains('zeitnot')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF37474F),
          border: Border.all(color: Colors.white38, width: 1.5),
        ),
        child: const Center(
          child: Icon(Icons.person, color: Colors.white70, size: 30),
        ),
      );
    }

    if (nameLower.contains('zuuks')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFFD32F2F),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Center(
          child: Text(
            'zuuks',
            style: TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w900,
              fontStyle: FontStyle.italic,
              letterSpacing: -0.5,
            ),
          ),
        ),
      );
    }

    if (nameLower.contains('inoma')) {
      return Container(
        width: 52,
        height: 52,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [Color(0xFFFF9800), Color(0xFFE65100), Color(0xFF212121)],
          ),
        ),
        child: const Center(
          child: Icon(Icons.flash_on_rounded, color: Colors.white, size: 26),
        ),
      );
    }

    if (nameLower.contains('sancak')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF4E342E),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFFB300), width: 1.5),
        ),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('SANCAK',
                  style: TextStyle(
                      color: Color(0xFFFFB300),
                      fontSize: 8,
                      fontWeight: FontWeight.w900)),
              Text('RP',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      );
    }

    if (nameLower.contains('minecraft')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF6D4C41),
          borderRadius: BorderRadius.circular(14),
          border: const Border(
            top: BorderSide(color: Color(0xFF43A047), width: 12),
          ),
        ),
        child: const Center(
          child:
              Icon(Icons.view_in_ar_rounded, color: Colors.white70, size: 20),
        ),
      );
    }

    if (nameLower.contains('bot')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFFE91E63),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Center(
          child: Icon(Icons.smart_toy_rounded, color: Colors.white, size: 28),
        ),
      );
    }

    if (nameLower.contains('umay')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.redAccent.withOpacity(0.6)),
        ),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('🌙', style: TextStyle(fontSize: 14)),
              Text('UMAY',
                  style: TextStyle(
                      color: Colors.redAccent,
                      fontSize: 8,
                      fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      );
    }

    if (nameLower.contains('nosland')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF00E5FF), Color(0xFFFF1744)],
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Center(
          child: Text('NOS',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w900)),
        ),
      );
    }

    if (nameLower.contains('bilgi')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFFE91E63),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('BİLGİ',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 8,
                      fontWeight: FontWeight.bold)),
              Text('!?',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w900)),
            ],
          ),
        ),
      );
    }

    if (nameLower.contains('erol')) {
      return Container(
        width: 52,
        height: 52,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFF1E1E1E),
        ),
        child: const Center(
          child: Text('AE',
              style: TextStyle(
                  color: Colors.redAccent,
                  fontSize: 16,
                  fontWeight: FontWeight.w900)),
        ),
      );
    }

    if (nameLower.contains('katrix')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white24),
        ),
        child: const Center(
          child: Text('K',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900)),
        ),
      );
    }

    if (nameLower.contains('blackops') || nameLower.contains('cod')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF263238),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.orangeAccent),
        ),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('RANKED',
                  style: TextStyle(
                      color: Colors.orangeAccent,
                      fontSize: 7,
                      fontWeight: FontWeight.bold)),
              Text('BO6',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w900)),
            ],
          ),
        ),
      );
    }

    if (nameLower.contains('spaceescape')) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Center(
          child:
              Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 24),
        ),
      );
    }

    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primaryNeonPurple.withOpacity(0.7),
            const Color(0xFF2B2D38),
          ],
        ),
        border: Border.all(
          color: Colors.white.withOpacity(0.12),
          width: 1,
        ),
      ),
      child: Center(
        child: Text(
          server.iconEmoji,
          style: const TextStyle(fontSize: 26),
        ),
      ),
    );
  }

  // ────────────────────────── SOL SUNUCU RAYI (DESKTOP) ─────────────────────

  Widget _buildServerListRail(List<GhostServer> servers, GhostUserModel user) {
    return Container(
      width: 72,
      decoration: BoxDecoration(
        color: AppColors.darkGray,
        border: Border(
          right: BorderSide(color: AppColors.lightGray, width: 1),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          // Toplulukları Keşfet Butonu (Pusula İkonu)
          Tooltip(
            message: 'Toplulukları Keşfet',
            child: InkWell(
              onTap: _openDiscovery,
              borderRadius: BorderRadius.circular(16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: _isDiscoveryActive ? AppColors.neonGradient : null,
                  color: _isDiscoveryActive
                      ? null
                      : AppColors.surfaceColor,
                  borderRadius: BorderRadius.circular(
                      _isDiscoveryActive ? 16 : 24),
                  boxShadow: _isDiscoveryActive
                      ? [
                          BoxShadow(
                            color: AppColors.primaryNeonPurple.withOpacity(0.5),
                            blurRadius: 10,
                          ),
                        ]
                      : null,
                ),
                child: const Icon(
                  Icons.explore_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Divider(
            color: AppColors.lightGray,
            height: 1,
            indent: 12,
            endIndent: 12,
          ),
          const SizedBox(height: 8),

          // Katılınan ve kayıtlı sunucular
          Expanded(
            child: ListView.builder(
              itemCount: servers.length,
              itemBuilder: (context, index) {
                final s = servers[index];
                final isSelected =
                    !_isDiscoveryActive && s.id == _selectedServerId;
                return _buildServerRailIcon(s, isSelected);
              },
            ),
          ),

          // Sunucu Ekle butonu
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Tooltip(
              message: 'Sunucu Kur',
              child: InkWell(
                onTap: () => _showCreateServerDialog(context),
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.mediumGray,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.lightGray.withOpacity(0.6),
                    ),
                  ),
                  child: const Icon(Icons.add_rounded,
                      color: AppColors.successColor, size: 26),
                ),
              ),
            ),
          ),

          // Kod ile Katıl Butonu
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Tooltip(
              message: 'Toplantı Kodu ile Katıl',
              child: InkWell(
                onTap: _openDiscovery,
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.mediumGray,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.lightGray.withOpacity(0.6),
                    ),
                  ),
                  child: Icon(Icons.vpn_key_rounded,
                      color: AppColors.primaryNeonPurple, size: 22),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerRailIcon(GhostServer server, bool isSelected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tooltip(
        message: '${server.name} (${server.code})',
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            if (isSelected)
              Positioned(
                left: 0,
                child: Container(
                  width: 4,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primaryNeonPurple,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: InkWell(
                onTap: () => _selectServer(server.id),
                borderRadius: BorderRadius.circular(isSelected ? 16 : 24),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.primaryNeonPurple.withOpacity(0.35)
                        : AppColors.mediumGray,
                    borderRadius: BorderRadius.circular(isSelected ? 16 : 24),
                    border: isSelected
                        ? Border.all(
                            color: AppColors.primaryNeonPurple, width: 2)
                        : Border.all(
                            color: AppColors.lightGray.withOpacity(0.4)),
                  ),
                  child: Center(
                    child: Text(server.iconEmoji,
                        style: const TextStyle(fontSize: 22)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ──────────────────────────── KANAL LİSTESİ PANELİ ─────────────────────────

  Widget _buildChannelPanel(GhostServer server, List<GhostChannel> channels,
      bool isMember, GhostUserModel user) {
    final textChannels = channels.where((c) => c.type == 'text').toList();
    final voiceChannels = channels.where((c) => c.type == 'voice').toList();
    final isOwner = server.ownerId == user.uid;

    return Container(
      width: 240,
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        border: Border(
          right: BorderSide(color: AppColors.lightGray, width: 1),
        ),
      ),
      child: Column(
        children: [
          // Sunucu Başlığı & Menü
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppColors.lightGray, width: 1),
              ),
            ),
            child: Row(
              children: [
                Text(server.iconEmoji, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        server.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Kod: ${server.code}',
                        style: TextStyle(
                          color: AppColors.hintText,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                // Madde 5: Sunucunun adı sol üste sabitlenip paylaş butonu ise içinde yer almalı
                Tooltip(
                  message: 'Sunucu Davet Kodunu Paylaş (${server.code})',
                  child: InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: server.code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Row(
                            children: [
                              const Icon(Icons.share, color: Colors.white, size: 16),
                              const SizedBox(width: 8),
                              Text(
                                  '${server.name} davet kodu kopyalandı: ${server.code}'),
                            ],
                          ),
                          backgroundColor: AppColors.primaryNeonPurple,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primaryNeonPurple.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: AppColors.primaryNeonPurple
                                .withOpacity(0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.share_rounded,
                              color: AppColors.lightNeonPurple, size: 13),
                          SizedBox(width: 3),
                          Text('Paylaş',
                              style: TextStyle(
                                  color: AppColors.lightNeonPurple,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert,
                      color: Colors.white70, size: 20),
                  color: AppColors.darkGray,
                  onSelected: (val) {
                    if (val == 'settings') {
                      _showServerSettingsDialog(context, server);
                    } else if (val == 'copy_code') {
                      Clipboard.setData(ClipboardData(text: server.code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Kod kopyalandı: ${server.code}'),
                        ),
                      );
                    } else if (val == 'leave') {
                      AppDataService.instance.leaveServer(server.id);
                      _openDiscovery();
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'copy_code',
                      child: Row(
                        children: [
                          const Icon(Icons.copy, size: 16, color: Colors.white70),
                          const SizedBox(width: 8),
                          Text('Kodu Kopyala (${server.code})',
                              style: const TextStyle(color: Colors.white)),
                        ],
                      ),
                    ),
                    if (isOwner)
                      const PopupMenuItem(
                        value: 'settings',
                        child: Row(
                          children: [
                            Icon(Icons.settings,
                                size: 16, color: Colors.white70),
                            SizedBox(width: 8),
                            Text('Sunucu Ayarları',
                                style: TextStyle(color: Colors.white)),
                          ],
                        ),
                      ),
                    if (!isOwner && isMember)
                      const PopupMenuItem(
                        value: 'leave',
                        child: Row(
                          children: [
                            Icon(Icons.logout,
                                size: 16, color: AppColors.errorColor),
                            SizedBox(width: 8),
                            Text('Sunucudan Ayrıl',
                                style:
                                    TextStyle(color: AppColors.errorColor)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // Kanal Listesi
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _buildChannelSection('METİN KANALLARI', textChannels, false),
                const SizedBox(height: 12),
                _buildChannelSection(
                    'SES & TOPLANTI ODALARI', voiceChannels, true),
              ],
            ),
          ),

          // Alt Kullanıcı Paneli
          _buildUserStatusBar(user),
        ],
      ),
    );
  }

  Widget _buildChannelSection(
      String title, List<GhostChannel> channels, bool isVoice) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.hintText,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              if (_selectedServerId != null)
                InkWell(
                  onTap: () =>
                      _showCreateChannelDialog(context, _selectedServerId!),
                  child: Icon(Icons.add,
                      color: AppColors.hintText, size: 16),
                ),
            ],
          ),
        ),
        ...channels.map((ch) {
          final isSel = ch.id == _selectedChannelId;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: InkWell(
              onTap: () => _selectChannel(ch.id),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isSel
                      ? AppColors.primaryNeonPurple.withOpacity(0.2)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Icon(
                      isVoice ? Icons.volume_up_rounded : Icons.tag_rounded,
                      size: 18,
                      color: isSel
                          ? AppColors.lightNeonPurple
                          : AppColors.secondaryText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ch.name,
                        style: TextStyle(
                          color: isSel ? Colors.white : AppColors.secondaryText,
                          fontWeight:
                              isSel ? FontWeight.bold : FontWeight.normal,
                          fontSize: 13,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isVoice)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: AppColors.primaryNeonPurple.withOpacity(0.25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('SES',
                            style: TextStyle(
                                color: AppColors.lightNeonPurple,
                                fontSize: 9,
                                fontWeight: FontWeight.bold)),
                      ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildUserStatusBar(GhostUserModel user) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.darkGray,
        border: Border(
          top: BorderSide(color: AppColors.lightGray, width: 1),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.primaryNeonPurple,
            child: Text(
              user.fullName.isNotEmpty
                  ? user.fullName[0].toUpperCase()
                  : 'G',
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.username.isNotEmpty ? user.username : 'Kullanıcı',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const Text(
                  'Çevrimiçi',
                  style: TextStyle(
                    color: AppColors.successColor,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              _isMuted ? Icons.mic_off : Icons.mic,
              color: _isMuted ? AppColors.errorColor : Colors.white70,
              size: 18,
            ),
            tooltip: _isMuted ? 'Mikrofonu Aç' : 'Mikrofonu Kapat',
            onPressed: () => setState(() => _isMuted = !_isMuted),
          ),
          IconButton(
            icon: Icon(
              _isDeafened ? Icons.headset_off : Icons.headset,
              color: _isDeafened ? AppColors.errorColor : Colors.white70,
              size: 18,
            ),
            tooltip: _isDeafened ? 'Sesi Aç' : 'Sağırlaştır',
            onPressed: () => setState(() => _isDeafened = !_isDeafened),
          ),
        ],
      ),
    );
  }

  // ──────────────────────────── İÇERİK PANELİ (METİN VEYA SES) ──────────────

  Widget _buildContentPanel(
    GhostServer? server,
    GhostChannel? channel,
    List<GhostChannelMessage> messages,
    GhostUserModel user,
  ) {
    if (server == null || channel == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.forum_outlined,
                size: 54, color: AppColors.hintText),
            const SizedBox(height: 12),
            const Text(
              'Bir kanal seçin',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              'Sohbete katılmak veya ses odasına girmek için sol menüden kanal seçin.',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _openDiscovery,
              icon: const Icon(Icons.explore),
              label: const Text('Topluluklara Göz At'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryNeonPurple),
            ),
          ],
        ),
      );
    }

    if (channel.type == 'voice') {
      return _buildVoiceMeetingRoom(channel, user, server);
    } else {
      return _buildTextChatChannel(channel, messages, user, server);
    }
  }

  // ──────────────────────────── METİN KANALI SOHBETİ ─────────────────────────

  Widget _buildTextChatChannel(
    GhostChannel channel,
    List<GhostChannelMessage> messages,
    GhostUserModel user,
    GhostServer server,
  ) {
    return Column(
      children: [
        // Kanal Başlığı
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.surfaceColor,
            border: Border(
              bottom: BorderSide(color: AppColors.lightGray, width: 1),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.tag_rounded,
                  color: AppColors.hintText, size: 22),
              const SizedBox(width: 8),
              Text(
                channel.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.darkGray,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Kod: ${server.code}',
                  style: TextStyle(
                      color: AppColors.lightNeonPurple, fontSize: 11),
                ),
              ),
              const Spacer(),
              IconButton(
                icon: Icon(
                  _showMembersList ? Icons.people : Icons.people_outline,
                  color: _showMembersList
                      ? AppColors.primaryNeonPurple
                      : Colors.white70,
                ),
                tooltip: 'Üyeler',
                onPressed: () =>
                    setState(() => _showMembersList = !_showMembersList),
              ),
            ],
          ),
        ),

        // Mesaj Listesi
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.chat_bubble_outline,
                          size: 44, color: AppColors.hintText),
                      const SizedBox(height: 10),
                      Text(
                        '#${channel.name} kanalına hoş geldiniz!',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Bu kanaldaki ilk mesajı siz gönderin.',
                        style: TextStyle(
                            color: AppColors.secondaryText, fontSize: 12),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    final isMine = msg.senderUid == user.uid;
                    return _buildMessageItem(msg, isMine);
                  },
                ),
        ),

        // Mesaj Gönderme Kutusu
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceColor,
            border: Border(
              top: BorderSide(color: AppColors.lightGray, width: 1),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                icon: Icon(Icons.add_circle_outline,
                    color: AppColors.hintText),
                tooltip: 'Dosya / Medya',
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Dosya yükleme yakında eklenecek.'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
              ),
              Expanded(
                child: TextField(
                  controller: _msgController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: '#${channel.name} kanalına mesaj gönder...',
                    hintStyle: TextStyle(color: AppColors.hintText),
                    filled: true,
                    fillColor: AppColors.darkGray,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _sendMessage(),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                decoration: BoxDecoration(
                  gradient: AppColors.neonGradient,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: const Icon(Icons.send_rounded,
                      color: Colors.white, size: 20),
                  onPressed: _sendMessage,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMessageItem(GhostChannelMessage msg, bool isMine) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: isMine
                ? AppColors.primaryNeonPurple
                : const Color(0xFF3F51B5),
            child: Text(
              msg.senderUsername.isNotEmpty
                  ? msg.senderUsername[0].toUpperCase()
                  : '?',
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      msg.senderUsername,
                      style: TextStyle(
                        color: isMine
                            ? AppColors.lightNeonPurple
                            : Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(
                          color: AppColors.hintText, fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isMine
                        ? AppColors.primaryNeonPurple.withOpacity(0.18)
                        : AppColors.darkGray,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isMine
                          ? AppColors.primaryNeonPurple.withOpacity(0.4)
                          : AppColors.lightGray.withOpacity(0.3),
                    ),
                  ),
                  child: Text(
                    msg.text,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleVoiceMic() async {
    setState(() => _isMuted = !_isMuted);
    if (_voiceLocalStream != null) {
      for (final t in _voiceLocalStream!.getAudioTracks()) {
        t.enabled = !_isMuted;
      }
    } else if (!_isMuted) {
      try {
        final stream = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Kameraya erişilemedi')),
          );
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
        final screen = await navigator.mediaDevices.getDisplayMedia({
          'audio': false,
          'video': true,
        });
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ekran paylaşımı başlatılamadı')),
          );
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

  Widget _buildInviteParticipantSlot(GhostServer server) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceColor.withOpacity(0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white12,
          width: 1.5,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.person_add_alt_1_rounded, color: AppColors.lightNeonPurple, size: 28),
            ),
            const SizedBox(height: 10),
            const Text(
              'Oda Şuan Sakin',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Text(
              'Arkadaşlarını odaya davet et',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: server.code));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Toplantı kodu kopyalandı: ${server.code}')),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 14),
              label: const Text('Kodu Kopyala'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.lightNeonPurple,
                side: BorderSide(color: AppColors.lightNeonPurple),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ──────────────────────────── SES & TOPLANTI ODASI (LIVE) ─────────────────

  Widget _buildVoiceMeetingRoom(
    GhostChannel channel,
    GhostUserModel user,
    GhostServer server,
  ) {
    // Yalnızca ses odasına gerçekten katılmış aktif kullanıcılar
    final participants = <Map<String, dynamic>>[
      {
        'name': user.fullName.isNotEmpty ? user.fullName : user.username,
        'isMe': true,
        'speaking': !_isMuted,
        'avatar': user.profileImageUrl,
      },
    ];

    return Container(
      color: const Color(0xFF131418),
      child: Column(
        children: [
          // Üst Toplantı Başlığı
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceColor,
              border: Border(
                bottom: BorderSide(color: AppColors.lightGray, width: 1),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.volume_up_rounded,
                    color: AppColors.successColor, size: 22),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ses Odası: #${channel.name}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'Bağlı • Toplantı Kodu: ${server.code}',
                      style: const TextStyle(
                          color: AppColors.successColor, fontSize: 11),
                    ),
                  ],
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: server.code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Toplantı kodu kopyalandı: ${server.code}'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.share, size: 16),
                  label: const Text('Kodu Paylaş'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: AppColors.lightNeonPurple),
                  ),
                ),
              ],
            ),
          ),

          // Katılımcılar Izgarası (Ses/Video Kartları)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                  childAspectRatio: 1.4,
                ),
                itemCount: participants.length + (participants.length == 1 ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index >= participants.length) {
                    return _buildInviteParticipantSlot(server);
                  }
                  final p = participants[index];
                  final isMe = p['isMe'] == true;
                  final speaking = p['speaking'] == true;

                  return AnimatedBuilder(
                    animation: _voicePulseController,
                    builder: (context, _) {
                      final pulse = speaking
                          ? _voicePulseController.value * 6
                          : 0.0;

                      return Container(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: speaking
                                ? AppColors.successColor
                                : AppColors.lightGray.withOpacity(0.4),
                            width: speaking ? 2.5 : 1,
                          ),
                          boxShadow: speaking
                              ? [
                                  BoxShadow(
                                    color: AppColors.successColor
                                        .withOpacity(0.35),
                                    blurRadius: 10 + pulse,
                                    spreadRadius: pulse / 2,
                                  ),
                                ]
                              : null,
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if ((_isScreenSharing || _isCameraOn) &&
                                isMe &&
                                _voiceLocalRenderer.srcObject != null)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    RTCVideoView(
                                      _voiceLocalRenderer,
                                      mirror: _isCameraOn && !_isScreenSharing,
                                      objectFit: RTCVideoViewObjectFit
                                          .RTCVideoViewObjectFitContain,
                                    ),
                                    if (_isScreenSharing)
                                      Positioned(
                                        top: 8,
                                        left: 8,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: Colors.black87,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                                color:
                                                    AppColors.onlineIndicator),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.screen_share_rounded,
                                                  color:
                                                      AppColors.onlineIndicator,
                                                  size: 14),
                                              SizedBox(width: 4),
                                              Text('Ekran Paylaşılıyor',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              )
                            else
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CircleAvatar(
                                    radius: 34,
                                    backgroundColor: isMe
                                        ? AppColors.primaryNeonPurple
                                        : const Color(0xFF455A64),
                                    child: Text(
                                      (p['name'] as String).isNotEmpty
                                          ? (p['name'] as String)[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 24,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    p['name'] as String,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14),
                                  ),
                                ],
                              ),

                            // Sol alt mikrofon durumu
                            Positioned(
                              bottom: 10,
                              left: 12,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.6),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isMe && _isMuted
                                          ? Icons.mic_off
                                          : Icons.mic,
                                      size: 14,
                                      color: isMe && _isMuted
                                          ? AppColors.errorColor
                                          : AppColors.successColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      p['name'] as String,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),

          // Alt Ses Kontrol Dokı
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.surfaceColor,
              border: Border(
                top: BorderSide(color: AppColors.lightGray, width: 1),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Mikrofon Aç / Kapa
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: _isMuted
                        ? AppColors.errorColor
                        : AppColors.darkGray,
                    padding: const EdgeInsets.all(14),
                  ),
                  icon: Icon(_isMuted ? Icons.mic_off : Icons.mic,
                      color: Colors.white),
                  tooltip: _isMuted ? 'Mikrofonu Aç' : 'Sustur',
                  onPressed: _toggleVoiceMic,
                ),
                const SizedBox(width: 14),

                // Sağırlaştır
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: _isDeafened
                        ? AppColors.errorColor
                        : AppColors.darkGray,
                    padding: const EdgeInsets.all(14),
                  ),
                  icon: Icon(
                      _isDeafened ? Icons.headset_off : Icons.headset,
                      color: Colors.white),
                  tooltip: _isDeafened ? 'Sesi Aç' : 'Sağırlaştır',
                  onPressed: () => setState(() => _isDeafened = !_isDeafened),
                ),
                const SizedBox(width: 14),

                // Kamera Aç / Kapa
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: _isCameraOn
                        ? AppColors.primaryNeonPurple
                        : AppColors.darkGray,
                    padding: const EdgeInsets.all(14),
                  ),
                  icon: Icon(
                      _isCameraOn ? Icons.videocam : Icons.videocam_off,
                      color: Colors.white),
                  tooltip: _isCameraOn ? 'Kamerayı Kapat' : 'Kamerayı Aç',
                  onPressed: _toggleVoiceCamera,
                ),
                const SizedBox(width: 14),

                // Ekran Paylaş
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: _isScreenSharing
                        ? AppColors.onlineIndicator
                        : AppColors.darkGray,
                    padding: const EdgeInsets.all(14),
                  ),
                  icon: Icon(
                    _isScreenSharing
                        ? Icons.stop_screen_share_rounded
                        : Icons.screen_share_rounded,
                    color: Colors.white,
                  ),
                  tooltip: _isScreenSharing ? 'Paylaşımı Durdur' : 'Ekran Paylaş',
                  onPressed: _toggleVoiceScreenShare,
                ),
                const SizedBox(width: 20),

                // Odadan Ayrıl
                ElevatedButton.icon(
                  onPressed: () => _leaveVoiceChannel(server),
                  icon: const Icon(Icons.call_end, color: Colors.white),
                  label: const Text('Ayrıl',
                      style: TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.errorColor,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ──────────────────────────── ÜYELER YAN ÇUBUĞU ───────────────────────────

  Widget _buildMembersPanel(GhostServer server) {
    final members = AppDataService.instance.getMembers(server.id);

    return Container(
      width: 200,
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        border: Border(
          left: BorderSide(color: AppColors.lightGray, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              'ÜYELER (${members.length})',
              style: TextStyle(
                color: AppColors.hintText,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: members.length,
              itemBuilder: (context, index) {
                final m = members[index];
                final isOwner = m.roleIds.contains('owner');
                return ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor: isOwner
                        ? Colors.amber
                        : AppColors.primaryNeonPurple,
                    child: Text(
                      m.nickname.isNotEmpty
                          ? m.nickname[0].toUpperCase()
                          : 'U',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          m.nickname.isNotEmpty ? m.nickname : 'Üye',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isOwner) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.star_rounded,
                            size: 14, color: Colors.amber),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ──────────────────────────── AYARLAR DİYALOĞU ────────────────────────────

  void _showServerSettingsDialog(BuildContext context, GhostServer server) {
    final nameCtrl = TextEditingController(text: server.name);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        title: Row(
          children: [
            Text(server.iconEmoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            const Text('Sunucu Ayarları',
                style: TextStyle(color: Colors.white)),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(labelText: 'Sunucu Adı'),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.darkGray,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Text('Toplantı Kodu: ',
                        style: TextStyle(
                            color: AppColors.hintText, fontSize: 12)),
                    Text(
                      server.code,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.copy, size: 16),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: server.code));
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                Text('Kapat', style: TextStyle(color: AppColors.hintText)),
          ),
        ],
      ),
    );
  }
}
