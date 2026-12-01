/// Web / non-IO stub for [CallSignalingIoTransport].
///
/// Isolates `dart:io` socket dependencies (`RawDatagramSocket`, `Socket`)
/// so Flutter Web compiles cleanly without `dart:io` socket APIs.
class CallSignalingIoTransport {
  CallSignalingIoTransport({
    required void Function(Map<String, dynamic> msg, {required String source})
        onSignal,
    required String? Function() getMyUid,
    required Iterable<String> Function() getActiveCallTopics,
  });

  bool get isMqttConnected => false;
  bool get isUdpActive => false;

  Future<void> start() async {}

  void sendLanPacket(Map<String, dynamic> data) {}

  void mqttSubscribe(String topic) {}

  void mqttPublish(String topic, Map<String, dynamic> data) {}

  void dispose() {}
}
