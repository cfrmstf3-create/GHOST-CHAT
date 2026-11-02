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
      title: 'Hoş Geldin',
      subtitle: 'GHOST CHAT',
      description:
          'Türkiye\'nin yerli sosyal medya platformu. Güvenli mesajlaşma, HD görüntülü arama ve topluluk özellikleriyle tanış.',
      icon: Icons.waving_hand_rounded,
    ),
    _IntroSlide(
      title: 'Güvenli İletişim',
      subtitle: 'Uçtan Uca Şifreleme',
      description:
          'Mesajların ve aramalarının sadece sen ve karşındaki kişi görebilir. Verileriniz Firebase güvencesinde.',
      icon: Icons.lock_rounded,
    ),
    _IntroSlide(
      title: 'Görüntülü Arama',
      subtitle: 'HD Kalitede WebRTC',
      description:
          'Kesintisiz sesli ve görüntülü arama yap. Ekranını paylaş, grup aramaları oluştur.',
      icon: Icons.video_call_rounded,
    ),
    _IntroSlide(
      title: 'Topluluklar',
      subtitle: 'Discord Tarzı Sunucular',
      description:
          'Arkadaşlarınla sunucular oluştur, kanallar aç, rol ve yetkiler ver. Topluluk kurmak hiç bu kadar kolay olmamıştı.',
      icon: Icons.people_rounded,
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
    final iconBox = compact ? 72.0 : 96.0;
    final iconSize = compact ? 36.0 : 48.0;
    
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Icon container
                  Container(
                    width: iconBox,
                    height: iconBox,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          AppColors.accent.withOpacity(0.2),
                          AppColors.accent.withOpacity(0.1),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: AppColors.accent.withOpacity(0.3),
                        width: 2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.accent.withOpacity(0.15),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Icon(
                      slide.icon,
                      size: iconSize,
                      color: AppColors.accent,
                    ),
                  ),
                  
                  SizedBox(height: compact ? 24 : 32),
                  
                  // Subtitle (üstteki küçük yazı)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.accent.withOpacity(0.2),
                      ),
                    ),
                    child: Text(
                      slide.subtitle.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: compact ? 11 : 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  
                  SizedBox(height: compact ? 16 : 20),
                  
                  // Title (ana başlık)
                  Text(
                    slide.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: compact ? 28 : 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      height: 1.2,
                    ),
                  ),
                  
                  SizedBox(height: compact ? 16 : 20),
                  
                  // Description
                  Text(
                    slide.description,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: compact ? 15 : 16,
                      height: 1.6,
                      letterSpacing: 0.2,
                    ),
                  ),
                  
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
