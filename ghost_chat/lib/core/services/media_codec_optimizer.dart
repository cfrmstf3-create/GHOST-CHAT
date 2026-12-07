import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ghost Chat - Video Kodek Tercihleri (AV1 / VP9 / VP8).
enum PreferredVideoCodec {
  av1,
  vp9,
  vp8,
}

extension PreferredVideoCodecExt on PreferredVideoCodec {
  String get wireName {
    switch (this) {
      case PreferredVideoCodec.av1:
        return 'av1';
      case PreferredVideoCodec.vp9:
        return 'vp9';
      case PreferredVideoCodec.vp8:
        return 'vp8';
    }
  }

  String get sdpName => wireName.toUpperCase();

  List<String> get priorityOrder {
    switch (this) {
      case PreferredVideoCodec.av1:
        return const ['AV1', 'VP9', 'VP8'];
      case PreferredVideoCodec.vp9:
        return const ['VP9', 'AV1', 'VP8'];
      case PreferredVideoCodec.vp8:
        return const ['VP8', 'VP9', 'AV1'];
    }
  }

  static PreferredVideoCodec fromWire(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'vp9':
        return PreferredVideoCodec.vp9;
      case 'av1':
        return PreferredVideoCodec.av1;
      default:
        return PreferredVideoCodec.vp8;
    }
  }
}

/// WebRTC & LiveKit Medya Kodek + AI Gürültü Engelleme (Opus / AV1 / VP9 / VP8 / Krisp-RNNoise) yöneticisi.
///
/// `deploy/cpp-media-engine/src/media_engine.cpp` ile aynı SDP iyileştirme kurallarını uygular.
class MediaCodecOptimizer extends ChangeNotifier {
  MediaCodecOptimizer._();
  static final MediaCodecOptimizer instance = MediaCodecOptimizer._();

  static const String _prefVideoCodec = 'ghost_media_video_codec';
  static const String _prefOpusLowLatency = 'ghost_media_opus_low_latency';
  static const String _prefAiNoise = 'ghost_media_ai_noise_suppression';

  PreferredVideoCodec _videoCodec = PreferredVideoCodec.vp8;
  bool _opusLowLatency = true;
  bool _aiNoiseSuppression = true;
  bool _loaded = false;

  PreferredVideoCodec get preferredVideoCodec => _videoCodec;
  bool get opusLowLatency => _opusLowLatency;
  bool get aiNoiseSuppression => _aiNoiseSuppression;

  Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _videoCodec = PreferredVideoCodecExt.fromWire(prefs.getString(_prefVideoCodec));
      _opusLowLatency = prefs.getBool(_prefOpusLowLatency) ?? true;
      _aiNoiseSuppression = prefs.getBool(_prefAiNoise) ?? true;
    } catch (_) {}
  }

  Future<void> setPreferredVideoCodec(PreferredVideoCodec codec) async {
    _videoCodec = codec;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefVideoCodec, codec.wireName);
    } catch (_) {}
  }

  Future<void> setOpusLowLatency(bool enabled) async {
    _opusLowLatency = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefOpusLowLatency, enabled);
    } catch (_) {}
  }

  Future<void> setAiNoiseSuppression(bool enabled) async {
    _aiNoiseSuppression = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAiNoise, enabled);
    } catch (_) {}
  }

  /// SDP içinde Opus düşük gecikme + FEC/DTX ve AV1/VP9/VP8 video kodek önceliğini uygular.
  static String optimizeSdp(
    String sdp, {
    PreferredVideoCodec? preferredVideo,
    bool? opusLowLatency,
    bool opusFec = true,
    bool opusDtx = true,
    int opusMaxBitrate = 64000,
  }) {
    if (sdp.isEmpty) return sdp;
    final videoCodec = preferredVideo ?? instance.preferredVideoCodec;
    final lowLatency = opusLowLatency ?? instance.opusLowLatency;

    var out = optimizeOpus(
      sdp,
      minPtimeMs: lowLatency ? 10 : 20,
      inbandFec: opusFec,
      dtx: opusDtx,
      maxAverageBitrate: opusMaxBitrate,
    );
    out = prioritizeVideoCodecs(out, videoCodec.priorityOrder);
    return out;
  }

  static String optimizeOpus(
    String sdp, {
    int minPtimeMs = 10,
    bool inbandFec = true,
    bool dtx = true,
    int maxAverageBitrate = 64000,
  }) {
    final lines = sdp.split(RegExp(r'\r?\n'));
    String? opusPt;
    int rtpmapIdx = -1;
    final rtpmapRe = RegExp(r'^a=rtpmap:(\d+)\s+opus/48000', caseSensitive: false);

    for (var i = 0; i < lines.length; i++) {
      final m = rtpmapRe.firstMatch(lines[i]);
      if (m != null) {
        opusPt = m.group(1);
        rtpmapIdx = i;
        break;
      }
    }
    if (opusPt == null) return sdp;

    final fmtpPrefix = 'a=fmtp:$opusPt ';
    final params = <String>[
      'minptime=$minPtimeMs',
      'useinbandfec=${inbandFec ? 1 : 0}',
      'usedtx=${dtx ? 1 : 0}',
      'maxaveragebitrate=$maxAverageBitrate',
    ];

    var patched = false;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startsWith(fmtpPrefix)) {
        var line = lines[i];
        for (final p in params) {
          final key = p.split('=').first;
          if (!line.contains('$key=')) {
            line = '$line;$p';
          }
        }
        lines[i] = line;
        patched = true;
        break;
      }
    }
    if (!patched && rtpmapIdx >= 0) {
      lines.insert(rtpmapIdx + 1, '$fmtpPrefix${params.join(';')}');
    }
    return lines.join('\r\n');
  }

  static String prioritizeVideoCodecs(
    String sdp,
    List<String> preferredOrder,
  ) {
    final lines = sdp.split(RegExp(r'\r?\n'));
    final videoIdx = lines.indexWhere((l) => l.startsWith('m=video '));
    if (videoIdx < 0) return sdp;

    final ptByCodec = <String, List<String>>{};
    final rtpmapRe = RegExp(r'^a=rtpmap:(\d+)\s+([A-Za-z0-9_-]+)/\d+');

    for (var i = videoIdx + 1; i < lines.length; i++) {
      if (lines[i].startsWith('m=')) break;
      final m = rtpmapRe.firstMatch(lines[i]);
      if (m != null) {
        final pt = m.group(1)!;
        final codec = m.group(2)!.toUpperCase();
        ptByCodec.putIfAbsent(codec, () => <String>[]).add(pt);
      }
    }

    final parts = lines[videoIdx].split(' ');
    if (parts.length <= 4) return sdp;
    final header = parts.sublist(0, 3);
    final existingPts = parts.sublist(3);

    final ordered = <String>[];
    for (final wanted in preferredOrder) {
      final pts = ptByCodec[wanted.toUpperCase()] ?? const <String>[];
      for (final pt in pts) {
        if (existingPts.contains(pt) && !ordered.contains(pt)) {
          ordered.add(pt);
        }
      }
    }
    for (final pt in existingPts) {
      if (!ordered.contains(pt)) ordered.add(pt);
    }

    lines[videoIdx] = [...header, ...ordered].join(' ');
    return lines.join('\r\n');
  }
}
