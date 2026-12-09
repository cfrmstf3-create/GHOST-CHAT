import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/market_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import 'device_unlock_page.dart';
import '../../../home/presentation/pages/intro_view.dart';
import 'login_page.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  late AnimationController _intro;
  late AnimationController _pulse;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    )..forward();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
    _navigateToLogin();
  }

  void _navigate() {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    if (AppDataService.instance.isAuthenticated) {
      openAuthenticatedHome(context);
    } else if (!AppDataService.instance.hasSeenIntro) {
      _replace(const IntroView());
    } else {
      _replace(const LoginPage());
    }
  }

  void _replace(Widget page) {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => page,
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  Future<void> _navigateToLogin() async {
    await AppDataService.instance.ready;
    if (!mounted) return;

    if (AppDataService.instance.isAuthenticated) {
      final user = AppDataService.instance.currentUser;
      MarketService.instance.loadUserInventory(user.uid);
    }

    final wait = AppDataService.instance.isAuthenticated
        ? const Duration(milliseconds: 900)
        : const Duration(milliseconds: 2100);
    await Future.delayed(wait);
    _navigate();
  }

  @override
  void dispose() {
    _intro.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07070B),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          await AppDataService.instance.ready;
          _navigate();
        },
        child: AnimatedBuilder(
          animation: Listenable.merge([_intro, _pulse]),
          builder: (context, _) {
            final logo = CurvedAnimation(
              parent: _intro,
              curve: const Interval(0.0, 0.55, curve: Curves.easeOutBack),
            ).value;
            final title = CurvedAnimation(
              parent: _intro,
              curve: const Interval(0.38, 0.78, curve: Curves.easeOut),
            ).value;
            final line = CurvedAnimation(
              parent: _intro,
              curve: const Interval(0.55, 1, curve: Curves.easeOut),
            ).value;
            return Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.15),
                      radius: 1.05,
                      colors: [
                        Color(0xFF1A1333),
                        Color(0xFF07070B),
                      ],
                    ),
                  ),
                ),
                CustomPaint(
                  painter: _IntroRings(progress: _pulse.value, reveal: logo),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.scale(
                        scale: 0.72 + (0.28 * logo.clamp(0.0, 1.0)),
                        child: Opacity(
                          opacity: logo.clamp(0.0, 1.0),
                          child: const GhostLogo(
                            size: 96,
                            showText: false,
                            glow: true,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Opacity(
                        opacity: title.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, (1 - title) * 16),
                          child: Text(
                            AppConstants.appName,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 3.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Opacity(
                        opacity: line.clamp(0.0, 1.0),
                        child: const Text(
                          'Şifreli. Sessiz. Senin.',
                          style: TextStyle(
                            color: Color(0xFFB7B3C9),
                            fontSize: 14,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Opacity(
                        opacity: line.clamp(0.0, 1.0),
                        child: SizedBox(
                          width: 132,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              minHeight: 2,
                              backgroundColor: Colors.white12,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                AppColors.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 28,
                  child: Text(
                    'GHOSTECH',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF6E6A80),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _IntroRings extends CustomPainter {
  final double progress;
  final double reveal;

  const _IntroRings({required this.progress, required this.reveal});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.46);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (var i = 0; i < 4; i++) {
      final turn = (progress + i * 0.2) % 1.0;
      paint.color = const Color(0xFF7C5CFF).withValues(
        alpha: (1 - turn) * 0.38 * reveal.clamp(0.0, 1.0),
      );
      canvas.drawCircle(center, 78 + turn * 210, paint);
    }
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFA996FF).withValues(alpha: 0.7 * reveal);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 78),
      progress * math.pi * 2,
      1.15,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _IntroRings oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.reveal != reveal;
  }
}
