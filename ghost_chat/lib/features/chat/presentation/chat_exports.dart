import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/services/app_data_service.dart';
import '../../../core/widgets/ui/ghost_ui.dart';

/// Sohbet mesajını veya tüm sohbeti dosya olarak kaydeder.
class ChatExports {
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String confirmLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok == true;
  }

  static Future<void> deleteForMe(
    BuildContext context, {
    required String otherUid,
    required String messageId,
  }) async {
    final ok = await confirm(
      context,
      title: 'Kendin için sil',
      body:
          'Bu mesaj yalnız sende gizlenir. Karşı taraf kendi sohbetinde görmeye devam eder.',
      confirmLabel: 'Bende sil',
    );
    if (!ok) return;
    await AppDataService.instance.deleteDirectMessageForMe(otherUid, messageId);
    if (!context.mounted) return;
    showGhostToast(context, 'Mesaj sende silindi', type: GhostToastType.success);
  }

  static Future<void> deleteForEveryone(
    BuildContext context, {
    required String otherUid,
    required String messageId,
  }) async {
    final ok = await confirm(
      context,
      title: 'Herkesten sil',
      body: 'Bu mesaj senin ve karşı tarafın sohbetinden kaldırılır.',
      confirmLabel: 'Herkesten sil',
    );
    if (!ok) return;
    await AppDataService.instance.deleteDirectMessage(otherUid, messageId);
    if (!context.mounted) return;
    showGhostToast(context, 'Mesaj herkesten silindi',
        type: GhostToastType.success);
  }

  static Future<void> deleteChat(
    BuildContext context, {
    required String otherUid,
    required String name,
  }) async {
    final ok = await confirm(
      context,
      title: 'Sohbeti sil',
      body:
          '$name ile sohbetin bu hesapta kapanır. Karşı tarafın kopyası durur. Yeni mesaj gelirse sohbet yeniden açılır.',
      confirmLabel: 'Sohbeti sil',
    );
    if (!ok) return;
    await AppDataService.instance.deleteConversation(otherUid);
    if (!context.mounted) return;
    showGhostToast(context, 'Sohbet silindi', type: GhostToastType.success);
  }

  static Future<void> downloadMessage(
    BuildContext context, {
    required String name,
    required String text,
    String? imageUrl,
    String? audioDataUri,
    DateTime? time,
  }) async {
    final media = (audioDataUri != null && audioDataUri.isNotEmpty)
        ? audioDataUri
        : imageUrl;
    if (media != null && media.isNotEmpty) {
      final bytes = await _bytesFrom(media);
      if (!context.mounted) return;
      if (bytes == null) {
        showGhostToast(context, 'Dosya indirilemedi', type: GhostToastType.error);
        return;
      }
      final stamp = _stamp(time);
      final ext = _ext(media);
      await _save(
        context,
        fileName: 'ghost-$stamp$ext',
        bytes: bytes,
      );
      return;
    }
    final body = text.trim().isEmpty ? '(boş mesaj)' : text.trim();
    await _save(
      context,
      fileName: 'ghost-mesaj-${_stamp(time)}.txt',
      bytes: Uint8List.fromList(utf8.encode('$name\n$body\n')),
    );
  }

  static Future<void> downloadChat(
    BuildContext context, {
    required String name,
    required List<GhostChatMessage> messages,
    required String myUid,
  }) async {
    final buffer = StringBuffer()
      ..writeln('GHOST CHAT')
      ..writeln(name)
      ..writeln('');
    for (final message in messages) {
      final who = message.senderUid == myUid ? 'Sen' : name;
      final clock = _clock(message.timestamp);
      final line = message.text.trim().isNotEmpty
          ? message.text.trim()
          : (message.audioDataUri != null
              ? '[sesli mesaj]'
              : (message.imageUrl != null ? '[medya]' : ''));
      buffer.writeln('[$clock] $who: $line');
    }
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
    await _save(
      context,
      fileName: 'ghost-sohbet-${safe.isEmpty ? 'kisi' : safe}.txt',
      bytes: Uint8List.fromList(utf8.encode(buffer.toString())),
    );
  }

  static Future<void> _save(
    BuildContext context, {
    required String fileName,
    required Uint8List bytes,
  }) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'İndir',
      fileName: fileName,
      bytes: bytes,
    );
    if (!context.mounted || path == null || path.isEmpty) return;
    final file = File(path);
    if (!await file.exists() || await file.length() == 0) {
      await file.writeAsBytes(bytes, flush: true);
    }
    if (!context.mounted) return;
    showGhostToast(context, 'İndirildi', type: GhostToastType.success);
  }

  static Future<Uint8List?> _bytesFrom(String source) async {
    try {
      if (source.startsWith('data:')) {
        final comma = source.indexOf(',');
        if (comma < 0) return null;
        return base64Decode(source.substring(comma + 1));
      }
      if (source.startsWith('http://') || source.startsWith('https://')) {
        final client = HttpClient();
        try {
          final request = await client.getUrl(Uri.parse(source));
          final response =
              await request.close().timeout(const Duration(seconds: 25));
          if (response.statusCode != 200) return null;
          final builder = BytesBuilder(copy: false);
          var total = 0;
          await for (final chunk in response) {
            total += chunk.length;
            if (total > 24 * 1024 * 1024) return null;
            builder.add(chunk);
          }
          return builder.takeBytes();
        } finally {
          client.close(force: true);
        }
      }
    } catch (_) {}
    return null;
  }

  static String _ext(String source) {
    final lower = source.toLowerCase();
    if (lower.contains('audio') || lower.contains('.m4a') || lower.contains('.mp3')) {
      return '.m4a';
    }
    if (lower.contains('png')) return '.png';
    if (lower.contains('webp')) return '.webp';
    if (lower.contains('gif')) return '.gif';
    if (lower.contains('pdf')) return '.pdf';
    if (lower.contains('mp4')) return '.mp4';
    return '.jpg';
  }

  static String _stamp(DateTime? time) {
    final t = time ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}';
  }

  static String _clock(DateTime time) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(time.day)}.${two(time.month)} ${two(time.hour)}:${two(time.minute)}';
  }
}
