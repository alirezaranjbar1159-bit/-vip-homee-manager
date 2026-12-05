import '../../orders/domain/order_models.dart';

/// Model of GET /dashboard/summary. The SERVER decides what a user may see: a block the user has no
/// permission for is simply absent (null here) and the app shows nothing for it.

String _s(Object? v) => v == null ? '' : v.toString();
int _i(Object? v) => v is num ? v.toInt() : (int.tryParse(_s(v)) ?? 0);
bool _b(Object? v) => v == true;
Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _list(Object? v) => v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

class SalesWindow {
  const SalesWindow({required this.orders, required this.gross, required this.refunded, required this.net});
  final int orders;
  final String gross;
  final String refunded;
  final String net;

  factory SalesWindow.fromJson(Map<String, dynamic> j) =>
      SalesWindow(orders: _i(j['orders']), gross: _s(j['gross']), refunded: _s(j['refunded']), net: _s(j['net']));
}

class DailySales {
  const DailySales({required this.date, required this.orders, required this.net});
  final String date; // YYYY-MM-DD, store calendar
  final int orders;
  final String net;

  factory DailySales.fromJson(Map<String, dynamic> j) => DailySales(date: _s(j['date']), orders: _i(j['orders']), net: _s(j['net']));
}

class SalesSummary {
  const SalesSummary({
    required this.today,
    required this.last7Days,
    required this.last30Days,
    required this.daily,
    required this.truncated,
  });
  final SalesWindow today;
  final SalesWindow last7Days;
  final SalesWindow last30Days;
  final List<DailySales> daily;

  /// True when the server stopped counting at its safety cap: totals are then a lower bound.
  final bool truncated;

  factory SalesSummary.fromJson(Map<String, dynamic> j) => SalesSummary(
        today: SalesWindow.fromJson(_m(j['today'])),
        last7Days: SalesWindow.fromJson(_m(j['last_7_days'])),
        last30Days: SalesWindow.fromJson(_m(j['last_30_days'])),
        daily: _list(j['daily']).map(DailySales.fromJson).toList(),
        truncated: _b(j['truncated']),
      );
}

class DashboardSummary {
  const DashboardSummary({
    required this.generatedAt,
    required this.currency,
    required this.statuses,
    required this.newToday,
    required this.recentOrders,
    required this.sales,
    required this.customersRegistered,
  });

  final int generatedAt; // epoch seconds (server clock)
  final String currency;

  /// null = the user has no orders.view permission.
  final List<StatusCount>? statuses;
  final int? newToday;
  final List<OrderSummary> recentOrders;

  /// null = the user has no dashboard.financials permission.
  final SalesSummary? sales;

  /// null = the user has no customers.view permission.
  final int? customersRegistered;

  bool get hasOrders => newToday != null;

  int countFor(String slug) {
    for (final s in statuses ?? const <StatusCount>[]) {
      if (s.slug == slug) return s.count;
    }
    return 0;
  }

  factory DashboardSummary.fromJson(Map<String, dynamic> j) {
    final orders = j['orders'] is Map ? _m(j['orders']) : null;
    return DashboardSummary(
      generatedAt: _i(j['generated_at']),
      currency: _s(j['currency']),
      statuses: orders == null ? null : _list(orders['statuses']).map(StatusCount.fromJson).toList(),
      newToday: orders == null ? null : _i(orders['new_today']),
      recentOrders: _list(j['recent_orders']).map(OrderSummary.fromJson).toList(),
      sales: j['sales'] is Map ? SalesSummary.fromJson(_m(j['sales'])) : null,
      customersRegistered: j['customers'] is Map ? _i(_m(j['customers'])['registered']) : null,
    );
  }
}
