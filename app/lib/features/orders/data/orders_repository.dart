import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../../dashboard/domain/dashboard_models.dart';
import '../domain/order_models.dart';

/// Thin seam over HTTP so the repository (and its cache) can be tested without a network.
abstract class OrdersApi {
  Future<Map<String, dynamic>> getJson(String path, {Map<String, String>? query});
}

class HttpOrdersApi implements OrdersApi {
  HttpOrdersApi(this._dio);
  final Dio _dio;

  @override
  Future<Map<String, dynamic>> getJson(String path, {Map<String, String>? query}) async {
    try {
      final res = await _dio.get<dynamic>(path, queryParameters: query);
      final data = res.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw const ApiError(kind: ApiErrorKind.unknown, code: 'bad_response', message: 'unexpected body');
    } on DioException catch (e) {
      throw ApiError.fromDio(e);
    }
  }
}

class _Entry {
  _Entry(this.at, this.json);
  final DateTime at;
  final Map<String, dynamic> json;
}

/// Read-only access to the dashboard and orders. Responses of list/summary calls are kept in memory
/// for [ttl] (frequent re-opening of a screen does not hit the server); [force] skips the memory
/// cache and asks the server to recompute (it applies its own short cache and refresh cooldown).
/// One instance belongs to one signed-in user: the provider drops it on logout / user change, so no
/// data can survive into another session.
class OrdersRepository {
  OrdersRepository(this._api, {this.ttl = const Duration(seconds: 120), DateTime Function()? now}) : _now = now ?? DateTime.now;

  final OrdersApi _api;
  final Duration ttl;
  final DateTime Function() _now;
  final Map<String, _Entry> _cache = {};

  void clear() => _cache.clear();

  Future<Map<String, dynamic>> _cached(String path, Map<String, String> query, {required bool force}) async {
    final keys = query.keys.toList()..sort();
    final key = '$path?${keys.map((k) => '$k=${query[k]}').join('&')}';
    final hit = _cache[key];
    if (!force && hit != null && _now().difference(hit.at) < ttl) return hit.json;

    final sent = force ? {...query, 'refresh': '1'} : query;
    final json = await _api.getJson(path, query: sent);
    _cache[key] = _Entry(_now(), json);
    return json;
  }

  Future<DashboardSummary> dashboard({bool force = false}) async {
    return DashboardSummary.fromJson(await _cached('/dashboard/summary', const {}, force: force));
  }

  Future<OrdersPage> orders({int page = 1, int perPage = 20, String? status, bool force = false}) async {
    final query = <String, String>{'page': '$page', 'per_page': '$perPage'};
    if (status != null && status.isNotEmpty) query['status'] = status;
    return OrdersPage.fromJson(await _cached('/orders', query, force: force));
  }

  /// Not cached: the detail screen always shows the current state of the order.
  Future<OrderDetail> order(int id) async {
    final json = await _api.getJson('/orders/$id');
    final order = json['order'];
    if (order is! Map) {
      throw const ApiError(kind: ApiErrorKind.unknown, code: 'bad_response', message: 'missing order');
    }
    return OrderDetail.fromJson(Map<String, dynamic>.from(order));
  }
}
