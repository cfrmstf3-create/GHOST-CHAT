import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/kvkk_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../auth/presentation/pages/login_page.dart';

/// 6698 Sayılı KVKK Aydınlatma, Açık Rıza Yönetimi, Madde 11 Başvuru,
/// Veri Dışa Aktarma ve Hesap Silme Merkezi.
class KvkkCompliancePage extends StatefulWidget {
  const KvkkCompliancePage({super.key});

  /// Uygulamanın herhangi bir yerinden (Kayıt, Ayarlar vb.) tek tıkla
  /// KVKK Aydınlatma Metni penceresini açar.
  static Future<void> showDisclosureModal(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(Icons.policy_outlined, color: AppColors.accent, size: 22),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'KVKK Aydınlatma Metni (6698)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          height: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              KvkkService.disclosureText,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ),
        ),
        actions: [
          GhostButton(
            label: 'Okudum / Kapat',
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  @override
  State<KvkkCompliancePage> createState() => _KvkkCompliancePageState();
}

class _KvkkCompliancePageState extends State<KvkkCompliancePage> {
  final _requestCtrl = TextEditingController();
  KvkkRequestType _requestType = KvkkRequestType.access;
  bool _submitting = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    KvkkService.instance.load();
  }

  @override
  void dispose() {
    _requestCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportMyData() async {
    final json = KvkkService.instance.exportUserDataJson(AppDataService.instance);
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    showGhostToast(
      context,
      'Kişisel veri dışa aktarımınız (JSON) panoya kopyalandı.',
      type: GhostToastType.success,
    );
  }

  Future<void> _submitRequest() async {
    final text = _requestCtrl.text.trim();
    if (text.length < 5) {
      showGhostToast(
        context,
        'Lütfen talebinizi kısaca açıklayın (en az 5 karakter).',
        type: GhostToastType.warning,
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      await KvkkService.instance.submitArticle11Request(
        type: _requestType,
        details: text,
      );
      _requestCtrl.clear();
      if (mounted) {
        showGhostToast(
          context,
          'KVKK Madde 11 başvurunuz alındı (en geç 30 gün içinde yanıtlanır).',
          type: GhostToastType.success,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showGhostConfirm(
      context,
      title: 'Hesabı ve tüm kişisel verileri sil?',
      message:
          'Bu işlem geri alınamaz. Profiliniz, gönderileriniz, onay kayıtlarınız ve yerel verileriniz KVKK imha politikası gereğince kalıcı olarak silinecektir.',
      confirmLabel: 'Kalıcı Olarak Sil',
      variant: GhostButtonVariant.danger,
    );
    if (!confirmed || !mounted) return;

    setState(() => _deleting = true);
    try {
      final uid = AppDataService.instance.currentUser.uid;
      await KvkkService.instance.deleteAccountAndPersonalData(uid);
      await AppDataService.instance.logout();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Silme hatası: $e', type: GhostToastType.error);
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: KvkkService.instance,
      builder: (context, _) {
        final kvkk = KvkkService.instance;
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            title: const Text('KVKK Gizlilik ve Veri Hakları'),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  GhostCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.verified_user_outlined,
                                color: AppColors.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '6698 Sayılı KVKK Aydınlatma Metni (v${KvkkService.disclosureVersion})',
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Veri Sorumlusu: ${KvkkService.dataControllerName} · İletişim: ${KvkkService.dataControllerEmail}',
                          style: TextStyle(
                              color: AppColors.textSecondary, fontSize: 12.5),
                        ),
                        const SizedBox(height: 12),
                        GhostButton.secondary(
                          label: 'Aydınlatma Metnini Oku',
                          icon: Icons.description_outlined,
                          compact: true,
                          onPressed: () =>
                              KvkkCompliancePage.showDisclosureModal(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const GhostSectionHeader(
                      title: 'Açık Rıza Tercihleri (Dilediğin An Geri Çek)'),
                  GhostCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: const Text('Ürün Duyuru & Pazarlama Bildirimleri'),
                          subtitle: const Text(
                            'Kampanya, yenilik ve duyuru bildirimleri için açık rıza (isteğe bağlı).',
                          ),
                          value: kvkk.marketingConsent,
                          activeColor: AppColors.accent,
                          onChanged: (v) =>
                              kvkk.setSingleConsent('marketing', v),
                        ),
                        Divider(height: 1, color: AppColors.border),
                        SwitchListTile(
                          title: const Text('Hata & Performans Analitiği'),
                          subtitle: const Text(
                            'Çökme teşhisi ve performans iyileştirme telemetrisi için açık rıza (isteğe bağlı).',
                          ),
                          value: kvkk.analyticsConsent,
                          activeColor: AppColors.accent,
                          onChanged: (v) =>
                              kvkk.setSingleConsent('analytics', v),
                        ),
                        Divider(height: 1, color: AppColors.border),
                        SwitchListTile(
                          title: const Text(
                              'Yurt Dışı Bulut Aktarımı (Firebase / LiveKit)'),
                          subtitle: const Text(
                            'Anlık mesajlaşma, push bildirimi ve sesli/görüntülü röle aktarımı için açık rıza.',
                          ),
                          value: kvkk.crossBorderConsent,
                          activeColor: AppColors.accent,
                          onChanged: (v) =>
                              kvkk.setSingleConsent('cross_border', v),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: GhostButton.ghost(
                              label: 'Tüm İsteğe Bağlı Rızaları Geri Çek',
                              icon: Icons.undo_rounded,
                              compact: true,
                              onPressed: () async {
                                await kvkk.withdrawAllOptionalConsents();
                                if (context.mounted) {
                                  showGhostToast(
                                    context,
                                    'Tüm isteğe bağlı açık rızalar geri çekildi.',
                                    type: GhostToastType.success,
                                  );
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const GhostSectionHeader(
                      title: 'KVKK Madde 11 · İlgili Kişi Başvuru & Veri Erişimi'),
                  GhostCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final item in const [
                              (KvkkRequestType.access, 'Veri Erişimi'),
                              (KvkkRequestType.rectification, 'Düzeltme'),
                              (KvkkRequestType.erasure, 'Silme / İmha'),
                              (KvkkRequestType.objection, 'İtiraz'),
                            ])
                              ChoiceChip(
                                label: Text(item.$2),
                                selected: _requestType == item.$1,
                                onSelected: (_) =>
                                    setState(() => _requestType = item.$1),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _requestCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Talebiniz',
                            hintText:
                                'Örn: Hesabıma ait tüm kişisel verilerin işlenme amacını öğrenmek / düzeltmek istiyorum...',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            GhostButton(
                              label: 'KVKK Başvurusu Gönder',
                              icon: Icons.send_rounded,
                              compact: true,
                              loading: _submitting,
                              onPressed: _submitting ? null : _submitRequest,
                            ),
                            GhostButton.secondary(
                              label: 'Verilerimi Dışa Aktar (JSON)',
                              icon: Icons.download_rounded,
                              compact: true,
                              onPressed: _exportMyData,
                            ),
                          ],
                        ),
                        if (kvkk.requests.isNotEmpty) ...[
                          const Divider(height: 24),
                          Text(
                            'Son Başvurularım (${kvkk.requests.length})',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final r in kvkk.requests.take(5))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(
                                '• [${r.type.name}] ${r.details} (${r.status})',
                                style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12.5),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const GhostSectionHeader(title: 'Hesap ve Veri Silme'),
                  GhostCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hesabınızı ve tüm kişisel verilerinizi KVKK m.7 kapsamında kalıcı olarak silebilirsiniz.',
                          style: TextStyle(
                              color: AppColors.textSecondary, fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        GhostButton.danger(
                          label: 'Hesabımı ve Verilerimi Kalıcı Sil',
                          icon: Icons.delete_forever_rounded,
                          compact: true,
                          loading: _deleting,
                          onPressed: _deleting ? null : _confirmDeleteAccount,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
