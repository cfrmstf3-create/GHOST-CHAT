import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Filigran bilgisi (userId ve timestamp)
class WatermarkInfo {
  final String userId;
  final DateTime timestamp;
  final bool isValid;

  const WatermarkInfo({
    required this.userId,
    required this.timestamp,
    required this.isValid,
  });

  @override
  String toString() => 'WatermarkInfo(userId: $userId, timestamp: $timestamp, isValid: $isValid)';
}

/// Görsel filigran servisi - LSB (Least Significant Bit) yöntemi ile
/// görünmez kullanıcı damgası (userId|timestamp) görsellere gömülür
/// 
/// LSB Steganografi:
/// - Her pikselin RGB kanallarının en düşük bitine veri gömülür
/// - 1 piksel = 3 bit veri (R, G, B'nin LSB'si)
/// - 1000 piksel = 3000 bit = 375 byte kapasitesi
/// - Gözle görünür kalite kaybı yok (±1 renk değişimi imperceptible)
class WatermarkService {
  static final WatermarkService _instance = WatermarkService._internal();
  factory WatermarkService() => _instance;
  static WatermarkService get instance => _instance;

  WatermarkService._internal();

  static const int _maxWatermarkPixels = 1000; // İlk 1000 piksel için LSB embedding
  static const int _bitsPerPixel = 3; // RGB kanalları, her biri 1 bit
  static const int _maxCapacity = (_maxWatermarkPixels * _bitsPerPixel) ~/ 8; // 375 byte

  /// Görsele görünmez filigran gömülür (userId|timestamp formatında)
  /// 
  /// Returns: Filigranlanmış yeni dosya veya hata durumunda null
  Future<File?> embedWatermark(File imageFile, String watermarkData) async {
    try {
      // Filigran verisini validasyon
      if (watermarkData.isEmpty || watermarkData.length > _maxCapacity) {
        debugPrint('❌ Watermark data too large or empty: ${watermarkData.length} bytes');
        return null;
      }

      // Görseli decode et
      final bytes = await imageFile.readAsBytes();
      final image = img.decodeImage(bytes);
      
      if (image == null) {
        debugPrint('❌ Failed to decode image for watermarking');
        return null;
      }

      // Minimum boyut kontrolü
      final totalPixels = image.width * image.height;
      if (totalPixels < _maxWatermarkPixels) {
        debugPrint('⚠️ Image too small for watermarking: ${image.width}x${image.height}');
        return null;
      }

      // Filigran verisini binary'e çevir
      final dataBytes = utf8.encode(watermarkData);
      final dataBits = _bytesToBits(dataBytes);

      // LSB embedding: İlk N pikselin RGB kanallarına bit gömülmesi
      int bitIndex = 0;
      bool embedded = false;

      outerLoop:
      for (int y = 0; y < image.height && bitIndex < dataBits.length; y++) {
        for (int x = 0; x < image.width && bitIndex < dataBits.length; x++) {
          final pixel = image.getPixel(x, y);
          
          // R, G, B kanallarını oku
          int r = pixel.r.toInt();
          int g = pixel.g.toInt();
          int b = pixel.b.toInt();

          // Her kanala 1 bit göm
          if (bitIndex < dataBits.length) {
            r = (r & 0xFE) | dataBits[bitIndex]; // LSB değiştir
            bitIndex++;
          }
          if (bitIndex < dataBits.length) {
            g = (g & 0xFE) | dataBits[bitIndex];
            bitIndex++;
          }
          if (bitIndex < dataBits.length) {
            b = (b & 0xFE) | dataBits[bitIndex];
            bitIndex++;
          }

          // Yeni pikseli geri yaz
          image.setPixelRgba(x, y, r, g, b, pixel.a.toInt());

          if (bitIndex >= dataBits.length) {
            embedded = true;
            break outerLoop;
          }
        }
      }

      if (!embedded) {
        debugPrint('❌ Failed to embed all watermark bits');
        return null;
      }

      // Encode edilmiş görseli kaydet
      final watermarkedBytes = img.encodePng(image);
      final watermarkedFile = File('${imageFile.path}.watermarked.png');
      await watermarkedFile.writeAsBytes(watermarkedBytes);

      debugPrint('✅ Watermark embedded: ${dataBytes.length} bytes in ${bitIndex} bits');
      return watermarkedFile;
    } catch (e) {
      debugPrint('❌ Watermark embedding failed: $e');
      return null;
    }
  }

  /// Görselden gömülü filigranı çıkarır
  /// 
  /// Returns: WatermarkInfo veya hata durumunda null
  Future<WatermarkInfo?> extractWatermark(File imageFile) async {
    try {
      final bytes = await imageFile.readAsBytes();
      final image = img.decodeImage(bytes);
      
      if (image == null) {
        debugPrint('❌ Failed to decode image for watermark extraction');
        return null;
      }

      // İlk N pikselden LSB bitlerini topla
      final List<int> extractedBits = [];
      int pixelCount = 0;

      outerLoop:
      for (int y = 0; y < image.height && pixelCount < _maxWatermarkPixels; y++) {
        for (int x = 0; x < image.width && pixelCount < _maxWatermarkPixels; x++) {
          final pixel = image.getPixel(x, y);
          
          // R, G, B kanallarından LSB oku
          extractedBits.add(pixel.r.toInt() & 1);
          extractedBits.add(pixel.g.toInt() & 1);
          extractedBits.add(pixel.b.toInt() & 1);

          pixelCount++;
          if (extractedBits.length >= _maxCapacity * 8) {
            break outerLoop;
          }
        }
      }

      // Bitleri byte'a çevir
      final extractedBytes = _bitsToBytes(extractedBits);
      
      // Null terminator'a kadar oku veya geçersiz karakterde dur
      final dataBytes = <int>[];
      for (final byte in extractedBytes) {
        if (byte == 0 || byte > 127) break; // ASCII sınırı veya null
        dataBytes.add(byte);
      }

      if (dataBytes.isEmpty) {
        return null;
      }

      final watermarkData = utf8.decode(dataBytes, allowMalformed: true);

      // Formatı validasyon: userId|timestamp
      if (!watermarkData.contains('|')) {
        return WatermarkInfo(userId: '', timestamp: DateTime.now(), isValid: false);
      }

      final parts = watermarkData.split('|');
      if (parts.length != 2) {
        return WatermarkInfo(userId: '', timestamp: DateTime.now(), isValid: false);
      }

      final userId = parts[0];
      final timestampMs = int.tryParse(parts[1]);

      if (userId.isEmpty || timestampMs == null) {
        return WatermarkInfo(userId: '', timestamp: DateTime.now(), isValid: false);
      }

      final timestamp = DateTime.fromMillisecondsSinceEpoch(timestampMs);

      debugPrint('✅ Watermark extracted: $watermarkData');
      return WatermarkInfo(userId: userId, timestamp: timestamp, isValid: true);
    } catch (e) {
      debugPrint('❌ Watermark extraction failed: $e');
      return null;
    }
  }

  /// Byte listesini bit listesine çevirir (LSB first)
  List<int> _bytesToBits(List<int> bytes) {
    final bits = <int>[];
    for (final byte in bytes) {
      for (int i = 0; i < 8; i++) {
        bits.add((byte >> i) & 1);
      }
    }
    return bits;
  }

  /// Bit listesini byte listesine çevirir
  List<int> _bitsToBytes(List<int> bits) {
    final bytes = <int>[];
    for (int i = 0; i < bits.length; i += 8) {
      int byte = 0;
      for (int j = 0; j < 8 && i + j < bits.length; j++) {
        byte |= (bits[i + j] << j);
      }
      bytes.add(byte);
    }
    return bytes;
  }
}
