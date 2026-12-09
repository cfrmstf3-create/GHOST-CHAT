import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:mime/mime.dart';
import '../../firebase_options.dart';
import '../security/auth_token_manager.dart';
import '../security/explicit_content_guard.dart';
import '../security/input_sanitizer.dart';
import '../security/pinned_http_client.dart';
import '../security/watermark_service.dart';
import 'app_data_service.dart';
import 'firestore_rest.dart';
import 'ghost_guard_service.dart';
import 'package:firebase_auth/firebase_auth.dart';

class MediaService {
  static String get storageBucket =>
      DefaultFirebaseOptions.currentPlatform.storageBucket ??
      'ghost-chat-ae9f9.firebasestorage.app';

  static String get _storageBucket => storageBucket;

  static const String _backendBase = String.fromEnvironment(
    'GHOST_BACKEND_URL',
    defaultValue: 'https://ghost-chat-backend.onrender.com',
  );

  /// Katman 2: Backend Multimodal AI Vision (Gemini Vision / OpenAI Omni Moderation).
  static Future<ExplicitScanResult?> _scanWithBackendAi(Uint8List bytes) async {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      final thumb = decoded.width > 256
          ? img.copyResize(decoded, width: 256)
          : decoded;
      final jpg = Uint8List.fromList(img.encodeJpg(thumb, quality: 72));
      final b64 = base64Encode(jpg);
      final resp = await http
          .post(
            Uri.parse('$_backendBase/api/moderation/analyze-media'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'imageBase64': b64, 'mimeType': 'image/jpeg'}),
          )
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      if (data['blocked'] == true) {
        final provider = '${data['provider'] ?? 'AI'}';
        final cat = '${data['category'] ?? 'NSFW / Şiddet'}';
        final reason =
            '${data['reason'] ?? 'Ghost Guard AI uygunsuz görseli engelledi.'} [$provider]';
        return ExplicitScanResult(
          blocked: true,
          category: cat,
          reason: reason,
          score: (data['confidence'] as num?)?.toDouble() ?? 0.95,
        );
      }
    } catch (_) {
      // Backend çevrimdışıysa cihaz içi Katman 1 sonucuyla devam edilir.
    }
    return null;
  }

  static void _reportBlockedMedia(
    String category,
    String reason,
    String filePath,
  ) {
    final user = AppDataService.instance.currentUser;
    final uid = _resolveAuthenticatedUid() ?? user.uid;
    final handle = user.username.isNotEmpty ? '@${user.username}' : uid;
    final baseName = filePath.split(RegExp(r'[\\/]')).last;
    final detail = '$handle ($uid) · Dosya: $baseName · $reason';

    GhostGuardService.instance.logSecurityEvent(
      type: 'Engellenen Medya ($category)',
      details: detail,
      level: ThreatLevel.dangerous,
    );

    unawaited(FirestoreRest.addDoc('admin_audit_logs', {
      'action': 'MEDIA_BLOCKED',
      'category': category,
      'adminName': 'GHOST GUARD AI',
      'targetUid': uid,
      'targetHandle': handle,
      'fileName': baseName,
      'details': detail,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    }).catchError((_) => null));
  }

  /// Kimliği doğrulanmış kullanıcı UID'sini güvenli biçimde çözer.
  static String? _resolveAuthenticatedUid() {
    try {
      final fbUid = FirebaseAuth.instance.currentUser?.uid;
      if (fbUid != null && fbUid.isNotEmpty) return fbUid;
    } catch (_) {}
    final mgrUid = AuthTokenManager.instance.uid;
    if (mgrUid != null && mgrUid.isNotEmpty) return mgrUid;
    final appUid = AppDataService.instance.currentUser.uid;
    if (appUid.isNotEmpty) return appUid;
    return null;
  }

  /// Firebase Storage yükleme yolunu oluşturur; boş/oturumsuz UID kabul edilmez.
  @visibleForTesting
  static String buildUploadObjectPath(String? uid, String safeFileName) {
    final trimmedUid = uid?.trim() ?? '';
    if (trimmedUid.isEmpty) {
      throw StateError(
          'Firebase Storage yüklemesi için kimliği doğrulanmış UID gereklidir.');
    }
    return 'uploads/$trimmedUid/$safeFileName';
  }

  /// Virgülle ayrılmış `downloadTokens` yanıtından ilk geçerli jetonu çıkarır.
  @visibleForTesting
  static String? extractDownloadToken(dynamic rawTokens) {
    if (rawTokens == null) return null;
    final tokens = rawTokens
        .toString()
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty);
    return tokens.isEmpty ? null : tokens.first;
  }

  /// Firebase Storage indirme URL'sini oluşturur; jeton boşsa `?token=` eklemez.
  @visibleForTesting
  static String buildDownloadUrl(String encodedObjectPath, dynamic rawTokens) {
    final token = extractDownloadToken(rawTokens);
    final base =
        'https://firebasestorage.googleapis.com/v0/b/$_storageBucket/o/$encodedObjectPath?alt=media';
    return token == null
        ? base
        : '$base&token=${Uri.encodeQueryComponent(token)}';
  }
  // Blaze olmadan ücretsiz Cloudinary unsigned upload desteği (opsiyonel)
  static const String _cloudinaryCloud =
      String.fromEnvironment('GHOST_CLOUDINARY_CLOUD', defaultValue: '');
  static const String _cloudinaryPreset =
      String.fromEnvironment('GHOST_CLOUDINARY_PRESET', defaultValue: '');
  // Firestore doküman sınırı (1 MB) aşılmaması için Base64 fallback tavanı.
  static const int _maxBase64FallbackBytes = 350 * 1024;

  /// Masaüstü ve tüm platformlarda dosya/resim seçici açar.
  static Future<File?> pickImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp'],
        allowMultiple: false,
      );

      if (result != null && result.files.isNotEmpty) {
        final path = result.files.single.path;
        if (path != null && path.isNotEmpty) {
          final file = File(path);
          // Güvenlik: Magic-byte ve uzantı doğrulaması
          final err = await FileSecurity.validateImageUpload(file);
          if (err != null) {
            debugPrint('Güvenlik uyarısı: $err');
            return null;
          }
          return file;
        }
      }
    } catch (e) {
      debugPrint('MediaService.pickImage hatası: $e');
    }
    return null;
  }

  /// Video seçici açar (.mp4, .mkv, .mov, .webm, .avi) ve güvenlik kontrolü uygular.
  static Future<File?> pickVideo() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp4', 'mkv', 'mov', 'webm', 'avi'],
        allowMultiple: false,
      );

      if (result != null && result.files.isNotEmpty) {
        final path = result.files.single.path;
        if (path != null && path.isNotEmpty) {
          final file = File(path);
          final err = await FileSecurity.validateFileUpload(file);
          if (err != null) {
            debugPrint('Güvenlik uyarısı (video): $err');
            return null;
          }
          return file;
        }
      }
    } catch (e) {
      debugPrint('MediaService.pickVideo hatası: $e');
    }
    return null;
  }

  /// Genel dosya seçici (çalıştırılabilir / tehlikeli dosyaları engeller).
  static Future<File?> pickAnyFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: false,
      );

      if (result != null && result.files.isNotEmpty) {
        final path = result.files.single.path;
        if (path != null && path.isNotEmpty) {
          final file = File(path);
          final err = await FileSecurity.validateFileUpload(file);
          if (err != null) {
            debugPrint('Güvenlik uyarısı (dosya): $err');
            return null;
          }
          return file;
        }
      }
    } catch (e) {
      debugPrint('MediaService.pickAnyFile hatası: $e');
    }
    return null;
  }

  /// Resmi Base64 Veri URI formatına çevirir (küçük ve orta boyutlu görseller için offline-ready).
  static Future<String> fileToBase64DataUri(File file) async {
    final bytes = await file.readAsBytes();
    final ext = file.path.split('.').last.toLowerCase();
    final mime = ext == 'png'
        ? 'image/png'
        : ext == 'gif'
            ? 'image/gif'
            : ext == 'webp'
                ? 'image/webp'
                : 'image/jpeg';
    final base64String = base64Encode(bytes);
    return 'data:$mime;base64,$base64String';
  }

  /// Resmi önce Firebase Storage REST'e yüklemeyi dener; başarısız olursa optimize Base64 Data URI olarak döner.
  static Future<String?> processAndUploadImage(File file) async {
    try {
      // Güvenlik: Kapsamlı dosya doğrulama (uzantı, MIME, magic bytes, boyut)
      final validationError = await FileSecurity.validateFileUpload(file);
      if (validationError != null) {
        throw Exception(validationError);
      }

      // Watermarking: Eğer ayarları açıksa filigran gömülür
      File fileToUpload = file;
      if (AppDataService.instance.watermarkingEnabled) {
        final watermarkUid = _resolveAuthenticatedUid();
        if (watermarkUid != null && watermarkUid.isNotEmpty) {
          final watermarkData =
              '$watermarkUid|${DateTime.now().millisecondsSinceEpoch}';
          final watermarkedFile = await WatermarkService.instance
              .embedWatermark(file, watermarkData);
          if (watermarkedFile != null) {
            fileToUpload = watermarkedFile;
            debugPrint('✅ Watermark embedded before upload');
          } else {
            debugPrint('⚠️ Watermark embedding failed, uploading original');
          }
        }
      }

      final bytes = await fileToUpload.readAsBytes();
      if (ExplicitContentGuard.textIsExplicit(file.path)) {
        _reportBlockedMedia(
          'Müstehcen / Şiddet Dosya Adı',
          'Yasaklı dosya adı tespit edildi.',
          file.path,
        );
        throw const ExplicitContentException();
      }
      final scan = await compute(explicitImageAnalyze, bytes);
      if (scan.blocked) {
        _reportBlockedMedia(scan.category, scan.reason, file.path);
        throw ExplicitContentException(scan.reason, scan.category);
      }
      final aiScan = await _scanWithBackendAi(bytes);
      if (aiScan != null && aiScan.blocked) {
        _reportBlockedMedia(aiScan.category, aiScan.reason, file.path);
        throw ExplicitContentException(aiScan.reason, aiScan.category);
      }

      final fileName =
          'media_${DateTime.now().millisecondsSinceEpoch}_${fileToUpload.path.split('/').last.split('\\').last}';

      // 1. Firebase Storage REST upload dene
      try {
        // MIME type'ı magic bytes ile tespit edilenden al
        final detectedMime = FileSecurity.detectImageMime(bytes);
        final contentType = detectedMime ??
            lookupMimeType(fileToUpload.path) ??
            'application/octet-stream';

        final uid = _resolveAuthenticatedUid();
        final safeFileName =
            fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final objectPath = buildUploadObjectPath(uid, safeFileName);
        final encodedObjectPath = Uri.encodeComponent(objectPath);

        final idToken = await AuthTokenManager.instance.getValidIdToken();
        final headers = <String, String>{
          'Content-Type': contentType,
          if (idToken != null && idToken.isNotEmpty)
            'Authorization': 'Bearer $idToken',
        };

        final uri = Uri.parse(
          'https://firebasestorage.googleapis.com/v0/b/$_storageBucket/o?uploadType=media&name=$encodedObjectPath',
        );

        final response = await SecureHttp.client
            .post(
              uri,
              headers: headers,
              body: bytes,
            )
            .timeout(const Duration(seconds: 15));

        if (response.statusCode == 200 || response.statusCode == 201) {
          final data = jsonDecode(response.body);
          final publicUrl = buildDownloadUrl(
            encodedObjectPath,
            data is Map ? data['downloadTokens'] : null,
          );

          // Watermarked geçici dosyayı temizle
          if (fileToUpload != file) {
            try {
              await fileToUpload.delete();
            } catch (_) {}
          }

          return publicUrl;
        }
      } catch (uploadErr) {
        debugPrint(
            'Firebase Storage upload yapılamadı, boyut uygunsa Base64 fallback deneniyor: $uploadErr');
      }

      // 1b. Opsiyonel ücretsiz Cloudinary yükleme (Blaze gerektirmez)
      if (_cloudinaryCloud.isNotEmpty && _cloudinaryPreset.isNotEmpty) {
        try {
          final cloudUri = Uri.parse(
            'https://api.cloudinary.com/v1_1/$_cloudinaryCloud/image/upload',
          );
          final b64 = base64Encode(bytes);
          final detected = FileSecurity.detectImageMime(bytes) ?? 'image/jpeg';
          final cloudRes = await SecureHttp.client
              .post(
                cloudUri,
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'file': 'data:$detected;base64,$b64',
                  'upload_preset': _cloudinaryPreset,
                }),
              )
              .timeout(const Duration(seconds: 15));
          if (cloudRes.statusCode == 200) {
            final cloudData = jsonDecode(cloudRes.body);
            final secureUrl = cloudData['secure_url'] as String?;
            if (secureUrl != null && secureUrl.isNotEmpty) {
              if (fileToUpload != file) {
                try {
                  await fileToUpload.delete();
                } catch (_) {}
              }
              return secureUrl;
            }
          }
        } catch (cloudErr) {
          debugPrint('Cloudinary yükleme hatası: $cloudErr');
        }
      }

      // 2. Fallback: Akıllı sıkıştırma + Base64 Data URI (Blaze/Storage kapalıyken bile
      // yüksek çözünürlüklü 8 MB fotoğrafları arka plan Isolate'te ~120-250 KB'a indirir)
      Uint8List finalBytes = bytes;
      String finalMime =
          FileSecurity.detectImageMime(bytes) ?? 'image/jpeg';
      if (finalBytes.length > _maxBase64FallbackBytes) {
        final compressed = await compute(_compressForInlineInIsolate, finalBytes);
        if (compressed != null && compressed.length <= _maxBase64FallbackBytes) {
          finalBytes = compressed;
          finalMime = 'image/jpeg';
        } else {
          debugPrint(
              '⚠️ Görsel sıkıştırıldıktan sonra bile sınırın üzerinde (${compressed?.length ?? finalBytes.length} byte)');
          if (fileToUpload != file) {
            try {
              await fileToUpload.delete();
            } catch (_) {}
          }
          return null;
        }
      }

      final result = 'data:$finalMime;base64,${base64Encode(finalBytes)}';

      // Watermarked geçici dosyayı temizle
      if (fileToUpload != file) {
        try {
          await fileToUpload.delete();
        } catch (_) {}
      }

      return result;
    } on ExplicitContentException {
      rethrow;
    } catch (e) {
      debugPrint('MediaService.processAndUploadImage hatası: $e');
      return null;
    }
  }

  /// Videoyu doğrular ve önce Firebase Storage / Cloudinary'ye yükler;
  /// bulut kapalıysa kısa klipler için (<= 650 KB) satır içi veri URI döner.
  static Future<String?> processAndUploadVideo(File file) async {
    try {
      final err = await FileSecurity.validateFileUpload(file);
      if (err != null) {
        throw Exception(err);
      }

      final bytes = await file.readAsBytes();
      if (ExplicitContentGuard.textIsExplicit(file.path)) {
        _reportBlockedMedia(
          'Müstehcen / Şiddet Video',
          'Yasaklı video dosya adı tespit edildi.',
          file.path,
        );
        throw const ExplicitContentException();
      }
      final sample = bytes.length <= 9000000
          ? bytes
          : Uint8List.fromList([
              ...bytes.sublist(0, 8000000),
              ...bytes.sublist(bytes.length - 1000000),
            ]);
      if (await compute(explicitVideoFrameScan, sample)) {
        _reportBlockedMedia(
          'Müstehcen / Kanlı Video Karesi',
          'Video içinde uygunsuz veya şiddet içeren kare tespit edildi.',
          file.path,
        );
        throw const ExplicitContentException(
          'Ghost Guard uygunsuz/şiddet içeren videoyu engelledi.',
        );
      }
      final ext = FileSecurity.extensionOf(file.path);
      final contentType = lookupMimeType(file.path) ?? 'video/mp4';

      // 1. Firebase Storage REST dene
      try {
        final uid = _resolveAuthenticatedUid();
        final safeName =
            'video_${DateTime.now().millisecondsSinceEpoch}.$ext'
                .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final objectPath = buildUploadObjectPath(uid, safeName);
        final encodedPath = Uri.encodeComponent(objectPath);
        final idToken = await AuthTokenManager.instance.getValidIdToken();
        final uri = Uri.parse(
          'https://firebasestorage.googleapis.com/v0/b/$_storageBucket/o?uploadType=media&name=$encodedPath',
        );
        final res = await SecureHttp.client
            .post(
              uri,
              headers: {
                'Content-Type': contentType,
                if (idToken != null && idToken.isNotEmpty)
                  'Authorization': 'Bearer $idToken',
              },
              body: bytes,
            )
            .timeout(const Duration(seconds: 30));
        if (res.statusCode == 200 || res.statusCode == 201) {
          final data = jsonDecode(res.body);
          return buildDownloadUrl(
            encodedPath,
            data is Map ? data['downloadTokens'] : null,
          );
        }
      } catch (_) {}

      // 2. Ücretsiz Cloudinary video upload (yapılandırılmışsa)
      if (_cloudinaryCloud.isNotEmpty && _cloudinaryPreset.isNotEmpty) {
        try {
          final cloudUri = Uri.parse(
            'https://api.cloudinary.com/v1_1/$_cloudinaryCloud/video/upload',
          );
          final b64 = base64Encode(bytes);
          final cloudRes = await SecureHttp.client
              .post(
                cloudUri,
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'file': 'data:$contentType;base64,$b64',
                  'upload_preset': _cloudinaryPreset,
                }),
              )
              .timeout(const Duration(seconds: 40));
          if (cloudRes.statusCode == 200) {
            final data = jsonDecode(cloudRes.body);
            final url = data['secure_url'] as String?;
            if (url != null && url.isNotEmpty) return url;
          }
        } catch (_) {}
      }

      // 3. Kısa klip fallback (<= 650 KB)
      if (bytes.length <= 650 * 1024) {
        return 'data:$contentType;base64,${base64Encode(bytes)}';
      }
      return null;
    } on ExplicitContentException {
      rethrow;
    } catch (e) {
      debugPrint('MediaService.processAndUploadVideo hatası: $e');
      return null;
    }
  }

  /// `data:audio/...;base64,...` yükünü Storage'a koyar. Kısa kayıtlar olduğu gibi kalır.
  static Future<String> uploadAudioDataUri(String dataUri) async {
    if (!dataUri.startsWith('data:audio/') || dataUri.length < 80000) {
      return dataUri;
    }
    final comma = dataUri.indexOf(',');
    if (comma < 0) return dataUri;
    final header = dataUri.substring(0, comma);
    final contentType = header.substring('data:'.length).split(';').first;
    List<int> bytes;
    try {
      bytes = base64Decode(dataUri.substring(comma + 1));
    } catch (_) {
      return dataUri;
    }
    final ext = contentType.contains('wav')
        ? 'wav'
        : contentType.contains('mpeg')
            ? 'mp3'
            : 'm4a';
    final url = await _postStorageBytes(
      bytes,
      'voice_${DateTime.now().millisecondsSinceEpoch}.$ext',
      contentType.isEmpty ? 'audio/mp4' : contentType,
    );
    return (url == null || url.isEmpty) ? dataUri : url;
  }

  static Future<String?> _postStorageBytes(
    List<int> bytes,
    String fileName,
    String contentType,
  ) async {
    try {
      final uid = _resolveAuthenticatedUid();
      final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final objectPath = buildUploadObjectPath(uid, safeName);
      final encodedPath = Uri.encodeComponent(objectPath);
      final idToken = await AuthTokenManager.instance.getValidIdToken();
      final uri = Uri.parse(
        'https://firebasestorage.googleapis.com/v0/b/$_storageBucket/o?uploadType=media&name=$encodedPath',
      );
      final res = await SecureHttp.client
          .post(
            uri,
            headers: {
              'Content-Type': contentType,
              if (idToken != null && idToken.isNotEmpty)
                'Authorization': 'Bearer $idToken',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 || res.statusCode == 201) {
        final data = jsonDecode(res.body);
        return buildDownloadUrl(
          encodedPath,
          data is Map ? data['downloadTokens'] : null,
        );
      }
    } catch (e) {
      debugPrint('MediaService._postStorageBytes: $e');
    }
    return null;
  }

  /// PDF, ofis ve arşiv dosyasını Storage'a koyar. Satır içi kopya tutulmaz.
  static Future<String?> processAndUploadDocument(File file) async {
    try {
      final err = await FileSecurity.validateFileUpload(file);
      if (err != null) throw Exception(err);
      if (ExplicitContentGuard.textIsExplicit(file.path)) {
        _reportBlockedMedia(
          'Müstehcen / Şiddet Dosya',
          'Yasaklı dosya adı tespit edildi.',
          file.path,
        );
        throw const ExplicitContentException();
      }
      final bytes = await file.readAsBytes();
      if (FileSecurity.detectImageMime(bytes) != null) {
        final scan = await compute(explicitImageAnalyze, bytes);
        if (scan.blocked) {
          _reportBlockedMedia(scan.category, scan.reason, file.path);
          throw ExplicitContentException(scan.reason, scan.category);
        }
      }
      final contentType = lookupMimeType(file.path) ?? 'application/octet-stream';
      final uid = _resolveAuthenticatedUid();
      final base = file.path.split(RegExp(r'[\\/]')).last;
      final safeName =
          '${DateTime.now().millisecondsSinceEpoch}_$base'.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final objectPath = buildUploadObjectPath(uid, safeName);
      final encodedPath = Uri.encodeComponent(objectPath);
      final idToken = await AuthTokenManager.instance.getValidIdToken();
      final uri = Uri.parse(
        'https://firebasestorage.googleapis.com/v0/b/$_storageBucket/o?uploadType=media&name=$encodedPath',
      );
      final res = await SecureHttp.client
          .post(
            uri,
            headers: {
              'Content-Type': contentType,
              if (idToken != null && idToken.isNotEmpty) 'Authorization': 'Bearer $idToken',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 || res.statusCode == 201) {
        final data = jsonDecode(res.body);
        return buildDownloadUrl(
          encodedPath,
          data is Map ? data['downloadTokens'] : null,
        );
      }
      debugPrint('Doküman yüklenemedi: ${res.statusCode}');
      return null;
    } on ExplicitContentException {
      rethrow;
    } catch (e) {
      debugPrint('MediaService.processAndUploadDocument hatası: $e');
      return null;
    }
  }
}

/// Arka plan Isolate'inde görseli 1280px tavanına ve JPEG %74 kalitesine sıkıştırır.
Uint8List? _compressForInlineInIsolate(Uint8List input) {
  try {
    final decoded = img.decodeImage(input);
    if (decoded == null) return null;
    img.Image resized = decoded;
    const maxDim = 1280;
    if (decoded.width > maxDim || decoded.height > maxDim) {
      resized = decoded.width >= decoded.height
          ? img.copyResize(decoded, width: maxDim)
          : img.copyResize(decoded, height: maxDim);
    }
    var encoded = Uint8List.fromList(img.encodeJpg(resized, quality: 74));
    if (encoded.length > 340 * 1024) {
      final smaller = resized.width >= resized.height
          ? img.copyResize(resized, width: 900)
          : img.copyResize(resized, height: 900);
      encoded = Uint8List.fromList(img.encodeJpg(smaller, quality: 65));
    }
    return encoded;
  } catch (_) {
    return null;
  }
}
