class AppUser {
  const AppUser({required this.id, required this.displayName, required this.role, required this.permissions});

  final int id;
  final String displayName;
  final String role; // 'manager' | 'seller'
  final Set<String> permissions;

  bool get isManager => role == 'manager' || role == 'internal_manager';
  bool can(String permission) => permissions.contains(permission);

  String get roleLabel => role == 'manager' ? 'مدیر' : role == 'internal_manager' ? 'مدیر داخلی' : 'فروشنده';

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: (j['id'] as num).toInt(),
        displayName: (j['display_name'] ?? '').toString(),
        role: (j['role'] ?? '').toString(),
        permissions: ((j['permissions'] as List?) ?? const []).map((e) => e.toString()).toSet(),
      );
}

class Session {
  const Session({required this.accessToken, required this.accessExpiresAt, required this.user});

  final String accessToken;
  final DateTime accessExpiresAt;
  final AppUser user;

  /// True when the token is expired or within [margin] of expiring.
  bool isExpiring(DateTime now, {Duration margin = const Duration(seconds: 30)}) =>
      !now.isBefore(accessExpiresAt.subtract(margin));
}
