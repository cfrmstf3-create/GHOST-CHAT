import 'device_info_model.dart';

/// Session document model stored in Firestore users/{uid}/sessions/{sessionId}
class SessionModel {
  final String sessionId;
  final String deviceType; // 'android', 'ios', 'linux', 'windows', 'web'
  final String deviceName;
  final String appVersion;
  final String? ipAddress;
  final String? location;
  final DateTime createdAt;
  final DateTime lastActive;
  final String refreshTokenHash;

  const SessionModel({
    required this.sessionId,
    required this.deviceType,
    required this.deviceName,
    required this.appVersion,
    this.ipAddress,
    this.location,
    required this.createdAt,
    required this.lastActive,
    required this.refreshTokenHash,
  });

  SessionModel copyWith({
    DateTime? lastActive,
    String? ipAddress,
    String? location,
  }) {
    return SessionModel(
      sessionId: sessionId,
      deviceType: deviceType,
      deviceName: deviceName,
      appVersion: appVersion,
      ipAddress: ipAddress ?? this.ipAddress,
      location: location ?? this.location,
      createdAt: createdAt,
      lastActive: lastActive ?? this.lastActive,
      refreshTokenHash: refreshTokenHash,
    );
  }

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'deviceType': deviceType,
        'deviceName': deviceName,
        'appVersion': appVersion,
        if (ipAddress != null) 'ipAddress': ipAddress,
        if (location != null) 'location': location,
        'createdAt': createdAt.toIso8601String(),
        'lastActive': lastActive.toIso8601String(),
        'refreshTokenHash': refreshTokenHash,
      };

  factory SessionModel.fromJson(Map<String, dynamic> json) => SessionModel(
        sessionId: json['sessionId'] ?? '',
        deviceType: json['deviceType'] ?? 'unknown',
        deviceName: json['deviceName'] ?? 'Unknown Device',
        appVersion: json['appVersion'] ?? '1.0.0',
        ipAddress: json['ipAddress'] as String?,
        location: json['location'] as String?,
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt']) ?? DateTime.now()
            : DateTime.now(),
        lastActive: json['lastActive'] != null
            ? DateTime.tryParse(json['lastActive']) ?? DateTime.now()
            : DateTime.now(),
        refreshTokenHash: json['refreshTokenHash'] ?? '',
      );

  DeviceInfoModel toDeviceInfo() => DeviceInfoModel(
        deviceType: deviceType,
        deviceName: deviceName,
        osVersion: '', // Not stored in session
        appVersion: appVersion,
      );
}
