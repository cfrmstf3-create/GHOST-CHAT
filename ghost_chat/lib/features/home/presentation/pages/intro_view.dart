import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../auth/presentation/pages/login_page.dart';

class IntroView extends StatefulWidget {
  final VoidCallback? onComplete;
  const IntroView({super.key, this.onComplete});

  @override
  State<IntroView> createState() => _IntroViewState();
}

class _IntroSlide {
  final String title;
  final String subtitle;
  final String description;
  final IconData icon;
  const _IntroSlide({
    required this.title,
    required this.subtitle,
    required this.description,
    required this.icon,
  });
}

class _IntroViewState extends State<IntroView> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  static const List<_IntroSlide> _slides = [
    _IntroSlide(
      title: 'GHOST CHAT\'e hoş geldin',
      subtitle: 'Gizlilik ve özgürlük odaklı iletişim',
      description:
          'Hiçbir aracı olmadan, doğrudan cihazlar arası çalışan 256-bit uçtan uca şifreli yeni nesil iletişim platformu.',
      icon: Icons.lock_outline_rounded,
    ),
    _IntroSlide(
      title: 'GHOST Guard güvenlik kalkanı',
      subtitle: 'Yapay zeka destekli siber savunma',
      description:
          'DDoS/flood taşkınları, oltalama (phishing) tuzakları, IP kaydediciler ve zararlı indirmelere karşı anlık proaktif koruma.',
      icon: Icons.shield_outlined,
    ),
    _IntroSlide(
      title: 'Net ses ve ekran paylaşımı',
      subtitle: 'Gecikmesiz WebRTC altyapısı',
      description:
          'Yüksek çözünürlüklü görüntülü görüşme, kesintisiz ses odaları ve tek tıkla canlı ekran paylaşımı.',
      icon: Icons.videocam_outlined,
    ),
    _IntroSlide(
      title: 'Profesyonel akış',
      subtitle: 'Düşüncelerini ve medyalarını paylaş',
      description:
          'Topluluklarla etkileşime geç, karşılıklı takip ağını genişlet, sesli toplantılara katıl ve anında mesajlaş.',
      icon: Icons.dynamic_feed_outlined,
    ),
  ];

  bool get _isLast => _currentPage == _slides.length - 1;

  void _finish() {
    AppDataService.instance.setHasSeenIntro(true);
    if (widget.onComplete != null) {
      widget.onComplete!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const LoginPage()),
      );
    }
  }

  void _next() {
    if (!_isLast) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } else {
      _finish();
    }
  }

  void _previous() {
    if (_currentPage > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.height < 680 || size.width < 380;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _previous,
        const SingleActivator(LogicalKeyboardKey.enter): _next,
        const SingleActivator(LogicalKeyboardKey.escape): _finish,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            child: Column(
              children: [
                // Üst bar: logo + Geç
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
                  child: Row(
                    children: [
                      const GhostLogo(size: 26, showText: false, glow: false),
                      const SizedBox(width: AppSpacing.sm + 2),
                      Text(
                        'GHOST CHAT',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const Spacer(),
                      if (!_isLast)
                        GhostButton.ghost(
                          label: 'Geç',
                          compact: true,
                          onPressed: _finish,
                        ),
                    ],
                  ),
                ),

                // Slaytlar
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: _slides.length,
                    onPageChanged: (idx) => setState(() => _currentPage = idx),
                    itemBuilder: (context, index) =>
                        _SlideView(slide: _slides[index], compact: compact),
                  ),
                ),

                // Alt bar: göstergeler + gezinme
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Row(
                        children: [
                          // Sayfa göstergeleri
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(
                              _slides.length,
                              (idx) => GestureDetector(
                                onTap: () => _pageController.animateToPage(
                                  idx,
                                  duration: const Duration(milliseconds: 320),
                                  curve: Curves.easeOutCubic,
                                ),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 250),
                                  curve: Curves.easeOutCubic,
                                  margin: const EdgeInsets.only(right: 6),
                                  width: _currentPage == idx ? 20 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: _currentPage == idx
                                        ? AppColors.accent
                                        : AppColors.surfaceHover,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (_currentPage > 0) ...[
                            GhostButton.ghost(
                              label: 'Geri',
                              compact: true,
                              onPressed: _previous,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                          ],
                          GhostButton(
                            label: _isLast ? 'Hemen başla' : 'İleri',
                            icon: _isLast ? Icons.check_rounded : Icons.arrow_forward_rounded,
                            compact: true,
                            onPressed: _next,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  final _IntroSlide slide;
  final bool compact;
  const _SlideView({required this.slide, required this.compact});

  @override
  Widget build(BuildContext context) {
    final iconBox = compact ? 64.0 : 80.0;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: iconBox,
                    height: iconBox,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.xl),
                      border: Border.all(color: AppColors.accent.withOpacity(0.18)),
                    ),
                    child: Icon(slide.icon, size: iconBox * 0.45, color: AppColors.accent),
                  ),
                  SizedBox(height: compact ? 18 : 28),
                  Text(
                    slide.subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: compact ? 13 : 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    slide.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: compact ? 22 : 26,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      height: 1.25,
                    ),
                  ),
                  SizedBox(height: compact ? AppSpacing.md : AppSpacing.lg),
                  Text(
                    slide.description,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: compact ? 14 : 15,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
