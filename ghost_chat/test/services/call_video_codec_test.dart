import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/media_codec_optimizer.dart';
import 'package:ghost_chat/core/services/webrtc_service.dart';

void main() {
  test('bire bir aramada video kodeği VP8 öncelikli', () {
    const sdp = 'v=0\r\n'
        'm=video 9 UDP/TLS/RTP/SAVPF 45 98 96\r\n'
        'a=rtpmap:45 AV1/90000\r\n'
        'a=rtpmap:98 VP9/90000\r\n'
        'a=rtpmap:96 VP8/90000\r\n';
    final out = MediaCodecOptimizer.optimizeSdp(
      sdp,
      preferredVideo: WebRTCService.p2pVideoCodec,
    );
    expect(out, contains('m=video 9 UDP/TLS/RTP/SAVPF 96 98 45'));
  });

  test('kayıtlı tercih yoksa varsayılan VP8, açık av1 tercihi korunur', () {
    expect(PreferredVideoCodecExt.fromWire(null), PreferredVideoCodec.vp8);
    expect(PreferredVideoCodecExt.fromWire('av1'), PreferredVideoCodec.av1);
    expect(PreferredVideoCodecExt.fromWire('vp9'), PreferredVideoCodec.vp9);
  });
}
