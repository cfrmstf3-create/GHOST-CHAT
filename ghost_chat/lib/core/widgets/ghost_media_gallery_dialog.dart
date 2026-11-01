import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/app_colors.dart';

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
  State<GhostMediaGalleryDialog> createState() => _GhostMediaGalleryDialogState();
}

class _GhostMediaGalleryDialogState extends State<GhostMediaGalleryDialog> {
  final TransformationController _transformController = TransformationController();
  bool _zoomed = false;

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

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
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
                              : () => _transformController.value = Matrix4.identity()..scale(2.0),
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
      );
    } else if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty) {
      return Image.network(
        widget.imageUrl!,
        fit: BoxFit.contain,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          final total = progress.expectedTotalBytes;
          return SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: AppColors.accent,
              value: total != null && total > 0 ? progress.cumulativeBytesLoaded / total : null,
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) => const _ImageMessage(
          icon: Icons.broken_image_outlined,
          text: 'Görsel yüklenemedi',
        ),
      );
    }
    return const _ImageMessage(icon: Icons.image_not_supported_outlined, text: 'Görsel bulunamadı');
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _ControlButton({required this.icon, required this.tooltip, required this.onPressed});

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
