import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';

class ServersView extends StatefulWidget {
  const ServersView({super.key});

  @override
  State<ServersView> createState() => _ServersViewState();
}

class _ServersViewState extends State<ServersView> {
  String? _selectedServerId;
  String? _selectedChannelId;
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isMuted = false;
  bool _isDeafened = false;

  @override
  void dispose() {
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _selectServer(String serverId) {
    setState(() {
      _selectedServerId = serverId;
      _selectedChannelId = null;
    });
    // İlk text kanalını otomatik seç
    final channels = AppDataService.instance.getChannels(serverId);
    final firstText =
        channels.firstWhere((c) => c.type == 'text', orElse: () => channels.isNotEmpty ? channels.first : const GhostChannel(id: '', serverId: '', name: '', type: 'text', position: 0));
    if (firstText.id.isNotEmpty) {
      setState(() => _selectedChannelId = firstText.id);
      _scrollToBottom();
    }
  }

  void _selectChannel(String channelId) {
    setState(() => _selectedChannelId = channelId);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(
            _scrollController.position.maxScrollExtent);
      }
    });
  }

  void _sendMessage() {
    final text = _msgController.text.trim();
    if (text.isEmpty || _selectedChannelId == null) return;
    AppDataService.instance.sendChannelMessage(_selectedChannelId!, text);
    _msgController.clear();
    Future.delayed(const Duration(milliseconds: 80), _scrollToBottom);
  }

  // ─────────────────────────────── DİYALOGLAR ──────────────────────────────

  void _showCreateServerDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String selectedEmoji = '👾';
    const emojis = [
      '🎮', '🎵', '📚', '💻', '🎨', '🏠',
      '⚡', '👾', '🌍', '🎯', '🔥', '🚀',
    ];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          backgroundColor: AppColors.surfaceColor,
          title: const Row(
            children: [
              Icon(Icons.add_circle_outline_rounded,
                  color: AppColors.lightNeonPurple),
              SizedBox(width: 8),
              Text('Sunucu Oluştur',
                  style: TextStyle(color: Colors.white)),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Emoji Seçici
                  const Text(
                    'Sunucu İkonu',
                    style: TextStyle(
                        color: AppColors.secondaryText, fontSize: 12),
                  ),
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
                                ? AppColors.primaryNeonPurple
                                    .withOpacity(0.35)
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
                  // Sunucu Adı
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Sunucu Adı',
                      labelStyle:
                          TextStyle(color: AppColors.hintText),
                      prefixIcon: Icon(Icons.dns_rounded,
                          color: AppColors.hintText),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Açıklama
                  TextField(
                    controller: descCtrl,
                    style: const TextStyle(color: Colors.white),
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Açıklama (isteğe bağlı)',
                      labelStyle:
                          TextStyle(color: AppColors.hintText),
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
              child: const Text('İptal',
                  style: TextStyle(color: AppColors.hintText)),
            ),
            ElevatedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                AppDataService.instance
                    .createServer(name, selectedEmoji, descCtrl.text);
                Navigator.pop(ctx);
                // Yeni sunucuyu seç
                final servers =
                    AppDataService.instance.getServers();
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
          title: const Row(
            children: [
              Icon(Icons.add_circle_outline_rounded,
                  color: AppColors.lightNeonPurple),
              SizedBox(width: 8),
              Text('Kanal Oluştur',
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
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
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
                  decoration: const InputDecoration(
                    labelText: 'Kanal Türü',
                    labelStyle: TextStyle(color: AppColors.hintText),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'text',
                        child: Text('Metin Kanalı')),
                    DropdownMenuItem(
                        value: 'voice',
                        child: Text('Ses Odası')),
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
              child: const Text('İptal',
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

  void _showServerSettingsDialog(
      BuildContext context, GhostServer server) {
    final nameCtrl = TextEditingController(text: server.name);

    showDialog(
      context: context,
      builder: (ctx) => AnimatedBuilder(
        animation: AppDataService.instance,
        builder: (ctx, _) {
          final data = AppDataService.instance;
          final channels = data.getChannels(server.id);
          final members = data.getMembers(server.id);

          return AlertDialog(
            backgroundColor: AppColors.surfaceColor,
            title: Row(
              children: [
                Text(server.iconEmoji,
                    style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Sunucu Ayarları',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              height: 420,
              child: DefaultTabController(
                length: 2,
                child: Column(
                  children: [
                    // Sunucu adı düzenleme
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'Sunucu Adı',
                              labelStyle:
                                  TextStyle(color: AppColors.hintText),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            // Sunucu adı güncelleme — servis henüz bu metoda sahip değil
                            // Aynı sunucuyu yeniden oluşturmak yerine
                            // basit bir bildirim göster (kapsam dışı, defensive)
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      'Ad güncelleme yakında desteklenecek.')),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  AppColors.primaryNeonPurple),
                          child: const Text('Kaydet'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const TabBar(
                      indicatorColor: AppColors.primaryNeonPurple,
                      labelColor: Colors.white,
                      unselectedLabelColor: AppColors.hintText,
                      tabs: [
                        Tab(text: 'Kanallar'),
                        Tab(text: 'Üyeler'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          // ── Kanallar Sekmesi ──────────────────────
                          Column(
                            children: [
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _showCreateChannelDialog(
                                        context, server.id);
                                  },
                                  icon: const Icon(Icons.add,
                                      size: 16,
                                      color: AppColors.lightNeonPurple),
                                  label: const Text(
                                    'Kanal Ekle',
                                    style: TextStyle(
                                        color:
                                            AppColors.lightNeonPurple),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: ListView.builder(
                                  itemCount: channels.length,
                                  itemBuilder: (_, i) {
                                    final ch = channels[i];
                                    return ListTile(
                                      dense: true,
                                      leading: Icon(
                                        ch.type == 'voice'
                                            ? Icons.volume_up_rounded
                                            : Icons.tag,
                                        color: AppColors.secondaryText,
                                        size: 18,
                                      ),
                                      title: Text(ch.name,
                                          style: const TextStyle(
                                              color: AppColors.primaryText,
                                              fontSize: 13)),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            color: AppColors.errorColor,
                                            size: 18),
                                        onPressed: () {
                                          data.deleteChannel(ch.id);
                                          if (_selectedChannelId ==
                                              ch.id) {
                                            setState(() =>
                                                _selectedChannelId = null);
                                          }
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),

                          // ── Üyeler Sekmesi ────────────────────────
                          ListView.builder(
                            itemCount: members.length,
                            itemBuilder: (_, i) {
                              final member = members[i];
                              final nicknameCtrl = TextEditingController(
                                  text: member.nickname);
                              return ListTile(
                                dense: true,
                                leading: CircleAvatar(
                                  radius: 16,
                                  backgroundColor:
                                      AppColors.primaryNeonPurple,
                                  child: Text(
                                    member.userId.isNotEmpty
                                        ? member.userId[0].toUpperCase()
                                        : '?',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12),
                                  ),
                                ),
                                title: Text(
                                  data.getMemberNickname(
                                      server.id, member.userId),
                                  style: const TextStyle(
                                      color: AppColors.primaryText,
                                      fontSize: 13),
                                ),
                                subtitle: Text(
                                  member.userId,
                                  style: const TextStyle(
                                      color: AppColors.hintText,
                                      fontSize: 11),
                                ),
                                trailing: SizedBox(
                                  width: 180,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: nicknameCtrl,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12),
                                          decoration:
                                              const InputDecoration(
                                            hintText: 'Takma ad...',
                                            hintStyle: TextStyle(
                                                color: AppColors.hintText,
                                                fontSize: 12),
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.check,
                                            color: AppColors.successColor,
                                            size: 18),
                                        onPressed: () {
                                          data.setMemberNickname(
                                              server.id,
                                              member.userId,
                                              nicknameCtrl.text);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Kapat',
                    style: TextStyle(color: AppColors.hintText)),
              ),
            ],
          );
        },
      ),
    );
  }

  // ─────────────────────────────── YARDIMCI ─────────────────────────────────

  String _formatTime(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }

  // ─────────────────────────────── BUILD ────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final servers = data.getServers();
        final user = data.currentUser;

        GhostServer? selectedServer;
        if (_selectedServerId != null) {
          try {
            selectedServer =
                servers.firstWhere((s) => s.id == _selectedServerId);
          } catch (_) {
            selectedServer = null;
          }
        }

        List<GhostChannel> channels = selectedServer != null
            ? data.getChannels(selectedServer.id)
            : [];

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
            ? data.getChannelMessages(_selectedChannelId!)
            : <GhostChannelMessage>[];

        final isMember = selectedServer != null &&
            data
                .getMembers(selectedServer.id)
                .any((m) => m.userId == user.uid);

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: Row(
            children: [
              // ── PANEL 1: Sunucu Listesi (72px) ──────────────────────
              _buildServerListPanel(servers, user),

              // ── PANEL 2: Kanal Listesi (220px) ───────────────────────
              _buildChannelPanel(
                  selectedServer, channels, isMember, user),

              // ── PANEL 3: Mesaj / Ses Alanı ────────────────────────────
              Expanded(
                child: _buildContentPanel(
                  selectedServer,
                  selectedChannel,
                  messages,
                  user,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Panel 1: Sunucu İkonları ──────────────────────────────────────────────
  Widget _buildServerListPanel(
      List<GhostServer> servers, GhostUserModel user) {
    return Container(
      width: 72,
      decoration: const BoxDecoration(
        color: AppColors.darkGray,
        border: Border(
          right: BorderSide(color: AppColors.lightGray, width: 1),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          // Ghost Chat ikonu
          Tooltip(
            message: 'GHOST CHAT',
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppColors.neonGradient,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryNeonPurple.withOpacity(0.5),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: const Icon(Icons.face, color: Colors.white, size: 26),
            ),
          ),
          const SizedBox(height: 8),
          const Divider(
              color: AppColors.lightGray, height: 1, indent: 10, endIndent: 10),
          const SizedBox(height: 8),
          // Sunucular
          Expanded(
            child: ListView.builder(
              itemCount: servers.length,
              itemBuilder: (context, index) {
                final server = servers[index];
                final isSelected = server.id == _selectedServerId;
                return _buildServerIcon(server, isSelected);
              },
            ),
          ),
          // Sunucu Ekle butonu
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Tooltip(
              message: 'Sunucu Oluştur',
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
                        color: AppColors.lightGray.withOpacity(0.6)),
                  ),
                  child: const Icon(Icons.add_rounded,
                      color: AppColors.successColor, size: 28),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerIcon(GhostServer server, bool isSelected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tooltip(
        message: server.name,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            // Seçili çizgi
            if (isSelected)
              Positioned(
                left: 0,
                child: Container(
                  width: 4,
                  height: 40,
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
                        ? AppColors.primaryNeonPurple.withOpacity(0.3)
                        : AppColors.mediumGray,
                    borderRadius: BorderRadius.circular(isSelected ? 16 : 24),
                    border: isSelected
                        ? Border.all(
                            color: AppColors.primaryNeonPurple, width: 2)
                        : Border.all(
                            color: AppColors.lightGray.withOpacity(0.4)),
                  ),
                  child: Center(
                    child:
                        Text(server.iconEmoji, style: const TextStyle(fontSize: 22)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Panel 2: Kanal Listesi ────────────────────────────────────────────────
  Widget _buildChannelPanel(GhostServer? server,
      List<GhostChannel> channels, bool isMember, GhostUserModel user) {
    return Container(
      width: 220,
      decoration: const BoxDecoration(
        color: AppColors.surfaceColor,
        border: Border(
          right: BorderSide(color: AppColors.lightGray, width: 1),
        ),
      ),
      child: server == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.dns_rounded,
                        size: 48, color: AppColors.hintText),
                    SizedBox(height: 12),
                    Text(
                      'Bir sunucu seçin',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: AppColors.secondaryText, fontSize: 14),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                // Sunucu başlık
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 12),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom:
                          BorderSide(color: AppColors.lightGray, width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(server.iconEmoji,
                          style: const TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              server.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            if (server.description.isNotEmpty)
                              Text(
                                server.description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: AppColors.hintText, fontSize: 11),
                              ),
                          ],
                        ),
                      ),
                      if (server.ownerId == user.uid)
                        IconButton(
                          icon: const Icon(Icons.settings_rounded,
                              color: AppColors.hintText, size: 18),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () =>
                              _showServerSettingsDialog(context, server),
                        ),
                    ],
                  ),
                ),

                // Katılmamış kullanıcıya katıl butonu
                if (!isMember)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () =>
                            AppDataService.instance.joinServer(server.id),
                        icon: const Icon(Icons.login_rounded, size: 16),
                        label: const Text('Sunucuya Katıl'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryNeonPurple,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ),

                // Kanal Listesi
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(top: 8),
                    children: [
                      // Metin Kanalları
                      _buildChannelSection(
                        '# Metin Kanalları',
                        channels.where((c) => c.type == 'text').toList(),
                        isMember,
                        server,
                      ),
                      const SizedBox(height: 8),
                      // Ses Odaları
                      _buildChannelSection(
                        '🔊 Ses Odaları',
                        channels.where((c) => c.type == 'voice').toList(),
                        isMember,
                        server,
                      ),
                    ],
                  ),
                ),

                // Alt: Mevcut kullanıcı
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: AppColors.darkGray,
                    border: Border(
                      top: BorderSide(color: AppColors.lightGray, width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: AppColors.primaryNeonPurple,
                        child: Text(
                          user.fullName.isNotEmpty
                              ? user.fullName[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          user.username,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildChannelSection(String title, List<GhostChannel> channels,
      bool isMember, GhostServer server) {
    if (channels.isEmpty && !isMember) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.hintText,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              if (isMember && server.ownerId == AppDataService.instance.currentUser.uid)
                InkWell(
                  onTap: () =>
                      _showCreateChannelDialog(context, server.id),
                  child: const Icon(Icons.add,
                      color: AppColors.hintText, size: 16),
                ),
            ],
          ),
        ),
        ...channels.map((ch) {
          final isSelected = ch.id == _selectedChannelId;
          return Container(
            margin:
                const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primaryNeonPurple.withOpacity(0.25)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: ListTile(
              dense: true,
              minLeadingWidth: 20,
              leading: Icon(
                ch.type == 'voice'
                    ? Icons.volume_up_rounded
                    : Icons.tag,
                color:
                    isSelected ? Colors.white : AppColors.secondaryText,
                size: 16,
              ),
              title: Text(
                ch.name,
                style: TextStyle(
                  color:
                      isSelected ? Colors.white : AppColors.secondaryText,
                  fontSize: 13,
                  fontWeight: isSelected
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              onTap: isMember
                  ? () => _selectChannel(ch.id)
                  : null,
            ),
          );
        }),
      ],
    );
  }

  // ── Panel 3: Mesaj / Ses Alanı ─────────────────────────────────────────────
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
            ShaderMask(
              shaderCallback: (bounds) =>
                  AppColors.neonGradient.createShader(bounds),
              child: const Icon(Icons.dns_rounded,
                  size: 72, color: Colors.white),
            ),
            const SizedBox(height: 16),
            const Text(
              'Bir sunucu ve kanal seçin',
              style: TextStyle(
                  color: AppColors.secondaryText, fontSize: 16),
            ),
            const SizedBox(height: 6),
            const Text(
              'Sol panelden sunucu, ardından bir kanal seçerek başlayın.',
              style:
                  TextStyle(color: AppColors.hintText, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    if (channel.type == 'voice') {
      return _buildVoicePanel(channel, user, server);
    }

    return _buildTextPanel(channel, messages, user);
  }

  Widget _buildTextPanel(GhostChannel channel,
      List<GhostChannelMessage> messages, GhostUserModel user) {
    return Column(
      children: [
        // Başlık
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: const BoxDecoration(
            color: AppColors.surfaceColor,
            border: Border(
              bottom: BorderSide(color: AppColors.lightGray, width: 1),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.tag,
                  color: AppColors.secondaryText, size: 20),
              const SizedBox(width: 8),
              Text(
                channel.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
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
                      const Icon(Icons.chat_bubble_outline_rounded,
                          size: 48, color: AppColors.hintText),
                      const SizedBox(height: 12),
                      Text(
                        '#${channel.name} kanalına hoş geldiniz!',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'İlk mesajı göndererek sohbeti başlatın.',
                        style: TextStyle(
                            color: AppColors.hintText, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    final isMine = msg.senderUid == user.uid;
                    return _buildMessageBubble(msg, isMine);
                  },
                ),
        ),

        // Mesaj Giriş Alanı
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          color: AppColors.backgroundColor,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _msgController,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 14),
                  onSubmitted: (_) => _sendMessage(),
                  keyboardType: TextInputType.multiline,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: '#${channel.name} kanalında mesaj gönder...',
                    hintStyle:
                        const TextStyle(color: AppColors.hintText),
                    filled: true,
                    fillColor: AppColors.mediumGray,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _sendMessage,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: AppColors.neonGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.send_rounded,
                      color: Colors.white, size: 20),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMessageBubble(GhostChannelMessage msg, bool isMine) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment:
            isMine ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!isMine) ...[
            CircleAvatar(
              radius: 16,
              backgroundColor: AppColors.primaryNeonPurple
                  .withOpacity(0.7),
              child: Text(
                msg.senderUsername.isNotEmpty
                    ? msg.senderUsername[0].toUpperCase()
                    : '?',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isMine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (!isMine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2, left: 4),
                    child: Text(
                      msg.senderUsername,
                      style: const TextStyle(
                        color: AppColors.lightNeonPurple,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isMine
                        ? AppColors.primaryNeonPurple
                        : AppColors.mediumGray,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(isMine ? 16 : 4),
                      bottomRight: Radius.circular(isMine ? 4 : 16),
                    ),
                  ),
                  child: Text(
                    msg.text,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 14),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
                  child: Text(
                    _formatTime(msg.timestamp),
                    style: const TextStyle(
                        color: AppColors.hintText, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
          if (isMine) const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _buildVoicePanel(
      GhostChannel channel, GhostUserModel user, GhostServer server) {
    return Column(
      children: [
        // Başlık
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: const BoxDecoration(
            color: AppColors.surfaceColor,
            border: Border(
              bottom: BorderSide(color: AppColors.lightGray, width: 1),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.volume_up_rounded,
                  color: AppColors.secondaryText, size: 20),
              const SizedBox(width: 8),
              Text(
                channel.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Büyük mikrofon ikonu
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.neonGradient,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primaryNeonPurple
                          .withOpacity(0.5),
                      blurRadius: 24,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: Icon(
                  _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color: Colors.white,
                  size: 52,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Ses Odası: #${channel.name}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Gerçek ses bağlantısı henüz aktif değil.',
                style:
                    TextStyle(color: AppColors.hintText, fontSize: 12),
              ),
              const SizedBox(height: 24),

              // Katılımcı listesi (simülasyon)
              Container(
                width: 300,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceColor,
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: AppColors.lightGray),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Katılımcılar',
                      style: TextStyle(
                          color: AppColors.secondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor:
                              AppColors.primaryNeonPurple,
                          child: Text(
                            user.fullName.isNotEmpty
                                ? user.fullName[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.username,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold),
                              ),
                              const Text(
                                'Aktif',
                                style: TextStyle(
                                    color: AppColors.successColor,
                                    fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        if (_isMuted)
                          const Icon(Icons.mic_off_rounded,
                              color: AppColors.errorColor, size: 16),
                        if (_isDeafened)
                          const Icon(Icons.headset_off_rounded,
                              color: AppColors.errorColor, size: 16),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 32),

              // Kontrol butonları
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Mute
                  Tooltip(
                    message: _isMuted ? 'Mikrofonu Aç' : 'Mikrofonu Kapat',
                    child: InkWell(
                      onTap: () => setState(() => _isMuted = !_isMuted),
                      borderRadius: BorderRadius.circular(30),
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: _isMuted
                              ? AppColors.errorColor
                              : AppColors.mediumGray,
                          shape: BoxShape.circle,
                          border:
                              Border.all(color: AppColors.lightGray),
                        ),
                        child: Icon(
                          _isMuted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  // Deafen
                  Tooltip(
                    message: _isDeafened ? 'Sesi Aç' : 'Sesi Kapat',
                    child: InkWell(
                      onTap: () =>
                          setState(() => _isDeafened = !_isDeafened),
                      borderRadius: BorderRadius.circular(30),
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: _isDeafened
                              ? AppColors.errorColor
                              : AppColors.mediumGray,
                          shape: BoxShape.circle,
                          border:
                              Border.all(color: AppColors.lightGray),
                        ),
                        child: Icon(
                          _isDeafened
                              ? Icons.headset_off_rounded
                              : Icons.headset_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
