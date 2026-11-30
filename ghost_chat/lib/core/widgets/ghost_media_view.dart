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
    if (imageSource.startsWith('data:image')) {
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
          errorBuilder: (_, __, ___) => _buildErrorWidget(),
        );
      } catch (e) {
        imageWidget = _buildErrorWidget();
      }
    } else if (imageSource.startsWith('http://') ||
        imageSource.startsWith('https://')) {
      // Web / Network URL
      imageWidget = CachedNetworkImage(
        imageUrl: imageSource,
        width: width,
        height: height,
        fit: fit,
        maxHeightDiskCache: 1024,
        maxWidthDiskCache: 1024,
        memCacheHeight: 512,
        memCacheWidth: 512,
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
