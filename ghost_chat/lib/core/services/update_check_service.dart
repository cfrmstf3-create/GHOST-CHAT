import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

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

  bool _checked = false;

  Future<AppUpdateInfo?> checkForUpdate() async {
    if (_checked || kIsWeb) return null;
    _checked = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final currentBuild = int.tryParse(info.buildNumber) ?? 0;

      final response = await http
          .get(Uri.parse(_manifestUrl))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) return null;

      final remoteBuild = (data['build'] as num?)?.toInt() ?? 0;
      final remoteVersion = '${data['version'] ?? ''}'.trim();
      final downloadUrl =
          '${data['downloadUrl'] ?? 'https://ghost-chat-ae9f9.web.app/#download'}'
              .trim();
      final notes = '${data['notes'] ?? ''}'.trim();

      if (remoteBuild > currentBuild && remoteVersion.isNotEmpty) {
        return AppUpdateInfo(
          version: remoteVersion,
          build: remoteBuild,
          downloadUrl: downloadUrl,
          notes: notes,
        );
      }
    } catch (_) {
      // Çevrimdışı veya ağ hatasında sessizce geç.
    }
    return null;
  }
}
