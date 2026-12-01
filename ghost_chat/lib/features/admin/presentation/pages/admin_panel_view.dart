import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/security/auth_token_manager.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import '../../../../core/widgets/ghost_user_quick_sheet.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

class AdminPanelView extends StatefulWidget {
  const AdminPanelView({super.key});

  /// Şimdilik yalnızca izin verilen yönetici e-posta adresleri erişebilir.
  static const Set<String> _allowedAdminEmails = {
    'cfrmstf@gmail.com',
    'cfrmstf3@gmail.com',
  };

  /// Verilen e-posta adresinin yetkili geliştirici/yönetici listesinde olup olmadığını döner.
  static bool isAdminEmail(String? email) {
    final normalized = email?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return false;
    return _allowedAdminEmails.contains(normalized);
  }

  /// Firebase Custom Claims (`admin == true` veya `role == 'admin'`) ve
  /// doğrulanmış yönetici e-posta listesi üzerinden yetkiyi değerlendirir.
  @visibleForTesting
  static bool isAdminClaims(Map<String, dynamic>? claims) {
    if (claims == null || claims.isEmpty) return false;
    if (claims['admin'] == true || claims['role'] == 'admin') {
      return true;
    }
    final email = claims['email']?.toString().trim().toLowerCase();
    final emailVerified = claims['email_verified'] == true;
    return emailVerified && isAdminEmail(email);
  }

  /// Oturum açmış kullanıcının Firebase Custom Claims (`admin`/`role`) veya
  /// doğrulanmış (`email_verified == true`) yönetici e-posta yetkisini kontrol eder.
  /// Yerel profil verisi (`AppDataService.currentUser.email`) asla güvenilir kaynak sayılmaz.
  static Future<bool> isCurrentUserAdmin() async {
    try {
      final fbUser = FirebaseAuth.instance.currentUser;
      if (fbUser != null) {
        final tokenResult = await fbUser.getIdTokenResult();
        final claims = tokenResult.claims;
        if (isAdminClaims(claims)) return true;
        if (claims?['email_verified'] != false &&
            fbUser.emailVerified &&
            isAdminEmail(fbUser.email)) {
          return true;
        }
      }
    } catch (_) {
      // Masaüstü REST modunda FirebaseAuth native SDK aktif olmayabilir.
    }

    try {
      final idToken = await AuthTokenManager.instance.getValidIdToken();
      if (idToken != null && idToken.isNotEmpty) {
        final claims = JwtDecoder.tryDecode(idToken);
        if (isAdminClaims(claims)) return true;
      }
    } catch (_) {}

    return false;
  }

  /// Firebase Custom Claims doğrulaması ile Yönetici Paneline güvenli geçiş açar.
  static Future<void> openWithAuth(BuildContext context) async {
    final authorized = await isCurrentUserAdmin();
    if (!context.mounted) return;

    if (authorized) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const AdminPanelView()),
      );
      return;
    }

    GhostGuardService.instance.logSecurityEvent(
      type: 'Yetkisiz Yönetici Erişimi',
      details:
          'Yetkisiz e-posta ile yönetici konsolu açılmaya çalışıldı (${AppDataService.instance.currentUser.email}).',
      level: ThreatLevel.suspicious,
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.errorColor.withOpacity(0.14),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: const Icon(
                Icons.gpp_bad_outlined,
                color: AppColors.errorColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Text('Yetkisiz Erişim')),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Text(
            'Yönetici konsoluna yalnızca yetkili yönetici e-posta hesapları erişebilir.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          GhostButton(
            label: 'Tamam',
            compact: true,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  @override
  State<AdminPanelView> createState() => _AdminPanelViewState();
}

class _AdminNavModule {
  final int index;
  final String title;
  final String subtitle;
  final IconData icon;
  final int badge;

  const _AdminNavModule({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.badge = 0,
  });
}

class _AdminPanelViewState extends State<AdminPanelView> {
  // 0: Genel Bakış, 1: Kullanıcılar, 2: Gönderiler, 3: Sunucular,
  // 4: Şikayetler, 5: Duyurular, 6: Güvenlik & Denetim
  int _activeModule = 0;

  // Arama & Filtreler
  final _userSearchCtrl = TextEditingController();
  String _userSearch = '';
  String _userFilter = 'all'; // all | online | verified | badged | banned
  String _userSort = 'default'; // default | followers | posts | name

  final _postSearchCtrl = TextEditingController();
  String _postSearch = '';
  String _postFilter = 'all'; // all | media | flagged

  final _serverSearchCtrl = TextEditingController();
  String _serverSearch = '';

  String _reportFilter = 'open'; // open | resolved | dismissed | all
  int _securitySubTab = 0; // 0: Audit Logs, 1: Ghost Guard Threats

  // Duyuru oluşturucu
  final _annTitleCtrl = TextEditingController();
  final _annBodyCtrl = TextEditingController();
  String _annPriority = 'info'; // info | important | maintenance | event
  bool _publishingAnn = false;

  // Bulut verileri
  List<GhostUserModel> _cloudUsers = [];
  List<Map<String, dynamic>> _reports = [];
  List<Map<String, dynamic>> _auditLogs = [];
  bool _syncingConsole = false;

  // Kullanıcı kayıtlarında saklandığı için değerler birebir korunur.
  final List<String> _availableBadges = const [
    '👑 KURUCU / ADMIN',
    '🛡️ MODERATÖR',
    '💻 SİBER GÜVENLİK UZMANI',
    '⚡ CORE DEVELOPER',
    '💎 PATRON / ELITE',
    '🔥 TOPLULUK LİDERİ',
    '🚀 BETA TESTER',
    '🎯 SİBER AJAN',
    '⭐ ONAYLI YAZILIMCI',
    '🌟 VIP ÜYE',
    '👾 GHOST HUNTER',
  ];

  @override
  void initState() {
    super.initState();
    _refreshConsoleData();
  }

  @override
  void dispose() {
    _userSearchCtrl.dispose();
    _postSearchCtrl.dispose();
    _serverSearchCtrl.dispose();
    _annTitleCtrl.dispose();
    _annBodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshConsoleData() async {
    if (_syncingConsole) return;
    setState(() => _syncingConsole = true);
    try {
      final results = await Future.wait<dynamic>([
        FirestoreService.fetchReports(limit: 80),
        FirestoreService.fetchAdminAuditLogs(limit: 80),
        FirestoreService.fetchAllUsersForAdmin(limit: 200),
        AppDataService.instance.syncNow(),
      ]);
      if (!mounted) return;
      final rawUsers = (results[2] as List).cast<Map<String, dynamic>>();
      final parsedCloudUsers = rawUsers
          .map(AppDataService.userFromMap)
          .where((u) => u.uid.isNotEmpty)
          .toList();
      setState(() {
        _reports = (results[0] as List).cast<Map<String, dynamic>>();
        _auditLogs = (results[1] as List).cast<Map<String, dynamic>>();
        _cloudUsers = parsedCloudUsers;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _syncingConsole = false);
    }
  }

  List<GhostUserModel> _mergedUsers(AppDataService data) {
    final map = <String, GhostUserModel>{};
    for (final u in _cloudUsers) {
      if (u.uid.isNotEmpty) map[u.uid] = u;
    }
    for (final u in data.registeredUsers) {
      if (u.uid.isNotEmpty) map[u.uid] = u;
    }
    for (final u in data.allUsers) {
      if (u.uid.isNotEmpty) map[u.uid] = u;
    }
    if (data.currentUser.uid.isNotEmpty) {
      map[data.currentUser.uid] = data.currentUser;
    }
    return map.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final users = _mergedUsers(data);
        final openReportsCount =
            _reports.where((r) => (r['status'] ?? 'open') == 'open').length;
        final threatsCount = GhostGuardService.threatHistory.length;

        final modules = <_AdminNavModule>[
          const _AdminNavModule(
            index: 0,
            title: 'Genel Bakış',
            subtitle: 'Canlı metrikler ve sistem sağlığı',
            icon: Icons.space_dashboard_outlined,
          ),
          _AdminNavModule(
            index: 1,
            title: 'Kullanıcı Yönetimi',
            subtitle: '${users.length} kayıtlı hesap, rozet ve erişim',
            icon: Icons.manage_accounts_outlined,
          ),
          _AdminNavModule(
            index: 2,
            title: 'İçerik Moderasyonu',
            subtitle: '${data.posts.length} gönderi ve akış denetimi',
            icon: Icons.dynamic_feed_outlined,
          ),
          _AdminNavModule(
            index: 3,
            title: 'Sunucu & Odalar',
            subtitle: '${data.getServers().length} topluluk sunucusu',
            icon: Icons.dns_outlined,
          ),
          _AdminNavModule(
            index: 4,
            title: 'Şikayet Merkezi',
            subtitle: 'Kullanıcı ve içerik raporları',
            icon: Icons.flag_outlined,
            badge: openReportsCount,
          ),
          _AdminNavModule(
            index: 5,
            title: 'Küresel Duyurular',
            subtitle: '${data.allAnnouncements.length} aktif sistem duyurusu',
            icon: Icons.campaign_outlined,
          ),
          _AdminNavModule(
            index: 6,
            title: 'Güvenlik & Denetim',
            subtitle: 'Audit izi ve Ghost Guard kayıtları',
            icon: Icons.shield_outlined,
            badge: threatsCount,
          ),
        ];

        final currentMod = modules[_activeModule.clamp(0, modules.length - 1)];

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 900;

            if (isDesktop) {
              return Scaffold(
                backgroundColor: AppColors.background,
                body: Row(
                  children: [
                    _buildDesktopSidebar(data, modules),
                    Expanded(
                      child: Column(
                        children: [
                          _buildTopHeader(currentMod, isDesktop: true),
                          Expanded(
                            child: SingleChildScrollView(
                              padding:
                                  const EdgeInsets.fromLTRB(28, 24, 28, 48),
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 1140),
                                  child: _buildActiveModuleContent(
                                      data, users, openReportsCount),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return Scaffold(
              backgroundColor: AppColors.background,
              appBar: PreferredSize(
                preferredSize: const Size.fromHeight(114),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    border:
                        Border(bottom: BorderSide(color: AppColors.border)),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildTopHeader(currentMod, isDesktop: false),
                        SizedBox(
                          height: 46,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                            itemCount: modules.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final m = modules[i];
                              final selected = _activeModule == m.index;
                              return InkWell(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.pill),
                                onTap: () =>
                                    setState(() => _activeModule = m.index),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AppColors.accent
                                        : AppColors.surfaceAlt,
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.pill),
                                    border: Border.all(
                                      color: selected
                                          ? AppColors.accent
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        m.icon,
                                        size: 15,
                                        color: selected
                                            ? Colors.white
                                            : AppColors.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        m.title,
                                        style: TextStyle(
                                          color: selected
                                              ? Colors.white
                                              : AppColors.textPrimary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (m.badge > 0) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: selected
                                                ? Colors.white.withOpacity(0.24)
                                                : AppColors.errorColor,
                                            borderRadius: BorderRadius.circular(
                                                AppRadius.pill),
                                          ),
                                          child: Text(
                                            '${m.badge}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              body: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
                child:
                    _buildActiveModuleContent(data, users, openReportsCount),
              ),
            );
          },
        );
      },
    );
  }

  // ===========================================================================
  // SIDEBAR & ÜST ÇUBUK
  // ===========================================================================

  Widget _buildDesktopSidebar(
      AppDataService data, List<_AdminNavModule> modules) {
    final admin = data.currentUser;
    return Container(
      width: 268,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 20, 16, 16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: AppColors.neonGradient,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    alignment: Alignment.center,
                    child: const GhostLogo(
                        size: 26, showText: false, glow: false),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'GHOST CONSOLE',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: AppColors.successColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'RBAC Admin Yetkili',
                              style: TextStyle(
                                color: AppColors.successColor,
                                fontSize: 11.5,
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
            ),
            Divider(height: 1, color: AppColors.border),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                children: [
                  const GhostSectionHeader(
                    title: 'Yönetim Modülleri',
                    padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
                  ),
                  for (final m in modules)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _SidebarTile(
                        module: m,
                        selected: _activeModule == m.index,
                        onTap: () => setState(() => _activeModule = m.index),
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    GhostAvatar(
                      imageUrl: admin.profileImageUrl,
                      name: admin.fullName,
                      size: 36,
                      isOnline: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            admin.fullName.isNotEmpty
                                ? admin.fullName
                                : 'Süper Yönetici',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '@${admin.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GhostIconButton(
                      icon: Icons.logout_rounded,
                      size: 32,
                      tooltip: 'Konsoldan çık',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeader(_AdminNavModule currentMod,
      {required bool isDesktop}) {
    return Container(
      height: 66,
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 28 : 12),
      decoration: isDesktop
          ? BoxDecoration(
              color: AppColors.surface,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            )
          : null,
      child: Row(
        children: [
          if (!isDesktop) ...[
            GhostIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Geri',
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppL10n.of(context).s(currentMod.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: isDesktop ? 19 : 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                if (isDesktop)
                  Text(
                    AppL10n.of(context).s(currentMod.subtitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
              ],
            ),
          ),
          if (_syncingConsole)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accent,
                ),
              ),
            )
          else
            GhostButton.secondary(
              label: isDesktop ? 'Bulutu Yenile' : 'Yenile',
              icon: Icons.sync_rounded,
              compact: true,
              onPressed: _refreshConsoleData,
            ),
          if (isDesktop) ...[
            const SizedBox(width: 8),
            GhostButton.ghost(
              label: 'Uygulamaya Dön',
              icon: Icons.arrow_back_rounded,
              compact: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveModuleContent(
    AppDataService data,
    List<GhostUserModel> users,
    int openReportsCount,
  ) {
    switch (_activeModule) {
      case 0:
        return _buildOverviewModule(data, users, openReportsCount);
      case 1:
        return _buildUsersModule(data, users);
      case 2:
        return _buildPostsModerationModule(data);
      case 3:
        return _buildServersModule(data);
      case 4:
        return _buildReportsModule(data, users);
      case 5:
        return _buildAnnouncementsModule(data);
      case 6:
        return _buildSecurityAndAuditModule();
      default:
        return _buildOverviewModule(data, users, openReportsCount);
    }
  }

  // ===========================================================================
  // MODÜL 0: GENEL BAKIŞ & ANALİTİK
  // ===========================================================================

  Widget _buildOverviewModule(
    AppDataService data,
    List<GhostUserModel> users,
    int openReportsCount,
  ) {
    final onlineUsers = users.where((u) => u.isOnline).length;
    final verifiedUsers = users.where((u) => u.isVerified).length;
    final badgedUsers = users.where((u) => u.badge.isNotEmpty).length;
    final bannedUsers = users.where((u) => u.isBanned).length;

    final posts = data.posts;
    final mediaPosts = posts
        .where((p) =>
            (p.imageUrl != null && p.imageUrl!.isNotEmpty) ||
            (p.videoUrl != null && p.videoUrl!.isNotEmpty))
        .length;
    final servers = data.getServers();
    final verifiedServers = servers.where((s) => s.isVerified).length;
    final threats = GhostGuardService.threatHistory;
    final resolvedReports =
        _reports.where((r) => r['status'] == 'resolved').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hoş geldiniz & durum bandı
        GhostCard(
          gradient: LinearGradient(
            colors: [
              AppColors.accent.withOpacity(0.18),
              AppColors.secondaryNeonPurple.withOpacity(0.06),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderColor: AppColors.accent.withOpacity(0.35),
          child: Wrap(
            spacing: 16,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: AppColors.neonGradient,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: const Icon(Icons.verified_user_rounded,
                        color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'GHOST CHAT Kurumsal Komuta Merkezi',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Proje: ghost-chat-ae9f9 · Tüm yönetici eylemleri Firestore ve değiştirilemez denetim izi ile senkronize edilir.',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  GhostButton.secondary(
                    label: 'Duyuru Yayınla',
                    icon: Icons.campaign_outlined,
                    compact: true,
                    onPressed: () => setState(() => _activeModule = 5),
                  ),
                  GhostButton(
                    label: 'Raporları Dışa Aktar',
                    icon: Icons.download_rounded,
                    compact: true,
                    onPressed: () => _exportPlatformSnapshot(users, data),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 6 KPI Kartı
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 900
                ? 3
                : (c.maxWidth >= 560 ? 2 : 1);
            const gap = AppSpacing.md;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(
                  width: w,
                  child: _KpiCard(
                    label: 'Toplam Kullanıcı',
                    value: '${users.length}',
                    caption: '$onlineUsers çevrimiçi · $bannedUsers yasaklı',
                    icon: Icons.people_alt_outlined,
                    color: AppColors.accent,
                    onTap: () => setState(() => _activeModule = 1),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiCard(
                    label: 'Onaylı & Rozetli',
                    value: '$verifiedUsers',
                    caption: '$badgedUsers özel unvanlı üye',
                    icon: Icons.verified_outlined,
                    color: AppColors.infoColor,
                    onTap: () => setState(() {
                      _userFilter = 'verified';
                      _activeModule = 1;
                    }),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiCard(
                    label: 'Topluluk Gönderileri',
                    value: '${posts.length}',
                    caption: '$mediaPosts görsel/video paylaşımı',
                    icon: Icons.dynamic_feed_rounded,
                    color: const Color(0xFF10B981),
                    onTap: () => setState(() => _activeModule = 2),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiCard(
                    label: 'Aktif Sunucular',
                    value: '${servers.length}',
                    caption: '$verifiedServers onaylı topluluk sunucusu',
                    icon: Icons.dns_outlined,
                    color: const Color(0xFF06B6D4),
                    onTap: () => setState(() => _activeModule = 3),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiCard(
                    label: 'Bekleyen Şikayetler',
                    value: '$openReportsCount',
                    caption: '$resolvedReports şikayet çözüme kavuşturuldu',
                    icon: Icons.flag_outlined,
                    color: openReportsCount > 0
                        ? AppColors.warningColor
                        : AppColors.successColor,
                    onTap: () => setState(() => _activeModule = 4),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiCard(
                    label: 'Ghost Guard & Denetim',
                    value: '${threats.length + _auditLogs.length}',
                    caption:
                        '${threats.length} tehdit engellendi · ${_auditLogs.length} denetim izi',
                    icon: Icons.shield_outlined,
                    color: const Color(0xFFF43F5E),
                    onTap: () => setState(() => _activeModule = 6),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xl),

        // Analitik Dağılım + Sistem Sağlığı yan yana
        LayoutBuilder(
          builder: (context, c) {
            final stacked = c.maxWidth < 800;
            final analyticsCard = _buildAnalyticsBreakdownCard(
              totalUsers: users.length,
              onlineUsers: onlineUsers,
              verifiedUsers: verifiedUsers,
              badgedUsers: badgedUsers,
              totalPosts: posts.length,
              mediaPosts: mediaPosts,
              openReports: openReportsCount,
              resolvedReports: resolvedReports,
            );
            final healthCard = _buildSystemHealthCard(data);

            if (stacked) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  analyticsCard,
                  const SizedBox(height: AppSpacing.lg),
                  healthCard,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: analyticsCard),
                const SizedBox(width: AppSpacing.lg),
                Expanded(flex: 5, child: healthCard),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildAnalyticsBreakdownCard({
    required int totalUsers,
    required int onlineUsers,
    required int verifiedUsers,
    required int badgedUsers,
    required int totalPosts,
    required int mediaPosts,
    required int openReports,
    required int resolvedReports,
  }) {
    double ratio(int part, int whole) =>
        whole <= 0 ? 0.0 : (part / whole).clamp(0.0, 1.0);

    final totalReps = openReports + resolvedReports;

    return GhostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: AppColors.accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Platform Metrikleri ve Dağılım Analizi',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const GhostChip(label: 'Canlı Veri', color: AppColors.successColor),
            ],
          ),
          const SizedBox(height: 18),
          _MetricBarRow(
            label: 'Çevrimiçi Aktiflik Oranı',
            trailing: '$onlineUsers / $totalUsers kullanıcı',
            progress: ratio(onlineUsers, totalUsers),
            color: AppColors.successColor,
          ),
          const SizedBox(height: 14),
          _MetricBarRow(
            label: 'Doğrulanmış (Mavi Tik) Hesap Oranı',
            trailing: '$verifiedUsers / $totalUsers kullanıcı',
            progress: ratio(verifiedUsers, totalUsers),
            color: AppColors.infoColor,
          ),
          const SizedBox(height: 14),
          _MetricBarRow(
            label: 'Özel Rozetli Topluluk Üyeleri',
            trailing: '$badgedUsers / $totalUsers kullanıcı',
            progress: ratio(badgedUsers, totalUsers),
            color: AppColors.accent,
          ),
          const SizedBox(height: 14),
          _MetricBarRow(
            label: 'Zengin Medyalı Gönderi Oranı (Görsel & Video)',
            trailing: '$mediaPosts / $totalPosts gönderi',
            progress: ratio(mediaPosts, totalPosts),
            color: const Color(0xFF10B981),
          ),
          const SizedBox(height: 14),
          _MetricBarRow(
            label: 'Şikayet Çözümleme Performansı',
            trailing: totalReps == 0
                ? 'Bekleyen kayıt yok (%100)'
                : '$resolvedReports / $totalReps tamamlandı',
            progress: totalReps == 0 ? 1.0 : ratio(resolvedReports, totalReps),
            color: AppColors.warningColor,
          ),
        ],
      ),
    );
  }

  Widget _buildSystemHealthCard(AppDataService data) {
    return GhostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.monitor_heart_outlined,
                  color: AppColors.successColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Altyapı ve Güvenlik Kontrolleri',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _HealthStatusRow(
            title: 'Uçtan Uca Şifreleme (E2EE)',
            subtitle: 'X25519 ECDH + AES-256-GCM aktif',
            statusLabel: 'Çalışıyor',
            color: AppColors.successColor,
          ),
          Divider(height: 18, color: AppColors.border),
          const _HealthStatusRow(
            title: 'WebRTC Mesh Sesli Odalar',
            subtitle: 'Çoklu P2P ses, kamera ve ekran paylaşımı',
            statusLabel: 'Aktif',
            color: AppColors.successColor,
          ),
          Divider(height: 18, color: AppColors.border),
          const _HealthStatusRow(
            title: 'Firebase Custom Claims RBAC',
            subtitle: 'Sunucu imzalı JWT yetki doğrulaması',
            statusLabel: 'Korumalı',
            color: AppColors.infoColor,
          ),
          Divider(height: 18, color: AppColors.border),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ghost Guard Oltalama Kalkanı',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Zararlı URL ve sahte domain taraması',
                      style: TextStyle(
                          color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Switch(
                value: data.urlProtectionEnabled,
                onChanged: (val) => data.toggleUrlProtection(val),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Otomatik Spam & Bot Filtresi',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Akıştaki şüpheli spam içerikleri gizler',
                      style: TextStyle(
                          color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Switch(
                value: data.spamFilterEnabled,
                onChanged: (val) => data.toggleSpamFilter(val),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _exportPlatformSnapshot(
      List<GhostUserModel> users, AppDataService data) {
    final snapshot = {
      'exportedAt': DateTime.now().toIso8601String(),
      'project': 'ghost-chat-ae9f9',
      'summary': {
        'totalUsers': users.length,
        'verifiedUsers': users.where((u) => u.isVerified).length,
        'bannedUsers': users.where((u) => u.isBanned).length,
        'totalPosts': data.posts.length,
        'totalServers': data.getServers().length,
        'openReports':
            _reports.where((r) => (r['status'] ?? 'open') == 'open').length,
      },
      'users': users
          .map((u) => {
                'uid': u.uid,
                'username': u.username,
                'fullName': u.fullName,
                'email': u.email,
                'isVerified': u.isVerified,
                'badge': u.badge,
                'isBanned': u.isBanned,
              })
          .toList(),
    };
    final pretty = const JsonEncoder.withIndent('  ').convert(snapshot);
    Clipboard.setData(ClipboardData(text: pretty));
    showGhostToast(
      context,
      'Platform yönetim raporu (JSON) panoya kopyalandı.',
      type: GhostToastType.success,
    );
  }

  // ===========================================================================
  // MODÜL 1: KULLANICI YÖNETİMİ
  // ===========================================================================

  Widget _buildUsersModule(AppDataService data, List<GhostUserModel> users) {
    final q = _userSearch.trim().toLowerCase();
    var filtered = users.where((u) {
      if (_userFilter == 'online' && !u.isOnline) return false;
      if (_userFilter == 'verified' && !u.isVerified) return false;
      if (_userFilter == 'badged' && u.badge.isEmpty) return false;
      if (_userFilter == 'banned' && !u.isBanned) return false;
      if (q.isEmpty) return true;
      return u.username.toLowerCase().contains(q) ||
          u.fullName.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          u.uid.toLowerCase().contains(q) ||
          u.badge.toLowerCase().contains(q);
    }).toList();

    if (_userSort == 'followers') {
      filtered.sort((a, b) => b.followersCount.compareTo(a.followersCount));
    } else if (_userSort == 'posts') {
      filtered.sort((a, b) => b.postsCount.compareTo(a.postsCount));
    } else if (_userSort == 'name') {
      filtered.sort((a, b) =>
          a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: GhostSearchField(
                      controller: _userSearchCtrl,
                      hint:
                          'Kullanıcı adı, ad soyad, e-posta, UID veya rozet ara...',
                      onChanged: (v) => setState(() => _userSearch = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  PopupMenuButton<String>(
                    tooltip: 'Sırala',
                    onSelected: (v) => setState(() => _userSort = v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'default', child: Text('Varsayılan Sıra')),
                      PopupMenuItem(
                          value: 'followers', child: Text('En Çok Takipçi')),
                      PopupMenuItem(
                          value: 'posts', child: Text('En Çok Gönderi')),
                      PopupMenuItem(
                          value: 'name', child: Text('İsme Göre (A-Z)')),
                    ],
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.sort_rounded,
                              size: 18, color: AppColors.textSecondary),
                          const SizedBox(width: 6),
                          Text(
                            'Sırala',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterChipBtn(
                    label: 'Tümü (${users.length})',
                    active: _userFilter == 'all',
                    onTap: () => setState(() => _userFilter = 'all'),
                  ),
                  _FilterChipBtn(
                    label:
                        'Çevrimiçi (${users.where((u) => u.isOnline).length})',
                    active: _userFilter == 'online',
                    onTap: () => setState(() => _userFilter = 'online'),
                  ),
                  _FilterChipBtn(
                    label:
                        'Mavi Tik (${users.where((u) => u.isVerified).length})',
                    active: _userFilter == 'verified',
                    onTap: () => setState(() => _userFilter = 'verified'),
                  ),
                  _FilterChipBtn(
                    label:
                        'Rozetli (${users.where((u) => u.badge.isNotEmpty).length})',
                    active: _userFilter == 'badged',
                    onTap: () => setState(() => _userFilter = 'badged'),
                  ),
                  _FilterChipBtn(
                    label:
                        'Yasaklı (${users.where((u) => u.isBanned).length})',
                    active: _userFilter == 'banned',
                    color: AppColors.errorColor,
                    onTap: () => setState(() => _userFilter = 'banned'),
                  ),
                ],
              ),
            ],
          ),
        ),
        GhostSectionHeader(
          title: 'Hesap Listesi',
          trailing: Text(
            '${filtered.length} kullanıcı gösteriliyor',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
        if (filtered.isEmpty)
          const GhostCard(
            child: GhostEmptyState(
              icon: Icons.person_search_outlined,
              title: 'Kullanıcı bulunamadı',
              message: 'Arama sorgusunu veya filtreyi değiştirip tekrar deneyin.',
            ),
          )
        else
          GhostCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < filtered.length; i++) ...[
                  if (i > 0) Divider(color: AppColors.border, height: 1),
                  _buildUserRow(context, filtered[i], data),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildUserRow(
      BuildContext context, GhostUserModel u, AppDataService data) {
    final isBanned = u.isBanned;
    final isVerified = u.isVerified;
    final hasBadge = u.badge.isNotEmpty;
    final shortUid = u.uid.length > 10 ? '${u.uid.substring(0, 10)}…' : u.uid;

    final info = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GhostAvatar(
          imageUrl: u.profileImageUrl,
          name: u.fullName,
          size: 44,
          isOnline: u.isOnline,
          onTap: () => GhostUserQuickSheet.show(context, u),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      u.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                  if (isVerified) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.verified_rounded,
                        color: AppColors.infoColor, size: 16),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '@${u.username}',
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 12.5),
                  ),
                  if (u.email.isNotEmpty)
                    Text(
                      '· ${u.email}',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: u.uid));
                      showGhostToast(context, 'UID kopyalandı: ${u.uid}');
                    },
                    child: Text(
                      '· ID: $shortUid',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
              if (hasBadge || isBanned) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (isBanned)
                      GhostChip(
                        label: u.banReason.isNotEmpty
                            ? 'Yasaklı: ${u.banReason}'
                            : 'Yasaklı Hesap',
                        color: AppColors.errorColor,
                      ),
                    if (hasBadge) GhostChip(label: u.badge),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final actions = Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        GhostIconButton(
          icon: Icons.visibility_outlined,
          size: 36,
          tooltip: 'Profil kartını incele',
          background: AppColors.surfaceAlt,
          onPressed: () => GhostUserQuickSheet.show(context, u),
        ),
        GhostButton.secondary(
          label: isVerified ? 'Tiki Kaldır' : 'Mavi Tik',
          icon: isVerified
              ? Icons.remove_done_rounded
              : Icons.verified_outlined,
          compact: true,
          onPressed: () {
            data.toggleUserVerification(u.uid);
            setState(() {
              _cloudUsers = _cloudUsers
                  .map((x) =>
                      x.uid == u.uid ? x.copyWith(isVerified: !isVerified) : x)
                  .toList();
            });
            showGhostToast(
              context,
              isVerified
                  ? '@${u.username} doğrulaması kaldırıldı.'
                  : '@${u.username} hesabına mavi tik verildi.',
              type: GhostToastType.success,
            );
          },
        ),
        GhostButton.secondary(
          label: 'Rozet',
          icon: Icons.workspace_premium_outlined,
          compact: true,
          onPressed: () => _showBadgeDialog(context, u, data),
        ),
        isBanned
            ? GhostButton.secondary(
                label: 'Yasağı Aç',
                icon: Icons.lock_open_rounded,
                compact: true,
                onPressed: () => _showBanDialog(u, data),
              )
            : GhostButton.danger(
                label: 'Yasakla',
                icon: Icons.block_rounded,
                compact: true,
                onPressed: () => _showBanDialog(u, data),
              ),
      ],
    );

    return Container(
      color: isBanned ? AppColors.errorColor.withOpacity(0.05) : null,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 700) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: AppSpacing.md),
                Align(alignment: Alignment.centerLeft, child: actions),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: AppSpacing.lg),
              actions,
            ],
          );
        },
      ),
    );
  }

  Future<void> _showBanDialog(GhostUserModel u, AppDataService data) async {
    if (u.isBanned) {
      final ok = await showGhostConfirm(
        context,
        title: 'Hesap yasağı kaldırılsın mı?',
        message: '@${u.username} yeniden platforma erişebilecek.',
        confirmLabel: 'Yasağı Kaldır',
      );
      if (!ok) return;
      data.toggleUserBan(u.uid);
      setState(() {
        _cloudUsers = _cloudUsers
            .map((x) =>
                x.uid == u.uid ? x.copyWith(isBanned: false, banReason: '') : x)
            .toList();
      });
      if (mounted) {
        showGhostToast(context, '@${u.username} yasağı kaldırıldı.',
            type: GhostToastType.success);
      }
      return;
    }

    final reasonCtrl = TextEditingController(
        text: 'Topluluk kuralları ve güvenlik politikası ihlali');
    const presets = [
      'Spam veya otomatik bot aktivitesi',
      'Oltalama (Phishing) / zararlı bağlantı paylaşımı',
      'Taciz, nefret söylemi veya tehdit',
      'Sahte kimlik / yönetici taklidi',
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('@${u.username} hesabını askıya al'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Askıya alma gerekçesi Firestore üzerine kaydedilir ve denetim izine işlenir:',
                  style:
                      TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: presets
                      .map(
                        (p) => ActionChip(
                          label:
                              Text(p, style: const TextStyle(fontSize: 11.5)),
                          onPressed: () => reasonCtrl.text = p,
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 14),
                GhostTextField(
                  controller: reasonCtrl,
                  label: 'Yasaklama gerekçesi',
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          GhostButton.ghost(
            label: 'Vazgeç',
            compact: true,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          GhostButton.danger(
            label: 'Hesabı Yasakla',
            icon: Icons.block_rounded,
            compact: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed != true) return;

    final effectiveReason =
        reason.isEmpty ? 'Yönetici tarafından askıya alındı.' : reason;
    data.toggleUserBan(u.uid, reason: effectiveReason);
    setState(() {
      _cloudUsers = _cloudUsers
          .map((x) => x.uid == u.uid
              ? x.copyWith(isBanned: true, banReason: effectiveReason)
              : x)
          .toList();
    });
    if (mounted) {
      showGhostToast(
        context,
        '@${u.username} hesabı yasaklandı.',
        type: GhostToastType.warning,
      );
    }
  }

  void _showBadgeDialog(
      BuildContext context, GhostUserModel u, AppDataService data) {
    final customCtrl = TextEditingController(text: u.badge);

    void applyBadge(String badge) {
      data.setUserBadge(u.uid, badge);
      setState(() {
        _cloudUsers = _cloudUsers
            .map((x) => x.uid == u.uid ? x.copyWith(badge: badge) : x)
            .toList();
      });
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 12, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Rozet ve Unvan Ata: ${u.fullName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  GhostIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Kapat',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Seçilen rozet anında Firestore profil dokümanına ve tüm gönderilere yansır.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _availableBadges.map((badge) {
                  final isSelected = u.badge == badge;
                  return ChoiceChip(
                    label: Text(
                      badge,
                      style: TextStyle(
                        color:
                            isSelected ? Colors.white : AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    selected: isSelected,
                    showCheckmark: false,
                    selectedColor: AppColors.accent,
                    backgroundColor: AppColors.surfaceAlt,
                    side: BorderSide(
                        color: isSelected ? AppColors.accent : AppColors.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.pill)),
                    onSelected: (selected) {
                      applyBadge(selected ? badge : '');
                      Navigator.pop(ctx);
                      showGhostToast(
                        context,
                        selected
                            ? '${u.fullName} kullanıcısına "$badge" rozeti tanımlandı.'
                            : '${u.fullName} rozeti kaldırıldı.',
                        type: GhostToastType.success,
                      );
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: GhostTextField(
                      controller: customCtrl,
                      label: 'Özel rozet / kurumsal unvan',
                      hint: 'Örn. 🌟 TAKE OFF JÜRİ / PARTNER',
                      onSubmitted: (_) {
                        applyBadge(customCtrl.text.trim());
                        Navigator.pop(ctx);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  GhostButton(
                    label: 'Kaydet',
                    onPressed: () {
                      applyBadge(customCtrl.text.trim());
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
              if (u.badge.isNotEmpty) ...[
                const SizedBox(height: 12),
                GhostButton.ghost(
                  label: 'Mevcut rozeti kaldır',
                  icon: Icons.delete_outline_rounded,
                  compact: true,
                  onPressed: () {
                    applyBadge('');
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 400), customCtrl.dispose);
    });
  }

  // ===========================================================================
  // MODÜL 2: İÇERİK MODERASYONU (GÖNDERİLER)
  // ===========================================================================

  Widget _buildPostsModerationModule(AppDataService data) {
    final q = _postSearch.trim().toLowerCase();
    final posts = data.posts.where((p) {
      final hasMedia = (p.imageUrl != null && p.imageUrl!.isNotEmpty) ||
          (p.videoUrl != null && p.videoUrl!.isNotEmpty);
      final isFlagged =
          GhostGuardService.instance.scanTextForMaliciousLinks(p.content).isThreat;
      if (_postFilter == 'media' && !hasMedia) return false;
      if (_postFilter == 'flagged' && !isFlagged) return false;
      if (q.isEmpty) return true;
      return p.content.toLowerCase().contains(q) ||
          p.authorUsername.toLowerCase().contains(q) ||
          p.authorName.toLowerCase().contains(q) ||
          (p.tag?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GhostSearchField(
                controller: _postSearchCtrl,
                hint: 'Gönderi içeriği, #etiket veya @yazar ara...',
                onChanged: (v) => setState(() => _postSearch = v),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterChipBtn(
                    label: 'Tüm Gönderiler (${data.posts.length})',
                    active: _postFilter == 'all',
                    onTap: () => setState(() => _postFilter = 'all'),
                  ),
                  _FilterChipBtn(
                    label: 'Görsel / Video İçerenler',
                    active: _postFilter == 'media',
                    onTap: () => setState(() => _postFilter = 'media'),
                  ),
                  _FilterChipBtn(
                    label: 'Şüpheli Bağlantı (Ghost Guard)',
                    active: _postFilter == 'flagged',
                    color: AppColors.errorColor,
                    onTap: () => setState(() => _postFilter = 'flagged'),
                  ),
                ],
              ),
            ],
          ),
        ),
        GhostSectionHeader(
          title: 'Akış Gönderileri',
          trailing: Text(
            '${posts.length} kayıt',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
        if (posts.isEmpty)
          const GhostCard(
            child: GhostEmptyState(
              icon: Icons.article_outlined,
              title: 'Gönderi bulunamadı',
              message: 'Seçili filtreyle eşleşen bir gönderi yok.',
            ),
          )
        else
          GhostCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < posts.length; i++) ...[
                  if (i > 0) Divider(color: AppColors.border, height: 1),
                  _buildPostModRow(posts[i], data),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPostModRow(GhostPostModel p, AppDataService data) {
    final scan =
        GhostGuardService.instance.scanTextForMaliciousLinks(p.content);
    final hasImage = p.imageUrl != null && p.imageUrl!.isNotEmpty;
    final hasVideo = p.videoUrl != null && p.videoUrl!.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GhostAvatar(imageUrl: p.authorAvatar, name: p.authorName, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      p.authorName,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      '@${p.authorUsername} · ${_fmtDate(p.createdAt)}',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                    if (p.tag != null && p.tag!.isNotEmpty)
                      GhostChip(label: p.tag!),
                    if (hasImage)
                      const GhostChip(
                          label: 'Görsel',
                          icon: Icons.image_outlined,
                          color: AppColors.infoColor),
                    if (hasVideo)
                      const GhostChip(
                          label: 'Video',
                          icon: Icons.videocam_outlined,
                          color: AppColors.successColor),
                    if (scan.isThreat)
                      const GhostChip(
                          label: 'Şüpheli Link',
                          icon: Icons.warning_amber_rounded,
                          color: AppColors.errorColor),
                  ],
                ),
                if (p.content.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    p.content,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  '❤️ ${p.likesCount} beğeni · 💬 ${p.commentsCount} yorum · ID: ${p.id}',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          GhostButton.danger(
            label: 'Kaldır',
            icon: Icons.delete_outline_rounded,
            compact: true,
            onPressed: () async {
              final ok = await showGhostConfirm(
                context,
                title: 'Gönderi moderasyonla kaldırılsın mı?',
                message:
                    '@${p.authorUsername} kullanıcısının bu gönderisi kalıcı olarak silinecek ve denetim izine kaydedilecek.',
                confirmLabel: 'Gönderiyi Sil',
                destructive: true,
              );
              if (!ok) return;
              data.adminDeletePost(p.id);
              if (mounted) {
                showGhostToast(context, 'Gönderi yayından kaldırıldı.',
                    type: GhostToastType.success);
              }
            },
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // MODÜL 3: SUNUCU & SES ODALARI YÖNETİMİ
  // ===========================================================================

  Widget _buildServersModule(AppDataService data) {
    final q = _serverSearch.trim().toLowerCase();
    final servers = data.getServers().where((s) {
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.code.toLowerCase().contains(q) ||
          s.category.toLowerCase().contains(q) ||
          s.description.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(14),
          child: GhostSearchField(
            controller: _serverSearchCtrl,
            hint: 'Sunucu adı, davet kodu veya kategori ara...',
            onChanged: (v) => setState(() => _serverSearch = v),
          ),
        ),
        GhostSectionHeader(
          title: 'Topluluk Sunucuları',
          trailing: Text(
            '${servers.length} sunucu',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
        if (servers.isEmpty)
          const GhostCard(
            child: GhostEmptyState(
              icon: Icons.dns_outlined,
              title: 'Sunucu bulunamadı',
              message: 'Kayıtlı veya aramayla eşleşen topluluk sunucusu yok.',
            ),
          )
        else
          GhostCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < servers.length; i++) ...[
                  if (i > 0) Divider(color: AppColors.border, height: 1),
                  _buildServerRow(servers[i], data),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildServerRow(GhostServer s, AppDataService data) {
    final channels = data.getChannels(s.id);
    final voiceCount = channels.where((c) => c.type == 'voice').length;
    final textCount = channels.length - voiceCount;
    final membersCount = data.getMembers(s.id).length;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, c) {
          final info = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(s.iconEmoji, style: const TextStyle(fontSize: 22)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          s.name,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        if (s.isVerified)
                          const GhostChip(
                            label: 'Onaylı Sunucu',
                            icon: Icons.verified_rounded,
                            color: AppColors.infoColor,
                          ),
                        GhostChip(
                            label: s.category, color: AppColors.textSecondary),
                      ],
                    ),
                    if (s.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        s.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: AppColors.textSecondary, fontSize: 13),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      'Üye: ${membersCount > 0 ? membersCount : s.memberCount} · '
                      '$textCount metin / $voiceCount ses kanalı · '
                      'Kod: ${s.code.isNotEmpty ? s.code : "-"}',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          );

          final actions = Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              GhostButton.secondary(
                label: s.isVerified ? 'Onayı Kaldır' : 'Onayla',
                icon: Icons.verified_outlined,
                compact: true,
                onPressed: () {
                  data.adminToggleServerVerify(s.id);
                  showGhostToast(
                    context,
                    s.isVerified
                        ? '${s.name} sunucu onayı kaldırıldı.'
                        : '${s.name} onaylı topluluk yapıldı.',
                    type: GhostToastType.success,
                  );
                },
              ),
              GhostButton.danger(
                label: 'Kapat',
                icon: Icons.delete_forever_outlined,
                compact: true,
                onPressed: () async {
                  final ok = await showGhostConfirm(
                    context,
                    title: '"${s.name}" sunucusu kapatılsın mı?',
                    message:
                        'Sunucu ve bağlı tüm kanallar kalıcı olarak kaldırılacak.',
                    confirmLabel: 'Sunucuyu Kapat',
                    destructive: true,
                  );
                  if (!ok) return;
                  data.adminDeleteServer(s.id);
                  if (context.mounted) {
                    showGhostToast(context, '${s.name} sunucusu kapatıldı.',
                        type: GhostToastType.warning);
                  }
                },
              ),
            ],
          );

          if (c.maxWidth < 680) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 12),
                actions,
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: 16),
              actions,
            ],
          );
        },
      ),
    );
  }

  // ===========================================================================
  // MODÜL 4: ŞİKAYET & RAPOR MERKEZİ
  // ===========================================================================

  Widget _buildReportsModule(
      AppDataService data, List<GhostUserModel> users) {
    final filtered = _reports.where((r) {
      final st = '${r['status'] ?? 'open'}';
      if (_reportFilter == 'all') return true;
      return st == _reportFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterChipBtn(
                    label:
                        'Bekleyen (${_reports.where((r) => (r['status'] ?? 'open') == 'open').length})',
                    active: _reportFilter == 'open',
                    color: AppColors.warningColor,
                    onTap: () => setState(() => _reportFilter = 'open'),
                  ),
                  _FilterChipBtn(
                    label:
                        'Çözülen (${_reports.where((r) => r['status'] == 'resolved').length})',
                    active: _reportFilter == 'resolved',
                    color: AppColors.successColor,
                    onTap: () => setState(() => _reportFilter = 'resolved'),
                  ),
                  _FilterChipBtn(
                    label:
                        'Reddedilen (${_reports.where((r) => r['status'] == 'dismissed').length})',
                    active: _reportFilter == 'dismissed',
                    onTap: () => setState(() => _reportFilter = 'dismissed'),
                  ),
                  _FilterChipBtn(
                    label: 'Tümü (${_reports.length})',
                    active: _reportFilter == 'all',
                    onTap: () => setState(() => _reportFilter = 'all'),
                  ),
                ],
              ),
              GhostButton.ghost(
                label: 'Listeyi Yenile',
                icon: Icons.refresh_rounded,
                compact: true,
                onPressed: _refreshConsoleData,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (filtered.isEmpty)
          const GhostCard(
            child: GhostEmptyState(
              icon: Icons.task_alt_rounded,
              title: 'Bu kategoride şikayet yok',
              message:
                  'Kullanıcıların bildirdiği gönderi, mesaj ve hesap raporları anlık olarak burada listelenir.',
            ),
          )
        else
          GhostCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < filtered.length; i++) ...[
                  if (i > 0) Divider(color: AppColors.border, height: 1),
                  _buildReportRow(filtered[i], data),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildReportRow(Map<String, dynamic> r, AppDataService data) {
    final id = '${r['id'] ?? r['_docId'] ?? ''}';
    final status = '${r['status'] ?? 'open'}';
    final isOpen = status == 'open';
    final targetType = '${r['targetType'] ?? 'content'}';
    final targetId = '${r['targetId'] ?? ''}';
    final targetLabel = '${r['targetLabel'] ?? targetId}';

    Future<void> markStatus(String nextStatus, {String? auditNote}) async {
      if (id.isEmpty) return;
      await FirestoreService.resolveReport(id, nextStatus);
      await FirestoreService.logAdminAudit(
        action: nextStatus == 'resolved' ? 'RAPOR_COZULDU' : 'RAPOR_REDDEDILDI',
        targetLabel: targetLabel,
        details: auditNote ?? 'Rapor ID: $id',
        adminUsername: data.currentUser.username,
      );
      await _refreshConsoleData();
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: (isOpen
                          ? AppColors.warningColor
                          : AppColors.successColor)
                      .withOpacity(0.14),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  isOpen ? Icons.flag_rounded : Icons.task_alt_rounded,
                  color:
                      isOpen ? AppColors.warningColor : AppColors.successColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        GhostChip(
                          label: targetType.toUpperCase(),
                          color: targetType == 'user'
                              ? AppColors.errorColor
                              : AppColors.infoColor,
                        ),
                        Text(
                          targetLabel,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Gerekçe: ${r['reason'] ?? '-'}',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if ('${r['details'] ?? ''}'.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        'Açıklama: ${r['details']}',
                        style: TextStyle(
                            color: AppColors.textSecondary, fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'Bildiren UID: ${r['reporterUid'] ?? '-'} · Tarih: ${r['createdAt'] ?? '-'}',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (!isOpen)
                GhostChip(
                  label: status == 'resolved' ? 'Çözüldü' : 'Reddedildi',
                  color: status == 'resolved'
                      ? AppColors.successColor
                      : AppColors.textMuted,
                ),
            ],
          ),
          if (isOpen && id.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                GhostButton.secondary(
                  label: 'Yoksay',
                  compact: true,
                  onPressed: () => markStatus('dismissed'),
                ),
                GhostButton(
                  label: 'Çözüldü İşaretle',
                  icon: Icons.check_rounded,
                  compact: true,
                  onPressed: () => markStatus('resolved'),
                ),
                if (targetType == 'post' && targetId.isNotEmpty)
                  GhostButton.danger(
                    label: 'Gönderiyi Sil & Çöz',
                    icon: Icons.delete_outline_rounded,
                    compact: true,
                    onPressed: () async {
                      data.adminDeletePost(targetId,
                          reason: 'Şikayet üzerine kaldırıldı: ${r['reason']}');
                      await markStatus('resolved',
                          auditNote: 'Hedef gönderi silindi ve rapor kapatıldı');
                    },
                  ),
                if (targetType == 'user' && targetId.isNotEmpty)
                  GhostButton.danger(
                    label: 'Kullanıcıyı Yasakla & Çöz',
                    icon: Icons.block_rounded,
                    compact: true,
                    onPressed: () async {
                      data.toggleUserBan(targetId,
                          reason: 'Rapor sonucu yasaklandı: ${r['reason']}');
                      await markStatus('resolved',
                          auditNote:
                              'Hedef kullanıcı yasaklandı ve rapor kapatıldı');
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // MODÜL 5: KÜRESEL SİSTEM DUYURULARI
  // ===========================================================================

  Widget _buildAnnouncementsModule(AppDataService data) {
    final anns = data.allAnnouncements;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.campaign_rounded,
                      color: AppColors.accent, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Yeni Küresel Duyuru Yayınla',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Yayınlanan duyurular tüm kullanıcıların Ana Akış ekranının en üstünde canlı bilgi kartı olarak görünür.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterChipBtn(
                    label: '📢 Bilgilendirme',
                    active: _annPriority == 'info',
                    color: AppColors.accent,
                    onTap: () => setState(() => _annPriority = 'info'),
                  ),
                  _FilterChipBtn(
                    label: '⚡ Önemli Duyuru',
                    active: _annPriority == 'important',
                    color: AppColors.warningColor,
                    onTap: () => setState(() => _annPriority = 'important'),
                  ),
                  _FilterChipBtn(
                    label: '🛠️ Bakım / Güncelleme',
                    active: _annPriority == 'maintenance',
                    color: AppColors.infoColor,
                    onTap: () => setState(() => _annPriority = 'maintenance'),
                  ),
                  _FilterChipBtn(
                    label: '🎉 Etkinlik / Lansman',
                    active: _annPriority == 'event',
                    color: AppColors.successColor,
                    onTap: () => setState(() => _annPriority = 'event'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              GhostTextField(
                controller: _annTitleCtrl,
                label: 'Duyuru Başlığı',
                hint: 'Örn. GHOST CHAT v2.4 Sesli Oda Güncellemesi Yayında!',
              ),
              const SizedBox(height: 12),
              GhostTextField(
                controller: _annBodyCtrl,
                label: 'Duyuru Metni',
                hint: 'Kullanıcılara iletilecek kısa ve net açıklama...',
                maxLines: 3,
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: GhostButton(
                  label: 'Tüm Platformda Yayınla',
                  icon: Icons.send_rounded,
                  loading: _publishingAnn,
                  onPressed: _publishingAnn
                      ? null
                      : () async {
                          final t = _annTitleCtrl.text.trim();
                          final b = _annBodyCtrl.text.trim();
                          if (t.isEmpty || b.isEmpty) {
                            showGhostToast(
                              context,
                              'Lütfen duyuru başlığı ve metnini girin.',
                              type: GhostToastType.warning,
                            );
                            return;
                          }
                          setState(() => _publishingAnn = true);
                          await data.publishGlobalAnnouncement(
                            title: t,
                            body: b,
                            priority: _annPriority,
                          );
                          _annTitleCtrl.clear();
                          _annBodyCtrl.clear();
                          if (mounted) {
                            setState(() => _publishingAnn = false);
                            showGhostToast(
                              context,
                              'Küresel duyuru başarıyla yayınlandı!',
                              type: GhostToastType.success,
                            );
                          }
                        },
                ),
              ),
            ],
          ),
        ),
        GhostSectionHeader(
          title: 'Yayındaki Duyurular',
          trailing: Text(
            '${anns.length} duyuru',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
        if (anns.isEmpty)
          const GhostCard(
            child: GhostEmptyState(
              icon: Icons.notifications_paused_outlined,
              title: 'Aktif duyuru bulunmuyor',
              message:
                  'Yukarıdaki formu kullanarak tüm kullanıcılara anlık sistem duyurusu sabitleyebilirsiniz.',
            ),
          )
        else
          GhostCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < anns.length; i++) ...[
                  if (i > 0) Divider(color: AppColors.border, height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.campaign_rounded,
                          color: _priorityColor(anns[i].priority),
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  GhostChip(
                                    label: anns[i].priority.toUpperCase(),
                                    color: _priorityColor(anns[i].priority),
                                  ),
                                  Text(
                                    anns[i].title,
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                anns[i].body,
                                style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 13),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${anns[i].authorName} · ${_fmtDate(anns[i].createdAt)}',
                                style: TextStyle(
                                    color: AppColors.textMuted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        GhostButton.ghost(
                          label: 'Kaldır',
                          icon: Icons.delete_outline_rounded,
                          compact: true,
                          onPressed: () =>
                              data.removeGlobalAnnouncement(anns[i].id),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'important':
        return AppColors.warningColor;
      case 'maintenance':
        return AppColors.infoColor;
      case 'event':
        return AppColors.successColor;
      default:
        return AppColors.accent;
    }
  }

  // ===========================================================================
  // MODÜL 6: GÜVENLİK & DENETİM KAYITLARI (AUDIT TRAIL + GHOST GUARD)
  // ===========================================================================

  Widget _buildSecurityAndAuditModule() {
    final threats = GhostGuardService.threatHistory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _FilterChipBtn(
                label: 'Yönetici Denetim İzi (${_auditLogs.length})',
                active: _securitySubTab == 0,
                color: AppColors.accent,
                onTap: () => setState(() => _securitySubTab = 0),
              ),
              _FilterChipBtn(
                label: 'Ghost Guard Tehdit Kayıtları (${threats.length})',
                active: _securitySubTab == 1,
                color: AppColors.errorColor,
                onTap: () => setState(() => _securitySubTab = 1),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (_securitySubTab == 0) ...[
          if (_auditLogs.isEmpty)
            const GhostCard(
              child: GhostEmptyState(
                icon: Icons.fact_check_outlined,
                title: 'Henüz denetim kaydı yok',
                message:
                    'Rozet atama, mavi tik, yasaklama, gönderi silme ve duyuru işlemleri değiştirilemez (immutable) olarak burada tutulur.',
              ),
            )
          else
            GhostCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < _auditLogs.length; i++) ...[
                    if (i > 0) Divider(color: AppColors.border, height: 1),
                    _buildAuditRow(_auditLogs[i]),
                  ],
                ],
              ),
            ),
        ] else ...[
          if (threats.isEmpty)
            const GhostCard(
              child: GhostEmptyState(
                icon: Icons.verified_user_outlined,
                title: 'Aktif tehdit tespit edilmedi',
                message:
                    'Ghost Guard tüm oltalama (phishing) bağlantılarını, XSS girişimlerini ve yetkisiz erişim denemelerini izliyor.',
              ),
            )
          else
            GhostCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < threats.length; i++) ...[
                    if (i > 0) Divider(color: AppColors.border, height: 1),
                    _buildThreatRow(threats[i]),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildAuditRow(Map<String, dynamic> log) {
    final severity = '${log['severity'] ?? 'info'}';
    final color = severity == 'critical'
        ? AppColors.errorColor
        : (severity == 'warning' ? AppColors.warningColor : AppColors.infoColor);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withOpacity(0.14),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(Icons.policy_outlined, color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    GhostChip(
                      label: '${log['action'] ?? 'ISLEM'}',
                      color: color,
                    ),
                    Text(
                      '${log['targetLabel'] ?? ''}',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
                if ('${log['details'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${log['details']}',
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 12.5),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  'Yönetici: @${log['adminUsername'] ?? 'admin'} · ${log['createdAt'] ?? ''}',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThreatRow(GhostThreatLog t) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: AppColors.errorColor, size: 20),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.targetUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  t.reason,
                  style:
                      TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            '${t.timestamp.hour.toString().padLeft(2, '0')}:${t.timestamp.minute.toString().padLeft(2, '0')}',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _fmtDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d.$m.${dt.year} $h:$min';
  }
}

// =============================================================================
// YARDIMCI KURUMSAL KONSOL BİLEŞENLERİ
// =============================================================================

class _SidebarTile extends StatelessWidget {
  final _AdminNavModule module;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarTile({
    required this.module,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: AppColors.surfaceHover.withOpacity(0.5),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                module.icon,
                size: 19,
                color: selected ? AppColors.accent : AppColors.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  AppL10n.of(context).s(module.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected
                        ? AppColors.accent
                        : AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
              if (module.badge > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.errorColor,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    '${module.badge}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const _KpiCard({
    required this.label,
    required this.value,
    required this.caption,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GhostCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(icon, color: color, size: 19),
              ),
              const Spacer(),
              Icon(Icons.arrow_outward_rounded,
                  size: 16, color: AppColors.textMuted),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            value,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _MetricBarRow extends StatelessWidget {
  final String label;
  final String trailing;
  final double progress;
  final Color color;

  const _MetricBarRow({
    required this.label,
    required this.trailing,
    required this.progress,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              trailing,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: AppColors.surfaceAlt,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class _HealthStatusRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String statusLabel;
  final Color color;

  const _HealthStatusRow({
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        GhostChip(label: statusLabel, color: color),
      ],
    );
  }
}

class _FilterChipBtn extends StatelessWidget {
  final String label;
  final bool active;
  final Color? color;
  final VoidCallback onTap;

  const _FilterChipBtn({
    required this.label,
    required this.active,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.accent;
    return Material(
      color: active ? c.withOpacity(0.16) : AppColors.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side: BorderSide(color: active ? c : AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: active ? c : AppColors.textSecondary,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
