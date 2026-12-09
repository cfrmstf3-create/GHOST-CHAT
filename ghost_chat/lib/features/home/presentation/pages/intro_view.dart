import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../auth/presentation/pages/login_page.dart';
import 'home_page.dart';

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
      title: 'Görünmeden konuş',
      subtitle: 'Uçtan uca şifre',
      description:
          'Mesajın bu cihazda kilitlenir. Karşı tarafın anahtarı yoksa gönderilmez, düz metin olarak yola çıkmaz.',
      icon: Icons.lock_outline_rounded,
    ),
    _IntroSlide(
      title: 'Ses her yerden',
      subtitle: 'Arama ve sunucu odası',
      description:
          'Birebir arama ve sunucu ses odası aynı ağda olmak zorunda değil. Konuşurken çerçeve yeşile döner.',
      icon: Icons.graphic_eq_rounded,
    ),
    _IntroSlide(
      title: 'Anın kendisi',
      subtitle: 'Durum, medya, sohbet',
      description:
          'Fotoğrafın üstüne yazı bırak, sohbetten indir veya yalnız kendin için sil. Kontrol sende kalsın.',
      icon: Icons.auto_awesome_rounded,
    ),
  ];

  bool get _isLast => _currentPage == _slides.length - 1;

  void _finish() {
    AppDataService.instance.setHasSeenIntro(true);
    if (widget.onComplete != null) {
      widget.onComplete!();
      return;
    }
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      final Widget target = AppDataService.instance.isAuthenticated
          ? const HomePage()
          : const LoginPage();
      nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => target),
        (_) => false,
      );
    }
  }

  void _selectPage(int idx) {
    setState(() => _currentPage = idx);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        idx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _next() {
    if (!_isLast) {
      _selectPage(_currentPage + 1);
    } else {
      _finish();
    }
  }

  void _previous() {
    if (_currentPage > 0) {
      _selectPage(_currentPage - 1);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 840;
                return Column(
                  children: [
                    _TopBar(onSkip: _finish),
                    Expanded(
                      child: wide
                          ? _WideBody(
                              slides: _slides,
                              index: _currentPage,
                              onSelect: _selectPage,
                            )
                          : PageView.builder(
                              controller: _pageController,
                              itemCount: _slides.length,
                              onPageChanged: (i) =>
                                  setState(() => _currentPage = i),
                              itemBuilder: (context, i) => _SlideBody(
                                slide: _slides[i],
                                compact: constraints.maxWidth < 380,
                              ),
                            ),
                    ),
                    _BottomBar(
                      count: _slides.length,
                      index: _currentPage,
                      isLast: _isLast,
                      onBack: _currentPage > 0 ? _previous : null,
                      onNext: _next,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final VoidCallback onSkip;
  const _TopBar({required this.onSkip});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
      child: Row(
        children: [
          const GhostLogo(size: 28, showText: false, glow: false),
          const SizedBox(width: 10),
          Text(
            'GHOST CHAT',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: onSkip,
            child: Text(
              'Atla',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WideBody extends StatelessWidget {
  final List<_IntroSlide> slides;
  final int index;
  final ValueChanged<int> onSelect;

  const _WideBody({
    required this.slides,
    required this.index,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 280,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 12),
              itemCount: slides.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final selected = i == index;
                return Material(
                  color: selected ? AppColors.accentSoft : AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: () => onSelect(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          Icon(
                            slides[i].icon,
                            size: 20,
                            color: selected
                                ? AppColors.accent
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              slides[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 28),
          Expanded(child: _SlideBody(slide: slides[index])),
        ],
      ),
    );
  }
}

class _SlideBody extends StatelessWidget {
  final _IntroSlide slide;
  final bool compact;

  const _SlideBody({required this.slide, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const pad = EdgeInsets.fromLTRB(24, 8, 24, 8);
        final minHeight = (constraints.maxHeight - pad.vertical)
            .clamp(0.0, double.infinity);
        return SingleChildScrollView(
          padding: pad,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: compact ? 108 : 132,
                      height: compact ? 108 : 132,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            AppColors.accent.withValues(alpha: 0.35),
                            AppColors.accent.withValues(alpha: 0.05),
                          ],
                        ),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.45),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.accent.withValues(alpha: 0.22),
                            blurRadius: 28,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: Icon(
                        slide.icon,
                        size: compact ? 36 : 46,
                        color: AppColors.accent,
                      ),
                    ),
                    SizedBox(height: compact ? 18 : 24),
                    Text(
                      slide.title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: compact ? 22 : 28,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      slide.subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      slide.description,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: compact ? 14.5 : 16,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int count;
  final int index;
  final bool isLast;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  const _BottomBar({
    required this.count,
    required this.index,
    required this.isLast,
    required this.onBack,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (count > 1) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < count; i++)
                  Container(
                    width: i == index ? 18 : 7,
                    height: 7,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: i == index ? AppColors.accent : AppColors.border,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              if (onBack != null) ...[
                GhostButton.secondary(
                  label: 'Geri',
                  onPressed: onBack,
                  compact: true,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: GhostButton(
                  label: isLast ? 'Başla' : 'İleri',
                  expand: true,
                  onPressed: onNext,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
