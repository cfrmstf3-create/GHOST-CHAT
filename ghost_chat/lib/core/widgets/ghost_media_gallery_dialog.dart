import 'dart:io';
import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Sohbette paylaşılan görseller için akıcı, yakınlaştırılabilir (Pinch-to-zoom)
/// ve tam ekran galeri önizleme penceresi.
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
      barrierColor: Colors.black.withOpacity(0.9),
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

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _resetZoom() {
    _transformController.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // 1. Yakınlaştırılabilir & Kaydırılabilir Görsel Alanı
          Center(
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: 0.5,
              maxScale: 4.0,
              clipBehavior: Clip.none,
              child: _buildImage(),
            ),
          ),

          // 2. Üst Kontrol Barı (Kapat, Başlık, Yakınlaştırmayı Sıfırla)
          Positioned(
            top: 40,
            left: 20,
            right: 20,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (widget.title != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      widget.title!,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  )
                else
                  const SizedBox.shrink(),

                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.zoom_out_map, color: Colors.white),
                      tooltip: 'Yakınlaştırmayı Sıfırla',
                      onPressed: _resetZoom,
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white, size: 28),
                      tooltip: 'Kapat (Esc)',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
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
          return Center(
            child: CircularProgressIndicator(color: AppColors.primaryNeonPurple),
          );
        },
        errorBuilder: (context, error, stackTrace) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.broken_image, size: 64, color: Colors.white54),
                SizedBox(height: 12),
                Text('Görsel yüklenemedi', style: TextStyle(color: Colors.white54)),
              ],
            ),
          );
        },
      );
    }
    return const Icon(Icons.image_not_supported, size: 64, color: Colors.white54);
  }
}
