import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';

class IntroView extends StatefulWidget {
  final VoidCallback? onComplete;
  const IntroView({super.key, this.onComplete});

  @override
  State<IntroView> createState() => _IntroViewState();
}

class _IntroViewState extends State<IntroView> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<Map<String, dynamic>> _slides = [
    {
      'title': 'GHOST CHAT\'e Hoş Geldin',
      'subtitle': 'Gizlilik ve Özgürlük Odaklı İletişim',
      'description':
          'Hiçbir aracı olmadan, doğrudan cihazlar arası çalışan 256-Bit uçtan uca şifreli yeni nesil iletişim platformu.',
      'icon': Icons.security_rounded,
      'gradient': [Color(0xFF7928CA), Color(0xFFFF0080)],
    },
    {
      'title': 'GHOST Guard™ Güvenlik Kalkanı',
      'subtitle': 'Yapay Zeka Destekli Siber Savunma',
      'description':
          'DDoS/Flood taşkınları, oltalama (phishing) tuzakları, IP kaydediciler ve zararlı indirmelere karşı anlık proaktif koruma.',
      'icon': Icons.shield_rounded,
      'gradient': [Color(0xFF00DFD8), Color(0xFF007CF0)],
    },
    {
      'title': 'Kristal Netliğinde Ses & Ekran Paylaşımı',
      'subtitle': 'Gecikmesiz WebRTC Altyapısı',
      'description':
          'Tam ekran yüksek çözünürlüklü görüntülü görüşme, kesintisiz ses odaları ve tek tıkla canlı masaüstü ekran paylaşımı.',
      'icon': Icons.videocam_rounded,
      'gradient': [Color(0xFFFF4D4D), Color(0xFFF9CB28)],
    },
    {
      'title': 'LinkedIn Tarzı Profesyonel Akış',
      'subtitle': 'Düşüncelerini ve Medyalarını Paylaş',
      'description':
          'Topluluklarla etkileşime geç, karşılıklı takip (GT) ağını genişlet, sesli toplantılara katıl ve anında mesajlaş.',
      'icon': Icons.dynamic_feed_rounded,
      'gradient': [Color(0xFF00F5A0), Color(0xFF00D9F5)],
    },
  ];

  void _finish() {
    AppDataService.instance.setHasSeenIntro(true);
    if (widget.onComplete != null) {
      widget.onComplete!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0E15),
      body: SafeArea(
        child: Column(
          children: [
            // Üst Bar: Geç Butonu
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: AppColors.neonGradient,
                        ),
                        child: const Icon(Icons.flash_on_rounded, color: Colors.white, size: 18),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'GHOST CHAT',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  ),
                  TextButton(
                    onPressed: _finish,
                    child: Text(
                      'Geç',
                      style: TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
                itemBuilder: (context, index) {
                  final slide = _slides[index];
                  final gradientColors = slide['gradient'] as List<Color>;

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // İkon Konteyneri
                        Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: gradientColors,
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: gradientColors.first.withOpacity(0.4),
                                blurRadius: 40,
                                spreadRadius: 10,
                              ),
                            ],
                          ),
                          child: Icon(
                            slide['icon'] as IconData,
                            size: 68,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 48),

                        // Başlık
                        Text(
                          slide['title'] as String,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),

                        // Alt Başlık
                        Text(
                          slide['subtitle'] as String,
                          style: TextStyle(
                            color: gradientColors.first,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 18),

                        // Açıklama
                        Text(
                          slide['description'] as String,
                          style: TextStyle(
                            color: AppColors.secondaryText,
                            fontSize: 14,
                            height: 1.6,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Göstergeler ve İleri Butonu
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 28),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Sayfa Noktaları
                  Row(
                    children: List.generate(
                      _slides.length,
                      (idx) => AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.only(right: 8),
                        width: _currentPage == idx ? 28 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _currentPage == idx
                              ? AppColors.primaryNeonPurple
                              : Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),

                  // Sonraki / Başla Butonu
                  ElevatedButton(
                    onPressed: () {
                      if (_currentPage < _slides.length - 1) {
                        _pageController.nextPage(
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeInOut,
                        );
                      } else {
                        _finish();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      backgroundColor: AppColors.primaryNeonPurple,
                      elevation: 8,
                      shadowColor: AppColors.primaryNeonPurple.withOpacity(0.5),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _currentPage == _slides.length - 1 ? 'Hemen Başla' : 'İleri',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          _currentPage == _slides.length - 1
                              ? Icons.rocket_launch_rounded
                              : Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
