import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Global ve Pencere İçi Klavye Kısayolları (Push-to-Talk, Mute, Search)
class GlobalShortcutService extends ChangeNotifier {
  GlobalShortcutService._();
  static final GlobalShortcutService instance = GlobalShortcutService._();

  bool _isPushToTalkEnabled = false;
  bool _isTalking = false;
  bool _isMuted = false;
  final LogicalKeyboardKey _pushToTalkKey = LogicalKeyboardKey.altLeft;

  bool get isPushToTalkEnabled => _isPushToTalkEnabled;
  bool get isTalking => _isTalking;
  bool get isMuted => _isMuted;
  LogicalKeyboardKey get pushToTalkKey => _pushToTalkKey;

  void setPushToTalkEnabled(bool enabled) {
    _isPushToTalkEnabled = enabled;
    if (enabled) {
      // PTT aktifken varsayılan olarak susturulur, tuşa basılınca açılır
      _isMuted = true;
    }
    notifyListeners();
  }

  void toggleMute() {
    _isMuted = !_isMuted;
    notifyListeners();
  }

  void setMuted(bool muted) {
    _isMuted = muted;
    notifyListeners();
  }

  /// Klavye basma olayı
  KeyEventResult handleKeyEvent(FocusNode node, KeyEvent event) {
    // 1. Push-to-Talk Bas-Konuş Tuş Takibi
    if (_isPushToTalkEnabled) {
      if (event.logicalKey == _pushToTalkKey) {
        if (event is KeyDownEvent && !_isTalking) {
          _isTalking = true;
          _isMuted = false;
          notifyListeners();
          return KeyEventResult.handled;
        } else if (event is KeyUpEvent && _isTalking) {
          _isTalking = false;
          _isMuted = true;
          notifyListeners();
          return KeyEventResult.handled;
        }
      }
    }

    // 2. Ctrl + Shift + M: Mikrofon Sustur (Mute/Unmute)
    if (event is KeyDownEvent) {
      final isCtrl = HardwareKeyboard.instance.isControlPressed;
      final isShift = HardwareKeyboard.instance.isShiftPressed;

      if (isCtrl && isShift && event.logicalKey == LogicalKeyboardKey.keyM) {
        toggleMute();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }
}
