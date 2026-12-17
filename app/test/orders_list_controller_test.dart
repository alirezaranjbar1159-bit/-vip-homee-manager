import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/core/network/api_error.dart';
import 'package:vip_homee_manager/features/orders/data/orders_repository.dart';
import 'package:vip_homee_manager/features/orders/presentation/orders_providers.dart';

class FakeApi implements OrdersApi {
  FakeApi(this.handler);
  final Future<Map<String, dynamic>> Function(Map<String, String> query) handler;
  final List<Map<String, String>> queries = [];

  @override
  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) async => {'ok': true};

  @override
  Future<Map<String, dynamic>> getJson(String path, {Map<String, String>? query}) {
    final q = query ?? <String, String>{};
    queries.add(q);
    return handler(q);
  }
}

Map<String, dynamic> _page(int page, int totalPages, List<int> ids) => {
      'generated_at': 1,
      'items': [
        for (final id in ids) {'id': id, 'number': '$id', 'status': 'processing', 'total': '1000', 'currency': 'IRT'},
      ],
      'pagination': {'page': page, 'per_page': 20, 'total': 40, 'total_pages': totalPages},
      'statuses': [
        {'slug': 'processing', 'label': 'Processing', 'count': 5},
        {'slug': 'completed', 'label': 'Completed', 'count': 35},
      ],
    };

const _boom = ApiError(kind: ApiErrorKind.server, code: 'vipb_server_error', message: 'x', statusCode: 500);

/// Lets queued microtasks / zero-delay futures run (the controller starts loading from a microtask).
Future<void> pump() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ProviderContainer _container(FakeApi api) {
  final c = ProviderContainer(overrides: [
    ordersRepositoryProvider.overrideWithValue(OrdersRepository(api)),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('loads the first page automatically', () async {
    final api = FakeApi((q) async => _page(1, 2, [3, 2, 1]));
    final c = _container(api);
    c.listen(ordersListProvider(''), (_, __) {}); // autoDispose provider: keep it alive

    expect(c.read(ordersListProvider('')).loading, isTrue);
    await pump();

    final s = c.read(ordersListProvider(''));
    expect(s.loading, isFalse);
    expect(s.error, isNull);
    expect(s.items.map((e) => e.id), [3, 2, 1]);
    expect(s.statuses.length, 2);
    expect(s.hasMore, isTrue);
    expect(api.queries.single.containsKey('status'), isFalse);
  });

  test('loadMore appends the next page, drops duplicates and stops at the last page', () async {
    final api = FakeApi((q) async => q['page'] == '2' ? _page(2, 2, [1, 0]) : _page(1, 2, [3, 2, 1]));
    final c = _container(api);
    c.listen(ordersListProvider(''), (_, __) {});
    await pump();

    await c.read(ordersListProvider('').notifier).loadMore();
    final s = c.read(ordersListProvider(''));
    expect(s.items.map((e) => e.id), [3, 2, 1, 0], reason: 'order 1 came on both pages but is listed once');
    expect(s.hasMore, isFalse);

    final before = api.queries.length;
    await c.read(ordersListProvider('').notifier).loadMore();
    expect(api.queries.length, before, reason: 'no request after the last page');
  });

  test('opening with a status sends it to the server', () async {
    final api = FakeApi((q) async => _page(1, 1, [9]));
    final c = _container(api);
    c.listen(ordersListProvider('processing'), (_, __) {});
    await pump();

    expect(api.queries.single['status'], 'processing');
    expect(c.read(ordersListProvider('processing')).status, 'processing');
  });

  test('setStatus reloads from page 1 with the new filter', () async {
    final api = FakeApi((q) async => q['status'] == 'completed' ? _page(1, 1, [50]) : _page(1, 2, [3, 2, 1]));
    final c = _container(api);
    c.listen(ordersListProvider(''), (_, __) {});
    await pump();

    await c.read(ordersListProvider('').notifier).setStatus('completed');
    final s = c.read(ordersListProvider(''));
    expect(s.status, 'completed');
    expect(s.items.map((e) => e.id), [50]);
    expect(api.queries.last['status'], 'completed');
    expect(api.queries.last['page'], '1');
  });

  test('first-page failure shows an error with no rows; refresh recovers', () async {
    var fail = true;
    final api = FakeApi((q) async {
      if (fail) throw _boom;
      return _page(1, 1, [7]);
    });
    final c = _container(api);
    c.listen(ordersListProvider(''), (_, __) {});
    await pump();

    var s = c.read(ordersListProvider(''));
    expect(s.loading, isFalse);
    expect(s.error, isNotNull);
    expect(s.items, isEmpty);

    fail = false;
    await c.read(ordersListProvider('').notifier).refresh();
    s = c.read(ordersListProvider(''));
    expect(s.error, isNull);
    expect(s.items.map((e) => e.id), [7]);
    expect(api.queries.last['refresh'], '1', reason: 'pull-to-refresh bypasses the caches');
  });

  test('a failing next page keeps the rows already loaded and can be retried', () async {
    var failPage2 = true;
    final api = FakeApi((q) async {
      if (q['page'] == '2') {
        if (failPage2) throw _boom;
        return _page(2, 2, [0]);
      }
      return _page(1, 2, [3, 2, 1]);
    });
    final c = _container(api);
    c.listen(ordersListProvider(''), (_, __) {});
    await pump();

    await c.read(ordersListProvider('').notifier).loadMore();
    var s = c.read(ordersListProvider(''));
    expect(s.items.length, 3, reason: 'loaded rows stay');
    expect(s.loadMoreError, isNotNull);
    expect(s.loadingMore, isFalse);

    failPage2 = false;
    await c.read(ordersListProvider('').notifier).loadMore();
    s = c.read(ordersListProvider(''));
    expect(s.items.length, 4);
    expect(s.loadMoreError, isNull);
  });

  test('a late answer for an old filter is dropped (no flicker back to old data)', () async {
    final slow = Completer<Map<String, dynamic>>();
    final api = FakeApi((q) {
      if (q['status'] == 'completed') return Future.value(_page(1, 1, [50]));
      return slow.future; // the unfiltered request is still running
    });
    final c = _container(api);
    c.listen(ordersListProvider(''), (_, __) {});
    await pump();

    await c.read(ordersListProvider('').notifier).setStatus('completed');
    expect(c.read(ordersListProvider('')).items.map((e) => e.id), [50]);

    slow.complete(_page(1, 2, [3, 2, 1])); // arrives late
    await pump();

    final s = c.read(ordersListProvider(''));
    expect(s.status, 'completed');
    expect(s.items.map((e) => e.id), [50]);
  });
}
