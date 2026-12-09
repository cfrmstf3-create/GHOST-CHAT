import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../constants/app_colors.dart';

/// Network, Base64 Data URI veya yerel dosya görsellerini otomatik algılayıp
/// şık ve neon temalı biçimde gösteren bileşen.
class GhostMediaView extends StatelessWidget {
  final String imageSource;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  const GhostMediaView({
    super.key,
    required this.imageSource,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveRadius = borderRadius ?? BorderRadius.circular(12);

    Widget imageWidget;
    final cachePx = _decodeCap(context);
    if (_looksLikeVideo(imageSource)) {
      imageWidget = _buildErrorWidget();
    } else if (imageSource.startsWith('data:image')) {
      // Base64 Data URI
      try {
        final commaIdx = imageSource.indexOf(',');
        final base64Data =
            commaIdx != -1 ? imageSource.substring(commaIdx + 1) : imageSource;
        final bytes = base64Decode(base64Data);
        imageWidget = Image.memory(
          bytes,
          width: width,
          height: height,
          fit: fit,
          cacheWidth: cachePx,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, __, ___) => _buildErrorWidget(),
        );
      } catch (e) {
        imageWidget = _buildErrorWidget();
      }
    } else if (imageSource.startsWith('http://') ||
        imageSource.startsWith('https://')) {
      // Web / Network URL. Tam boyutu çözmek zayıf ekran kartında uygulamayı kapatır.
      imageWidget = CachedNetworkImage(
        imageUrl: imageSource,
        width: width,
        height: height,
        fit: fit,
        maxHeightDiskCache: 1600,
        maxWidthDiskCache: 1600,
        memCacheWidth: cachePx,
        placeholder: (context, url) => Container(
          width: width,
          height: height ?? 160,
          color: AppColors.surfaceColor,
          child: Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.lightNeonPurple,
            ),
          ),
        ),
        errorWidget: (context, url, error) => _buildErrorWidget(),
      );
    } else {
      // Yerel dosya yolu
      try {
        final file = File(imageSource);
        if (file.existsSync()) {
          imageWidget = Image.file(
            file,
            width: width,
            height: height,
            fit: fit,
            cacheWidth: cachePx,
            filterQuality: FilterQuality.low,
            errorBuilder: (_, __, ___) => _buildErrorWidget(),
          );
        } else {
          imageWidget = _buildErrorWidget();
        }
      } catch (_) {
        imageWidget = _buildErrorWidget();
      }
    }

    return ClipRRect(
      borderRadius: effectiveRadius,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceColor,
          borderRadius: effectiveRadius,
          border: Border.all(
            color: AppColors.primaryNeonPurple.withOpacity(0.3),
            width: 1,
          ),
        ),
        child: imageWidget,
      ),
    );
  }

  int _decodeCap(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final logical = width;
    final px = (logical != null && logical.isFinite ? logical : 720) * dpr;
    return px.round().clamp(64, 1600);
  }

  bool _looksLikeVideo(String source) {
    final lower = source.toLowerCase();
    return lower.startsWith('data:video') ||
        lower.contains('.mp4') ||
        lower.contains('.webm') ||
        lower.contains('.mov');
  }

  Widget _buildErrorWidget() {
    return Container(
      width: width,
      height: height ?? 120,
      color: AppColors.surfaceColor,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined,
              color: AppColors.secondaryText, size: 28),
          SizedBox(height: 4),
          Text('Görsel yüklenemedi',
              style: TextStyle(color: AppColors.hintText, fontSize: 11)),
        ],
      ),
    );
  }
}
