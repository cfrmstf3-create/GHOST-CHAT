import 'dart:typed_data';

/// Web platformu için güvenli WebSocket taşıyıcı iskeleti.
class RealtimeWsTransport {
  bool get isConnected => false;

  Future<void> connect({
    required Uri uri,
    required Map<String, String> headers,
    required void Function(Uint8List bytes) onBinary,
    required void Function(String text) onText,
    required void Function() onDone,
    required void Function(Object error) onError,
  }) async {}

  void sendBytes(Uint8List bytes) {}

  Future<void> close() async {}
}
