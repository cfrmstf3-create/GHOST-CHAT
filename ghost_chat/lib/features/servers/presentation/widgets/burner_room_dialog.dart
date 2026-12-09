import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/security/explicit_content_guard.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/burner_room_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Tek seferlik kendi kendini imha eden Buharlaşan Oda oluşturma/sohbet diyaloğu.
Future<void> showBurnerRoomDialog(
  BuildContext context, {
  int initialMinutes = 60,
}) async {
  final room = BurnerRoomService.instance.createRoom(
    title: 'Buharlaşan Oda',
    ttlMinutes: initialMinutes,
  );
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _BurnerRoomDialog(code: room.code),
  );
}

class _BurnerRoomDialog extends StatefulWidget {
  final String code;
  const _BurnerRoomDialog({required this.code});

  @override
  State<_BurnerRoomDialog> createState() => _BurnerRoomDialogState();
}

class _BurnerRoomDialogState extends State<_BurnerRoomDialog> {
  final TextEditingController _msgCtrl = TextEditingController();
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      BurnerRoomService.instance.purgeExpired();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _msgCtrl.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final room = BurnerRoomService.instance.getRoom(widget.code);
    if (room == null) {
      return AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Oda İmha Edildi'),
        content: const Text('Buharlaşan oda ve tüm mesajları kalıcı olarak silindi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Kapat'),
          ),
        ],
      );
    }

    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          const Icon(Icons.local_fire_department_rounded,
              color: Colors.deepOrangeAccent, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(room.code,
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
                Text(
                  'Kalan süre: ${_fmt(room.remaining)} · Yalnızca RAM',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Kodu Kopyala',
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: room.code));
              showGhostToast(context, 'Oda kodu kopyalandı: ${room.code}');
            },
          ),
        ],
      ),
      content: SizedBox(
        width: 380,
        height: 280,
        child: Column(
          children: [
            Expanded(
              child: room.messages.isEmpty
                  ? Center(
                      child: Text(
                        'Bu odadaki mesajlar diske veya buluta yazılmaz.\nSüre dolunca kendiliğinden yok olur.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 12.5),
                      ),
                    )
                  : ListView.builder(
                      itemCount: room.messages.length,
                      itemBuilder: (_, i) {
                        final m = room.messages[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.sender,
                                  style: TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  m.text,
                                  style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 13.5),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _msgCtrl,
                    decoration: InputDecoration(
                      hintText: 'Geçici mesaj yaz...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _send,
                  icon: const Icon(Icons.send_rounded, size: 18),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            BurnerRoomService.instance.destroyRoom(room.code);
            Navigator.of(context).pop();
          },
          child: const Text('Şimdi İmha Et',
              style: TextStyle(color: Colors.redAccent)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Gizle'),
        ),
      ],
    );
  }

  void _send() {
    if (ExplicitContentGuard.textIsExplicit(_msgCtrl.text)) {
      showGhostToast(
        context,
        const ExplicitContentException().message,
        type: GhostToastType.error,
      );
      return;
    }
    final sender = AppDataService.instance.currentUser.username;
    if (BurnerRoomService.instance.sendMessage(
      widget.code,
      sender: sender.isEmpty ? 'Ben' : sender,
      text: _msgCtrl.text,
    )) {
      _msgCtrl.clear();
      setState(() {});
    }
  }
}
