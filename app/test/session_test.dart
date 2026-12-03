import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/features/auth/domain/session.dart';

void main() {
  final user = AppUser.fromJson({
    'id': 7,
    'display_name': 'Test',
    'role': 'seller',
    'permissions': ['orders.view', 'products.view'],
  });

  test('role and permission helpers', () {
    expect(user.isManager, isFalse);
    expect(user.can('orders.view'), isTrue);
    expect(user.can('reports.view'), isFalse);
  });

  test('isExpiring uses a 30s safety margin', () {
    final now = DateTime(2030, 1, 1, 12);
    final s = Session(accessToken: 't', accessExpiresAt: now.add(const Duration(seconds: 60)), user: user);
    expect(s.isExpiring(now), isFalse);
    expect(s.isExpiring(now.add(const Duration(seconds: 31))), isTrue);
    expect(s.isExpiring(now.add(const Duration(seconds: 61))), isTrue);
  });
}
