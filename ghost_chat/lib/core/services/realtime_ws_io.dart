import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Platforma özgü WebSocket taşıyıcısı (Android, iOS, Windows, Linux, macOS).
class RealtimeWsTransport {
  WebSocket? _socket;
  StreamSubscription? _sub;

  bool get isConnected => _socket != null && _socket!.readyState == WebSocket.open;

  Future<void> connect({
    required Uri uri,
    required Map<String, String> headers,
    required void Function(Uint8List bytes) onBinary,
    required void Function(String text) onText,
    required void Function() onDone,
    required void Function(Object error) onError,
  }) async {
    await close();
    final socket = await WebSocket.connect(uri.toString(), headers: headers)
        .timeout(const Duration(seconds: 10));
    socket.pingInterval = const Duration(seconds: 25);
    _socket = socket;
    _sub = socket.listen(
      (event) {
        if (event is Uint8List) {
          onBinary(event);
        } else if (event is List<int>) {
          onBinary(Uint8List.fromList(event));
        } else if (event is String) {
          onText(event);
        }
      },
      onDone: onDone,
      onError: onError,
      cancelOnError: false,
    );
  }

  void sendBytes(Uint8List bytes) {
    if (!isConnected) return;
    try {
      _socket?.add(bytes);
    } catch (e) {
      debugPrint('RealtimeWsTransport.sendBytes: $e');
    }
  }

  Future<void> close() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
  }
}
