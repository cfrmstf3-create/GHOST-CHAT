import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/models/session_model.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/session_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../widgets/session_device_card.dart';

/// Sessions management page showing all active sessions.
///
/// Lists all active sessions with device cards, allows revoking individual
/// sessions or logging out all other devices.
class SessionsPage extends StatefulWidget {
  const SessionsPage({super.key});

  @override
  State<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends State<SessionsPage> {
  List<SessionModel> _sessions = [];
  bool _loading = true;
  bool _revokingAll = false;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    setState(() => _loading = true);
    try {
      final uid = AppDataService.instance.currentUser.uid;
      final sessions = await SessionService.instance.getAllSessions(uid);
      setState(() {
        _sessions = sessions;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _revokeSession(SessionModel session) async {
    final confirmed = await showGhostConfirm(
      context,
      title: 'Oturumu kapat?',
      message: '${session.deviceName} cihazından çıkış yapılacak.',
      confirmLabel: 'Çıkış Yap',
      variant: GhostButtonVariant.danger,
    );

    if (!confirmed) return;

    try {
      final uid = AppDataService.instance.currentUser.uid;
      await SessionService.instance.revokeSession(uid, session.sessionId);

      if (mounted) {
        showGhostToast(context, 'Oturum kapatıldı',
            type: GhostToastType.success);
        _loadSessions();
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
      }
    }
  }

  Future<void> _revokeAllOtherSessions() async {
    final confirmed = await showGhostConfirm(
      context,
      title: 'Tüm diğer cihazlardan çıkış yap?',
      message: 'Bu cihaz hariç tüm aktif oturumlar kapatılacak.',
      confirmLabel: 'Tümünden Çıkış Yap',
      variant: GhostButtonVariant.danger,
    );

    if (!confirmed) return;

    setState(() => _revokingAll = true);
    try {
      final uid = AppDataService.instance.currentUser.uid;
      final currentSessionId = SessionService.instance.currentSessionId;

      if (currentSessionId == null) {
        throw Exception('Mevcut oturum ID bulunamadı');
      }

      await SessionService.instance
          .revokeAllOtherSessions(uid, currentSessionId);

      if (mounted) {
        showGhostToast(
          context,
          'Tüm diğer oturumlar kapatıldı',
          type: GhostToastType.success,
        );
        _loadSessions();
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
      }
    } finally {
      if (mounted) setState(() => _revokingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentSessionId = SessionService.instance.currentSessionId;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context)),
        title: Text(
          'Aktif Oturumlar',
          style: TextStyle(color: AppColors.textPrimary),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: AppColors.accent))
          : RefreshIndicator(
              color: AppColors.accent,
              onRefresh: _loadSessions,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_sessions.isEmpty)
                          GhostCard(
                            padding: const EdgeInsets.all(AppSpacing.xxl),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.devices_other_rounded,
                                  color: AppColors.textMuted,
                                  size: 48,
                                ),
                                const SizedBox(height: AppSpacing.md),
                                Text(
                                  'Aktif oturum bulunamadı',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          Text(
                            'Hesabınızın aktif olduğu ${_sessions.length} cihaz',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          for (final session in _sessions) ...[
                            SessionDeviceCard(
                              session: session,
                              isCurrent: session.sessionId == currentSessionId,
                              onLogout: () => _revokeSession(session),
                            ),
                            const SizedBox(height: AppSpacing.md),
                          ],
                          if (_sessions.length > 1) ...[
                            const SizedBox(height: AppSpacing.lg),
                            GhostButton.danger(
                              label: 'Tüm Diğer Cihazlardan Çıkış Yap',
                              icon: Icons.logout_rounded,
                              expand: true,
                              loading: _revokingAll,
                              onPressed:
                                  _revokingAll ? null : _revokeAllOtherSessions,
                            ),
                          ],
                        ],
                        const SizedBox(height: AppSpacing.xl),
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(
                                color: AppColors.accent.withOpacity(0.2)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded,
                                  color: AppColors.accent, size: 20),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Oturum güvenliği için düzenli olarak aktif cihazlarınızı kontrol edin.',
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 13,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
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
}
