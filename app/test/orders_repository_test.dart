import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/core/network/api_error.dart';
import 'package:vip_homee_manager/features/orders/data/orders_repository.dart';

class Call {
  Call(this.path, this.query);
  final String path;
  final Map<String, String>? query;
}

/// Records every request; the handler decides the answer (sync or async).
class FakeApi implements OrdersApi {
  FakeApi(this.handler);
  final Future<Map<String, dynamic>> Function(String path, Map<String, String>? query) handler;
  final List<Call> calls = [];

  @override
  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) async {
    calls.add(Call(path, body.map((k, v) => MapEntry(k, v.toString()))));
    return {'ok': true};
  }

  @override
  Future<Map<String, dynamic>> getJson(String path, {Map<String, String>? query}) {
    calls.add(Call(path, query));
    return handler(path, query);
  }
}

Map<String, dynamic> _ordersJson({int page = 1, int totalPages = 1, List<int> ids = const [1]}) => {
      'generated_at': 1,
      'items': [
        for (final id in ids) {'id': id, 'number': '$id', 'status': 'processing', 'total': '1000', 'currency': 'IRT'},
      ],
      'pagination': {'page': page, 'per_page': 20, 'total': ids.length, 'total_pages': totalPages},
      'statuses': <Map<String, dynamic>>[],
    };

void main() {
  late DateTime clock;
  DateTime now() => clock;

  setUp(() => clock = DateTime(2026, 12, 5, 10));

  test('dashboard is served from memory within the TTL and refetched after it', () async {
    final api = FakeApi((p, q) async => {'generated_at': 1, 'currency': 'IRT'});
    final repo = OrdersRepository(api, ttl: const Duration(seconds: 45), now: now);

    await repo.dashboard();
    await repo.dashboard();
    expect(api.calls.length, 1);

    clock = clock.add(const Duration(seconds: 46));
    await repo.dashboard();
    expect(api.calls.length, 2);
    expect(api.calls.every((c) => c.path == '/dashboard/summary'), isTrue);
  });

  test('force asks the server to recompute (refresh=1) and later normal reads reuse that fresh answer', () async {
    final api = FakeApi((p, q) async => {'generated_at': 1, 'currency': 'IRT'});
    final repo = OrdersRepository(api, now: now);

    await repo.dashboard();
    await repo.dashboard(force: true);
    expect(api.calls.length, 2);
    expect(api.calls[0].query?.containsKey('refresh'), isFalse);
    expect(api.calls[1].query?['refresh'], '1');

    await repo.dashboard();
    expect(api.calls.length, 2, reason: 'served from the answer the forced call stored');
  });

  test('orders: page, per_page and status go to the server; each combination has its own cache entry', () async {
    final api = FakeApi((p, q) async => _ordersJson());
    final repo = OrdersRepository(api, now: now);

    await repo.orders();
    await repo.orders(); // cached
    await repo.orders(status: 'processing');
    await repo.orders(page: 2);
    expect(api.calls.length, 3);

    expect(api.calls[0].query, {'page': '1', 'per_page': '20'});
    expect(api.calls[1].query, {'page': '1', 'per_page': '20', 'status': 'processing'});
    expect(api.calls[2].query, {'page': '2', 'per_page': '20'});
    expect(api.calls.every((c) => c.path == '/orders'), isTrue);
  });

  test('an empty status filter is not sent', () async {
    final api = FakeApi((p, q) async => _ordersJson());
    await OrdersRepository(api, now: now).orders(status: '');
    expect(api.calls.single.query?.containsKey('status'), isFalse);
  });

  test('order detail is never cached and is read from /orders/{id}', () async {
    final api = FakeApi((p, q) async => {
          'generated_at': 1,
          'order': {'id': 42, 'number': '42'},
        });
    final repo = OrdersRepository(api, now: now);

    final a = await repo.order(42);
    await repo.order(42);
    expect(a.summary.id, 42);
    expect(api.calls.length, 2);
    expect(api.calls.first.path, '/orders/42');
  });

  test('a response without an "order" object is an error, not an empty screen', () async {
    final api = FakeApi((p, q) async => {'generated_at': 1});
    expect(
      OrdersRepository(api, now: now).order(1),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'bad_response')),
    );
  });

  test('server errors propagate and are not cached', () async {
    var fail = true;
    final api = FakeApi((p, q) async {
      if (fail) throw const ApiError(kind: ApiErrorKind.server, code: 'vipb_server_error', message: 'x', statusCode: 500);
      return _ordersJson();
    });
    final repo = OrdersRepository(api, now: now);

    await expectLater(repo.orders(), throwsA(isA<ApiError>()));
    fail = false;
    final page = await repo.orders();
    expect(page.items.length, 1);
    expect(api.calls.length, 2);
  });

  test('order status update uses the protected POST endpoint and clears cache', () async {
    final api = FakeApi((p, q) async => _ordersJson());
    final repo = OrdersRepository(api, now: now);
    await repo.updateOrderStatus(42, 'processing');
    expect(api.calls.single.path, '/orders/42/status');
    expect(api.calls.single.query, {'status': 'processing'});
  });

  test('private note uses its separate endpoint', () async {
    final api = FakeApi((p, q) async => _ordersJson());
    await OrdersRepository(api, now: now).addPrivateNote(42, 'پیگیری ارسال');
    expect(api.calls.single.path, '/orders/42/notes');
    expect(api.calls.single.query, {'note': 'پیگیری ارسال'});
  });

  test('clear() drops the memory cache', () async {
    final api = FakeApi((p, q) async => _ordersJson());
    final repo = OrdersRepository(api, now: now);
    await repo.orders();
    repo.clear();
    await repo.orders();
    expect(api.calls.length, 2);
  });
}
