/// Event types recorded by Mobile/Desktop clients into `ActivityLogs/`.
abstract final class ActivityEventTypes {
  static const String loginSuccess = 'LOGIN_SUCCESS';
  static const String heartbeatActive = 'HEARTBEAT_ACTIVE';
  static const String exportReport = 'EXPORT_REPORT';
  static const String loginBlocked = 'LOGIN_BLOCKED';
  static const String logout = 'LOGOUT';
  static const String profileUpdated = 'PROFILE_UPDATED';
  static const String passwordChanged = 'PASSWORD_CHANGED';
}

/// Lightweight login and active-session metadata log synced via Google Drive.
class UserActivityLog {
  final String id;
  final String userId;
  final String username;
  final String role;
  final String eventType;
  final String deviceId;
  final String deviceName;
  final String platform;
  final DateTime loginAt;
  final DateTime lastActiveAt;
  final String details;

  const UserActivityLog({
    required this.id,
    required this.userId,
    required this.username,
    required this.role,
    required this.eventType,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.loginAt,
    required this.lastActiveAt,
    this.details = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'username': username,
        'role': role,
        'eventType': eventType,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'platform': platform,
        'loginAt': loginAt.toIso8601String(),
        'lastActiveAt': lastActiveAt.toIso8601String(),
        'details': details,
      };

  factory UserActivityLog.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final loginAt = DateTime.tryParse((json['loginAt'] ?? '').toString()) ?? now;
    return UserActivityLog(
      id: (json['id'] ?? '${now.microsecondsSinceEpoch}').toString(),
      userId: (json['userId'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      role: (json['role'] ?? '').toString(),
      eventType: (json['eventType'] ?? ActivityEventTypes.loginSuccess).toString(),
      deviceId: (json['deviceId'] ?? '').toString(),
      deviceName: (json['deviceName'] ?? '').toString(),
      platform: (json['platform'] ?? '').toString(),
      loginAt: loginAt,
      lastActiveAt: DateTime.tryParse((json['lastActiveAt'] ?? '').toString()) ?? loginAt,
      details: (json['details'] ?? '').toString(),
    );
  }
}

