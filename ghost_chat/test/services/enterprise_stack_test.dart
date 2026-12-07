import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:ghost_chat/core/chat/binary_message_codec.dart';
import 'package:ghost_chat/core/services/media_codec_optimizer.dart';
import 'package:ghost_chat/core/services/read_state_service.dart';

void main() {
  group('v4.0.0 Enterprise Media, Erlpack & Read-States', () {
    test('MediaCodecOptimizer tunes Opus FEC/DTX and prioritizes AV1 > VP9 > VP8', () {
      const sampleSdp =
          'v=0\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
          'a=rtpmap:111 opus/48000/2\r\n'
          'm=video 9 UDP/TLS/RTP/SAVPF 96 98 100\r\n'
          'a=rtpmap:96 VP8/90000\r\n'
          'a=rtpmap:98 VP9/90000\r\n'
          'a=rtpmap:100 AV1/90000\r\n';

      final optimizedAv1 = MediaCodecOptimizer.optimizeSdp(
        sampleSdp,
        preferredVideo: PreferredVideoCodec.av1,
        opusLowLatency: true,
      );
      expect(optimizedAv1, contains('a=fmtp:111 '));
      expect(optimizedAv1, contains('minptime=10'));
      expect(optimizedAv1, contains('useinbandfec=1'));
      expect(optimizedAv1, contains('usedtx=1'));
      expect(optimizedAv1, contains('m=video 9 UDP/TLS/RTP/SAVPF 100 98 96'));

      final optimizedVp9 = MediaCodecOptimizer.optimizeSdp(
        sampleSdp,
        preferredVideo: PreferredVideoCodec.vp9,
      );
      expect(optimizedVp9, contains('m=video 9 UDP/TLS/RTP/SAVPF 98 100 96'));
    });

    test('BinaryMessageCodec supports Erlang/Elixir erlpack ETF v131 round-trip & auto-detect', () {
      final original = <String, dynamic>{
        'type': 'broadcast',
        'roomId': 'server_tr_1',
        'text': 'Merhaba BEAM + erlpack!',
        'count': 42,
        'ephemeral': true,
        'meta': null,
      };

      final etf = BinaryMessageCodec.encodeErlpack(original);
      expect(etf[0], 131); // 0x83 ETF version
      expect(etf[1], 116); // MAP_EXT

      final decoded = BinaryMessageCodec.decodeAuto(etf);
      expect(decoded['type'], 'broadcast');
      expect(decoded['roomId'], 'server_tr_1');
      expect(decoded['text'], 'Merhaba BEAM + erlpack!');
      expect(decoded['count'], 42);
      expect(decoded['ephemeral'], isTrue);
      expect(decoded['meta'], isNull);
    });

    test('ReadStateService syncs and acknowledges unread counts against Rust/Redis backend', () async {
      final svc = ReadStateService.instance;
      svc.clearForTest();
      svc.authTokenResolverForTest = () async => 'test_jwt_token';
      svc.httpClientForTest = MockClient((req) async {
        expect(req.headers['Authorization'], 'Bearer test_jwt_token');
        if (req.method == 'GET' && req.url.path == '/api/read-states') {
          return http.Response(
            jsonEncode({
              'success': true,
              'engine': 'rust-read-states',
              'states': {
                'chan_general': {
                  'last_message_id': 'm_10',
                  'unread_count': 5,
                  'mention_count': 1,
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.method == 'POST' && req.url.path == '/api/read-states/chan_general/ack') {
          return http.Response(
            jsonEncode({'success': true, 'engine': 'rust-read-states'}),
            200,
          );
        }
        return http.Response('{"error":"not found"}', 404);
      });

      await svc.syncFromServer();
      expect(svc.activeEngine, 'rust-read-states');
      expect(svc.unreadCountFor('chan_general'), 5);
      expect(svc.totalUnreadCount, 5);

      final acked = await svc.ackChannel('chan_general', 'm_15');
      expect(acked, isTrue);
      expect(svc.unreadCountFor('chan_general'), 0);
      svc.clearForTest();
    });
  });
}
