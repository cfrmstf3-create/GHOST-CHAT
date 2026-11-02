/// Device information model for session tracking.
class DeviceInfoModel {
  final String deviceType; // 'android', 'ios', 'linux', 'windows', 'web'
  final String deviceName;
  final String osVersion;
  final String appVersion;

  const DeviceInfoModel({
    required this.deviceType,
    required this.deviceName,
    required this.osVersion,
    required this.appVersion,
  });

  Map<String, dynamic> toJson() => {
        'deviceType': deviceType,
        'deviceName': deviceName,
        'osVersion': osVersion,
        'appVersion': appVersion,
      };

  factory DeviceInfoModel.fromJson(Map<String, dynamic> json) =>
      DeviceInfoModel(
        deviceType: json['deviceType'] ?? 'unknown',
        deviceName: json['deviceName'] ?? 'Unknown Device',
        osVersion: json['osVersion'] ?? 'unknown',
        appVersion: json['appVersion'] ?? '1.0.0',
      );
}
