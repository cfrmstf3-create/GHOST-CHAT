import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_windowmanager/flutter_windowmanager.dart';

/// Ekran görüntüsü ve ekran kaydı koruması.
///
/// * Android: FLAG_SECURE
/// * Windows: SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)
/// * macOS: NSWindow.sharingType = .none
/// * Tüm platformlar: uygulama arka plana veya odaktan düşünce içeriği kapatan örtü
class ScreenshotService extends ChangeNotifier {
  static final ScreenshotService _instance = ScreenshotService._internal();
  factory ScreenshotService() => _instance;
  static ScreenshotService get instance => _instance;

  ScreenshotService._internal();

  static const _channel = MethodChannel('ghost_chat/screen_secure');

  bool _isProtected = false;
  bool get isProtected => _isProtected;

  Future<void> enableScreenshotProtection() async {
    if (_isProtected) return;
    _isProtected = true;
    notifyListeners();
    await _applyNative(true);
  }

  Future<void> disableScreenshotProtection() async {
    if (!_isProtected) return;
    _isProtected = false;
    notifyListeners();
    await _applyNative(false);
  }

  Future<void> _applyNative(bool enable) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        if (enable) {
          await FlutterWindowManager.addFlags(FlutterWindowManager.FLAG_SECURE);
        } else {
          await FlutterWindowManager.clearFlags(FlutterWindowManager.FLAG_SECURE);
        }
        return;
      }
      if (!kIsWeb && (Platform.isWindows || Platform.isMacOS)) {
        await _channel.invokeMethod('setSecure', {'enable': enable});
      }
    } catch (e) {
      debugPrint('ScreenshotService: $e');
    }
  }
}

/// Koruma açıkken uygulama görünmez olduğunda sohbeti kapatan örtü.
class ScreenshotGuard extends StatefulWidget {
  final Widget child;
  const ScreenshotGuard({super.key, required this.child});

  @override
  State<ScreenshotGuard> createState() => _ScreenshotGuardState();
}

class _ScreenshotGuardState extends State<ScreenshotGuard>
    with WidgetsBindingObserver {
  bool _obscure = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ScreenshotService.instance.addListener(_onProtection);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ScreenshotService.instance.removeListener(_onProtection);
    super.dispose();
  }

  void _onProtection() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hide = state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused;
    if (hide != _obscure && mounted) setState(() => _obscure = hide);
  }

  @override
  Widget build(BuildContext context) {
    final protect = ScreenshotService.instance.isProtected;
    return Stack(
      alignment: Alignment.topLeft,
      children: [
        widget.child,
        if (protect && _obscure)
          const Positioned.fill(
            child: ColoredBox(color: Color(0xFF0E0F13)),
          ),
      ],
    );
  }
}
