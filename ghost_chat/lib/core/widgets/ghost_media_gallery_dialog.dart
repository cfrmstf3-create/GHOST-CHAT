import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../constants/app_colors.dart';
import '../security/watermark_service.dart';

/// Sohbette paylaşılan görseller için yakınlaştırılabilir (pinch-to-zoom),
/// tam ekran önizleme penceresi.
class GhostMediaGalleryDialog extends StatefulWidget {
  final String? imageUrl;
  final File? localFile;
  final String? title;

  const GhostMediaGalleryDialog({
    super.key,
    this.imageUrl,
    this.localFile,
    this.title,
  });

  static void show(
    BuildContext context, {
    String? imageUrl,
    File? localFile,
    String? title,
  }) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.92),
      builder: (ctx) => GhostMediaGalleryDialog(
        imageUrl: imageUrl,
        localFile: localFile,
        title: title,
      ),
    );
  }

  @override
  State<GhostMediaGalleryDialog> createState() =>
      _GhostMediaGalleryDialogState();
}

class _GhostMediaGalleryDialogState extends State<GhostMediaGalleryDialog> {
  final TransformationController _transformController =
      TransformationController();
  bool _zoomed = false;
  bool _checkingWatermark = false;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransform);
  }

  @override
  void dispose() {
    _transformController.removeListener(_onTransform);
    _transformController.dispose();
    super.dispose();
  }

  void _onTransform() {
    final zoomed = _transformController.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _resetZoom() {
    _transformController.value = Matrix4.identity();
  }

  Future<void> _checkWatermark() async {
    if (_checkingWatermark) return;

    setState(() {
      _checkingWatermark = true;
    });

    try {
      File? fileToCheck;

      // Yerel dosya varsa onu kullan
      if (widget.localFile != null && widget.localFile!.existsSync()) {
        fileToCheck = widget.localFile;
      }
      // URL varsa indir
      else if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty) {
        final response = await http.get(Uri.parse(widget.imageUrl!));
        if (response.statusCode == 200) {
          final tempDir = await getTemporaryDirectory();
          final tempFile = File('${tempDir.path}/temp_watermark_check.png');
          await tempFile.writeAsBytes(response.bodyBytes);
          fileToCheck = tempFile;
        }
      }

      if (fileToCheck != null && mounted) {
        final info =
            await WatermarkService.instance.extractWatermark(fileToCheck);
        if (mounted) {
          setState(() {
            _checkingWatermark = false;
          });
          _showWatermarkDialog(info);
        }
      } else {
        if (mounted) {
          setState(() => _checkingWatermark = false);
          _showWatermarkDialog(null);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _checkingWatermark = false);
        _showWatermarkDialog(null);
      }
    }
  }

  void _showWatermarkDialog(WatermarkInfo? info) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          'Filigran Bilgisi',
          style: TextStyle(
              color: AppColors.textPrimary, fontWeight: FontWeight.w600),
        ),
        content: info != null && info.isValid
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bu görselde gömülü filigran tespit edildi:',
                    style:
                        TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  _InfoRow(label: 'Kullanıcı ID', value: info.userId),
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Gönderim zamanı',
                    value: _formatTimestamp(info.timestamp),
                  ),
                ],
              )
            : Text(
                'Bu görselde filigran tespit edilemedi.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Tamam', style: TextStyle(color: AppColors.accent)),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime timestamp) {
    final now = DateTime.now();
    final diff = now.difference(timestamp);

    if (diff.inDays > 0) {
      return '${timestamp.day}/${timestamp.month}/${timestamp.year} ${timestamp.hour}:${timestamp.minute.toString().padLeft(2, '0')}';
    } else if (diff.inHours > 0) {
      return '${diff.inHours} saat önce';
    } else if (diff.inMinutes > 0) {
      return '${diff.inMinutes} dakika önce';
    } else {
      return 'Az önce';
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              // Boş alana dokununca kapat
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),

              // Yakınlaştırılabilir görsel alanı
              Positioned.fill(
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 72, 16, 24),
                    child: InteractiveViewer(
                      transformationController: _transformController,
                      minScale: 0.5,
                      maxScale: 4.0,
                      clipBehavior: Clip.none,
                      child: Center(
                        child: GestureDetector(
                          // Görselin kendisine dokunmak diyaloğu kapatmasın
                          onTap: () {},
                          onDoubleTap: _zoomed
                              ? _resetZoom
                              : () => _transformController.value =
                                  Matrix4.identity()..scale(2.0),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: _buildImage(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Üst kontrol çubuğu
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: widget.title != null
                              ? Text(
                                  widget.title!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (_zoomed)
                          _ControlButton(
                            icon: Icons.zoom_out_map_rounded,
                            tooltip: 'Yakınlaştırmayı sıfırla',
                            onPressed: _resetZoom,
                          ),
                        const SizedBox(width: 8),
                        _ControlButton(
                          icon: Icons.info_outline_rounded,
                          tooltip: 'Filigran Bilgisi',
                          onPressed: _checkWatermark,
                        ),
                        const SizedBox(width: 8),
                        _ControlButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Kapat (Esc)',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImage() {
    if (widget.localFile != null && widget.localFile!.existsSync()) {
      return Image.file(
        widget.localFile!,
        fit: BoxFit.contain,
        cacheWidth: 1600,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => const _ImageMessage(
          icon: Icons.broken_image_outlined,
          text: 'Görsel yüklenemedi',
        ),
      );
    } else if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty) {
      final url = widget.imageUrl!.trim();
      if (url.startsWith('data:image')) {
        try {
          final comma = url.indexOf(',');
          if (comma > 0) {
            final bytes = base64Decode(url.substring(comma + 1));
            return Image.memory(
              bytes,
              fit: BoxFit.contain,
              cacheWidth: 1600,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => const _ImageMessage(
                icon: Icons.broken_image_outlined,
                text: 'Görsel yüklenemedi',
              ),
            );
          }
        } catch (_) {
          return const _ImageMessage(
            icon: Icons.broken_image_outlined,
            text: 'Görsel yüklenemedi',
          );
        }
      }
      if (url.startsWith('data:video') ||
          url.toLowerCase().contains('.mp4') ||
          url.toLowerCase().contains('.webm')) {
        return const _ImageMessage(
          icon: Icons.videocam_off_outlined,
          text: 'Bu bir video. Görsel olarak açılamaz.',
        );
      }
      return CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.contain,
        maxHeightDiskCache: 1600,
        maxWidthDiskCache: 1600,
        memCacheWidth: 1600,
        placeholder: (context, url) => SizedBox(
          width: 48,
          height: 48,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: AppColors.accent,
          ),
        ),
        errorWidget: (context, url, error) => const _ImageMessage(
          icon: Icons.broken_image_outlined,
          text: 'Görsel yüklenemedi',
        ),
      );
    }
    return const _ImageMessage(
        icon: Icons.image_not_supported_outlined, text: 'Görsel bulunamadı');
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _ControlButton(
      {required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withOpacity(0.10),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _ImageMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  const _ImageMessage({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 56, color: Colors.white38),
        const SizedBox(height: 12),
        Text(text, style: const TextStyle(color: Colors.white60, fontSize: 14)),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            '$label:',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}
