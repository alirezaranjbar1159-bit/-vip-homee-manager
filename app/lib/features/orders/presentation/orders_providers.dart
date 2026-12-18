import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../dashboard/domain/dashboard_models.dart';
import '../data/orders_repository.dart';
import '../domain/order_models.dart';

/// One repository (and one in-memory cache) per signed-in user. The provider watches the user id,
/// so logging out or switching user throws the old cache away.
final ordersRepositoryProvider = Provider<OrdersRepository>((ref) {
  ref.watch(authControllerProvider.select((s) => s is Authenticated ? s.session.user.id : null));
  return OrdersRepository(HttpOrdersApi(ref.watch(authedDioProvider)));
});

final dashboardProvider = FutureProvider.autoDispose<DashboardSummary>((ref) {
  return ref.watch(ordersRepositoryProvider).dashboard();
});

final orderNotesProvider = FutureProvider.autoDispose.family<List<OrderNote>, int>((ref, id) {
  return ref.watch(ordersRepositoryProvider).orderNotes(id);
});

final orderDetailProvider = FutureProvider.autoDispose.family<OrderDetail, int>((ref, id) {
  return ref.watch(ordersRepositoryProvider).order(id);
});

class OrdersListState {
  const OrdersListState({
    this.items = const [],
    this.statuses = const [],
    this.status,
    this.todayOnly = false,
    this.page = 0,
    this.totalPages = 0,
    this.total = 0,
    this.loading = true,
    this.loadingMore = false,
    this.error,
    this.loadMoreError,
  });

  final List<OrderSummary> items;
  final List<StatusCount> statuses;
  final String? status; // null = all statuses
  final bool todayOnly;
  final int page;
  final int totalPages;
  final int total;
  final bool loading; // first page of the current filter
  final bool loadingMore;
  final ApiError? error; // first page failed
  final ApiError? loadMoreError; // a later page failed (the loaded rows stay)

  bool get hasMore => page < totalPages;

  OrdersListState copyWith({
    List<OrderSummary>? items,
    int? page,
    int? totalPages,
    int? total,
    bool? loadingMore,
    ApiError? loadMoreError,
    bool clearLoadMoreError = false,
  }) {
    return OrdersListState(
      items: items ?? this.items,
      statuses: statuses,
      status: status,
      todayOnly: todayOnly,
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      total: total ?? this.total,
      loading: loading,
      loadingMore: loadingMore ?? this.loadingMore,
      error: error,
      loadMoreError: clearLoadMoreError ? null : (loadMoreError ?? this.loadMoreError),
    );
  }
}

/// Key: status; 'today' or 'today:<status>' opens a date-limited list.
final ordersListProvider = NotifierProvider.autoDispose.family<OrdersListController, OrdersListState, String>(OrdersListController.new);

class OrdersListController extends AutoDisposeFamilyNotifier<OrdersListState, String> {
  int _token = 0; // bumped on every new first-page load and on dispose: late answers are dropped
  bool _disposed = false;

  @override
  OrdersListState build(String initialStatus) {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _token++;
    });
    final todayOnly = initialStatus == 'today' || initialStatus.startsWith('today:');
    final rawStatus = initialStatus.startsWith('today:') ? initialStatus.substring(6) : initialStatus;
    final status = rawStatus.isEmpty || rawStatus == 'today' ? null : rawStatus;
    Future.microtask(() => _loadFirst(status: status, today: todayOnly, force: false));
    return OrdersListState(status: status, todayOnly: todayOnly);
  }

  OrdersRepository get _repo => ref.read(ordersRepositoryProvider);

  Future<void> _loadFirst({required String? status, required bool today, required bool force}) async {
    if (_disposed) return;
    final token = ++_token;
    state = OrdersListState(statuses: state.statuses, status: status, todayOnly: today);
    try {
      final page = await _repo.orders(status: status, today: today, force: force);
      if (token != _token) return;
      state = OrdersListState(
        items: page.items,
        statuses: page.statuses,
        status: status,
        todayOnly: today,
        page: page.pagination.page,
        totalPages: page.pagination.totalPages,
        total: page.pagination.total,
        loading: false,
      );
    } on ApiError catch (e) {
      if (token != _token) return;
      state = OrdersListState(statuses: state.statuses, status: status, todayOnly: today, loading: false, error: e);
    }
  }

  Future<void> setStatus(String? status) => _loadFirst(status: status, today: state.todayOnly, force: false);

  /// Pull-to-refresh / retry: bypasses the in-memory cache.
  Future<void> refresh() => _loadFirst(status: state.status, today: state.todayOnly, force: true);

  Future<void> loadMore() async {
    final s = state;
    if (s.loading || s.loadingMore || !s.hasMore) return;
    final token = _token;
    state = s.copyWith(loadingMore: true, clearLoadMoreError: true);
    try {
      final page = await _repo.orders(page: s.page + 1, status: s.status, today: s.todayOnly);
      if (token != _token) return;
      final known = state.items.map((e) => e.id).toSet();
      final fresh = page.items.where((e) => !known.contains(e.id)).toList();
      state = state.copyWith(
        items: [...state.items, ...fresh],
        page: page.pagination.page,
        totalPages: page.pagination.totalPages,
        total: page.pagination.total,
        loadingMore: false,
      );
    } on ApiError catch (e) {
      if (token != _token) return;
      state = state.copyWith(loadingMore: false, loadMoreError: e);
    }
  }
}
