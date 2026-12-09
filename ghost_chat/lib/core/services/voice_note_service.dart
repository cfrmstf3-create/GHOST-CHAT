import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Çoklu Platform Sesli Mesaj (Voice Note) Kayıt ve Oynatma Servisi.
///
/// Ek yerel eklenti gerektirmeden:
/// * Mobil/Web üzerinde `flutter_webrtc` [MediaRecorder],
/// * Linux/macOS/Windows masaüstünde sistem ses kaydedicisi (`arecord` / `ffmpeg`)
/// kullanarak 30 saniyeye kadar kompakt sesli not kaydeder ve `data:audio/...;base64,...`
/// biçiminde paketler.
class VoiceNoteService {
  VoiceNoteService._();
  static final VoiceNoteService instance = VoiceNoteService._();

  MediaRecorder? _webrtcRecorder;
  MediaStream? _micStream;
  Process? _desktopRecProcess;
  String? _activeFilePath;
  DateTime? _startedAt;
  bool _recording = false;

  bool get isRecording => _recording;

  /// Ses kaydını başlatır. Başarılıysa `true` döner.
  Future<bool> startRecording() async {
    if (_recording) return true;
    try {
      final tempDir = await getTemporaryDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;

      if (!kIsWeb && Platform.isLinux) {
        final outPath = '${tempDir.path}/ghost_vn_$ts.wav';
        // ALSA arecord (16kHz mono 8-bit -> saniyede yalnızca ~16 KB!)
        _desktopRecProcess = await Process.start('arecord', [
          '-f',
          'U8',
          '-r',
          '16000',
          '-c',
          '1',
          '-d',
          '25',
          outPath,
        ]);
        _activeFilePath = outPath;
        _startedAt = DateTime.now();
        _recording = true;
        return true;
      }

      // Android / iOS / Windows / macOS: flutter_webrtc MediaRecorder
      final outPath = '${tempDir.path}/ghost_vn_$ts.m4a';
      _micStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': false,
      });
      final recorder = MediaRecorder();
      final audioTrack = _micStream!.getAudioTracks().isNotEmpty
          ? _micStream!.getAudioTracks().first
          : null;
      await recorder.start(
        outPath,
        audioChannel: RecorderAudioChannel.INPUT,
        videoTrack: null,
      );
      if (audioTrack == null) {
        debugPrint('VoiceNoteService: audioTrack bulunamadı');
      }
      _webrtcRecorder = recorder;
      _activeFilePath = outPath;
      _startedAt = DateTime.now();
      _recording = true;
      return true;
    } catch (e) {
      debugPrint('VoiceNoteService.startRecording hatası: $e');
      await cancelRecording();
      return false;
    }
  }

  /// Kaydı durdurur ve `(dataUri, durationSec)` döndürür.
  Future<({String dataUri, int durationSec})?> stopRecording() async {
    if (!_recording) return null;
    _recording = false;

    final elapsed = _startedAt != null
        ? DateTime.now().difference(_startedAt!).inSeconds.clamp(1, 60)
        : 1;
    final path = _activeFilePath;
    _activeFilePath = null;
    _startedAt = null;

    try {
      if (_desktopRecProcess != null) {
        _desktopRecProcess!.kill(ProcessSignal.sigint);
        await _desktopRecProcess!.exitCode
            .timeout(const Duration(seconds: 2), onTimeout: () => 0);
        _desktopRecProcess = null;
      }
      if (_webrtcRecorder != null) {
        await _webrtcRecorder!.stop();
        _webrtcRecorder = null;
      }
      if (_micStream != null) {
        for (final t in _micStream!.getTracks()) {
          await t.stop();
        }
        await _micStream!.dispose();
        _micStream = null;
      }

      if (path == null) return null;
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      try {
        await file.delete();
      } catch (_) {}

      if (bytes.isEmpty || bytes.length > 480 * 1024) {
        debugPrint('VoiceNoteService: geçersiz boyut (${bytes.length} byte)');
        return null;
      }

      final mime = path.endsWith('.wav') ? 'audio/wav' : 'audio/mp4';
      return (
        dataUri: 'data:$mime;base64,${base64Encode(bytes)}',
        durationSec: elapsed,
      );
    } catch (e) {
      debugPrint('VoiceNoteService.stopRecording hatası: $e');
      return null;
    }
  }

  Future<void> cancelRecording() async {
    _recording = false;
    try {
      _desktopRecProcess?.kill(ProcessSignal.sigint);
    } catch (_) {}
    _desktopRecProcess = null;
    try {
      await _webrtcRecorder?.stop();
    } catch (_) {}
    _webrtcRecorder = null;
    try {
      if (_micStream != null) {
        for (final t in _micStream!.getTracks()) {
          await t.stop();
        }
        await _micStream!.dispose();
      }
    } catch (_) {}
    _micStream = null;
    if (_activeFilePath != null) {
      try {
        await File(_activeFilePath!).delete();
      } catch (_) {}
      _activeFilePath = null;
    }
  }

  /// Base64 ses verisini veya uzak ses URL'sini oynatır.
  Future<void> playVoiceNote(String source) async {
    try {
      if (source.startsWith('http://') || source.startsWith('https://')) {
        final client = HttpClient();
        try {
          final req = await client.getUrl(Uri.parse(source));
          final res = await req.close().timeout(const Duration(seconds: 20));
          if (res.statusCode != 200) return;
          final bytes = <int>[];
          await for (final chunk in res) {
            bytes.addAll(chunk);
            if (bytes.length > 8 * 1024 * 1024) return;
          }
          final lower = source.toLowerCase();
          final ext = lower.contains('.wav')
              ? 'wav'
              : lower.contains('.mp3')
                  ? 'mp3'
                  : 'm4a';
          final tempDir = await getTemporaryDirectory();
          final out = File(
            '${tempDir.path}/ghost_play_${DateTime.now().millisecondsSinceEpoch}.$ext',
          );
          await out.writeAsBytes(bytes);
          await _playLocalFile(out);
        } finally {
          client.close(force: true);
        }
        return;
      }

      if (!source.startsWith('data:audio/')) return;
      final comma = source.indexOf(',');
      if (comma < 0) return;
      final header = source.substring(0, comma);
      final bytes = base64Decode(source.substring(comma + 1));
      final ext = header.contains('wav') ? 'wav' : 'm4a';

      final tempDir = await getTemporaryDirectory();
      final out = File(
        '${tempDir.path}/ghost_play_${DateTime.now().millisecondsSinceEpoch}.$ext',
      );
      await out.writeAsBytes(bytes);
      await _playLocalFile(out);
    } catch (e) {
      debugPrint('VoiceNoteService.playVoiceNote hatası: $e');
    }
  }

  Future<void> _playLocalFile(File out) async {
    try {
      if (!kIsWeb && Platform.isLinux) {
        // paplay (PulseAudio/PipeWire) veya aplay ile arka planda çal
        try {
          await Process.run('paplay', [out.path]);
          return;
        } catch (_) {
          await Process.run('aplay', [out.path]);
          return;
        }
      }
      if (!kIsWeb && Platform.isMacOS) {
        await Process.run('afplay', [out.path]);
        return;
      }

      final fileUri = Uri.file(out.path);
      if (await canLaunchUrl(fileUri)) {
        await launchUrl(fileUri);
      }
    } catch (e) {
      debugPrint('VoiceNoteService.playVoiceNote hatası: $e');
    }
  }
}
