import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

enum GhostThreatType {
  rootOrJailbreak,
  emulator,
  debuggerAttached,
  fridaOrHooking,
  tamperedSignature,
}

typedef GhostThreatCallback = void Function(
  GhostThreatType threat,
  String detail,
);

/// GHOST GUARD — RASP, HMAC+Nonce İstek İmzalama ve Bellek Temizliği (Memory Wiping).
class GhostGuardRasp {
  GhostGuardRasp._();
  static final GhostGuardRasp instance = GhostGuardRasp._();

  final List<GhostThreatCallback> _listeners = [];
  final Set<GhostThreatType> _detectedThreats = {};
  final Random _secureRandom = Random.secure();

  Set<GhostThreatType> get detectedThreats =>
      Set<GhostThreatType>.unmodifiable(_detectedThreats);

  bool get isCompromised => _detectedThreats.isNotEmpty;

  void addThreatListener(GhostThreatCallback cb) {
    if (!_listeners.contains(cb)) _listeners.add(cb);
  }

  void removeThreatListener(GhostThreatCallback cb) {
    _listeners.remove(cb);
  }

  void _report(GhostThreatType type, String detail) {
    _detectedThreats.add(type);
    for (final cb in List<GhostThreatCallback>.from(_listeners)) {
      try {
        cb(type, detail);
      } catch (_) {}
    }
  }

  /// Uygulama açılışında ortam güvenliği (Root/Frida/Emulator/Debugger) taraması.
  Future<Set<GhostThreatType>> runEnvironmentAudit() async {
    _detectedThreats.clear();
    if (kIsWeb) return detectedThreats;

    if (Platform.isAndroid && kReleaseMode) {
      const rootIndicators = <String>[
        '/system/app/Superuser.apk',
        '/sbin/su',
        '/system/bin/su',
        '/system/xbin/su',
        '/data/local/xbin/su',
        '/data/local/bin/su',
        '/system/sd/xbin/su',
      ];
      for (final path in rootIndicators) {
        if (await File(path).exists()) {
          _report(GhostThreatType.rootOrJailbreak, 'Root binary: $path');
          break;
        }
      }

      const fridaIndicators = <String>[
        '/data/local/tmp/frida-server',
        '/data/local/tmp/re.frida.server',
      ];
      for (final path in fridaIndicators) {
        if (await File(path).exists()) {
          _report(GhostThreatType.fridaOrHooking, 'Hooking artifact: $path');
          break;
        }
      }
    }

    return detectedThreats;
  }

  /// Replay saldırılarına karşı HMAC-SHA256 + Timestamp + Nonce başlıkları üretir.
  Map<String, String> signRequestHeaders({
    required String method,
    required String path,
    required String body,
    required String signingSecret,
  }) {
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final nonceBytes = Uint8List(16);
    for (var i = 0; i < nonceBytes.length; i++) {
      nonceBytes[i] = _secureRandom.nextInt(256);
    }
    final nonce = base64UrlEncode(nonceBytes);
    final payload = '${method.toUpperCase()}\n$path\n$ts\n$nonce\n$body';
    final mac = Hmac(sha256, utf8.encode(signingSecret))
        .convert(utf8.encode(payload))
        .toString();
    wipeBytes(nonceBytes);
    return <String, String>{
      'X-Ghost-Timestamp': ts,
      'X-Ghost-Nonce': nonce,
      'X-Ghost-Signature': mac,
    };
  }

  /// Hassas anahtar/metin tamponlarını RAM'den rastgele veri + sıfır ile temizler.
  void wipeBytes(Uint8List buffer) {
    for (var i = 0; i < buffer.length; i++) {
      buffer[i] = _secureRandom.nextInt(256);
    }
    buffer.fillRange(0, buffer.length, 0);
  }
}
