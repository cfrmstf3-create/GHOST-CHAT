import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../security/input_sanitizer.dart';
import '../security/pinned_http_client.dart';

class AppUpdateInfo {
  final String version;
  final int build;
  final String downloadUrl;
  final String notes;

  const AppUpdateInfo({
    required this.version,
    required this.build,
    required this.downloadUrl,
    required this.notes,
  });
}

/// Uygulama açılışında yeni sürüm olup olmadığını arka planda denetler.
class UpdateCheckService {
  UpdateCheckService._();
  static final UpdateCheckService instance = UpdateCheckService._();

  static const String _manifestUrl =
      'https://ghost-chat-ae9f9.web.app/version.json';
  static const String _defaultDownloadUrl =
      'https://ghost-chat-ae9f9.web.app/#download';
  static const Set<String> _trustedDownloadHosts = {
    'ghost-chat-ae9f9.web.app',
    'github.com',
  };

  bool _checked = false;
  http.Client? _clientOverride;
  int? _currentBuildOverride;

  @visibleForTesting
  void resetForTesting({
    http.Client? clientOverride,
    int? currentBuildOverride,
  }) {
    _checked = false;
    _clientOverride = clientOverride;
    _currentBuildOverride = currentBuildOverride;
  }

  /// İndirme bağlantısının yalnızca `https://` ve güvenilir alan adları
  /// (`ghost-chat-ae9f9.web.app` veya `github.com`) üzerinde olduğunu doğrular.
  @visibleForTesting
  static String? validateDownloadUrl(String? rawUrl) {
    final uri = InputSanitizer.safeLink(rawUrl);
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != 'https') return null;
    if (uri.userInfo.isNotEmpty) return null;
    final host = uri.host.toLowerCase();
    final isTrusted = _trustedDownloadHosts.contains(host) ||
        host.endsWith('.github.com');
    if (!isTrusted) return null;
    return uri.toString();
  }

  Future<AppUpdateInfo?> checkForUpdate() async {
    if (_checked || kIsWeb) return null;
    _checked = true;
    try {
      final currentBuild = _currentBuildOverride ??
          (int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0);

      final client = _clientOverride ?? SecureHttp.client;
      final response = await client
          .get(Uri.parse(_manifestUrl))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) return null;

      final remoteBuild = (data['build'] as num?)?.toInt() ?? 0;
      final remoteVersion = '${data['version'] ?? ''}'.trim();
      final rawDownloadUrl = data['downloadUrl'] == null
          ? _defaultDownloadUrl
          : '${data['downloadUrl']}'.trim();
      final validatedDownloadUrl = validateDownloadUrl(rawDownloadUrl);
      if (validatedDownloadUrl == null) return null;

      final notes = '${data['notes'] ?? ''}'.trim();

      if (remoteBuild > currentBuild && remoteVersion.isNotEmpty) {
        return AppUpdateInfo(
          version: remoteVersion,
          build: remoteBuild,
          downloadUrl: validatedDownloadUrl,
          notes: notes,
        );
      }
    } catch (_) {
      // Çevrimdışı veya ağ hatasında sessizce geç.
    }
    return null;
  }
}
