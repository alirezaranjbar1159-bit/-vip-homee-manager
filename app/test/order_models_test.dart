import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/features/dashboard/domain/dashboard_models.dart';
import 'package:vip_homee_manager/features/orders/domain/order_models.dart';

/// Payloads mirror what the Bridge's OrderPresenter / DashboardData build (docs/API.md).
Map<String, dynamic> _summary({int id = 1234}) => {
      'id': id,
      'number': '$id',
      'status': 'processing',
      'status_label': 'Processing',
      'date_created': '2026-12-05T10:00:00+03:30',
      'total': '150000',
      'currency': 'IRT',
      'customer_name': 'Ali Rezaei',
      'items_count': 2,
      'payment_method_title': 'Pay on delivery',
    };

Map<String, dynamic> _detail({bool contact = true}) => {
      ..._summary(),
      'is_paid': true,
      'date_paid': '2026-12-05T10:05:00+03:30',
      'date_completed': null,
      'payment_method': 'cod',
      'shipping_methods': ['Post Express'],
      'coupons': ['WELCOME'],
      'customer_note': 'Please call first',
      'customer_id': 5,
      'contact_visible': contact,
      'customer': {'name': 'Ali Rezaei', if (contact) 'email': 'ali@example.com', if (contact) 'phone': '09120000000'},
      'shipping': {
        'first_name': 'Ali',
        'last_name': 'Rezaei',
        'company': '',
        'address_1': 'Shipping St',
        'address_2': '',
        'city': 'Karaj',
        'state': 'ALZ',
        'state_label': 'Alborz',
        'postcode': '1234567890',
        'country': 'IR',
        'country_label': 'Iran',
        'phone': '',
      },
      if (contact)
        'billing': {'first_name': 'Ali', 'last_name': 'Rezaei', 'city': 'Tehran', 'state': 'THR', 'country': 'IR'},
      'totals': {'subtotal': '160000', 'discount': '10000', 'shipping': '0', 'tax': '0', 'total': '150000', 'refunded': '0'},
      'items': [
        {
          'id': 7,
          'name': 'Tea',
          'sku': 'SKU-1',
          'product_id': 11,
          'variation_id': 0,
          'quantity': 2,
          'subtotal': '1000',
          'total': '800',
          'discount': '200',
        },
      ],
    };

void main() {
  group('orders', () {
    test('list page parses items, pagination and status counts; money stays a string', () {
      final page = OrdersPage.fromJson({
        'generated_at': 1780000000,
        'items': [_summary(), _summary(id: 1233)],
        'pagination': {'page': 1, 'per_page': 20, 'total': 41, 'total_pages': 3},
        'statuses': [
          {'slug': 'processing', 'label': 'Processing', 'count': 5},
          {'slug': 'completed', 'label': 'Completed', 'count': 36},
        ],
      });
      expect(page.items.length, 2);
      expect(page.items.first.total, '150000');
      expect(page.items.first.customerName, 'Ali Rezaei');
      expect(page.pagination.hasMore, isTrue);
      expect(page.pagination.totalPages, 3);
      expect(page.statuses.map((s) => s.slug), ['processing', 'completed']);
      expect(page.generatedAt, 1780000000);
    });

    test('detail parses items, totals, addresses and customer contact', () {
      final d = OrderDetail.fromJson(_detail());
      expect(d.summary.number, '1234');
      expect(d.isPaid, isTrue);
      expect(d.dateCompleted, isNull);
      expect(d.items.single.quantity, 2);
      expect(d.items.single.hasDiscount, isTrue);
      expect(d.items.single.discount, '200');
      expect(d.totals.total, '150000');
      expect(OrderTotals.isZero(d.totals.shipping), isTrue);
      expect(OrderTotals.isZero(d.totals.discount), isFalse);
      expect(d.shipping.stateLabel, 'Alborz');
      expect(d.shipping.lines, ['Alborz، Karaj', 'Shipping St']);
      expect(d.contactVisible, isTrue);
      expect(d.customerEmail, 'ali@example.com');
      expect(d.billing, isNotNull);
      expect(d.coupons, ['WELCOME']);
      expect(d.shippingMethods, ['Post Express']);
    });

    test('detail without customers.view: no contact data and no billing block', () {
      final d = OrderDetail.fromJson(_detail(contact: false));
      expect(d.contactVisible, isFalse);
      expect(d.customerEmail, '');
      expect(d.customerPhone, '');
      expect(d.billing, isNull);
      expect(d.summary.customerName, 'Ali Rezaei');
      expect(d.shipping.city, 'Karaj');
    });

    test('parsing is defensive: missing or oddly typed fields never throw', () {
      final s = OrderSummary.fromJson({'id': '42', 'items_count': '3', 'total': 1000});
      expect(s.id, 42);
      expect(s.itemsCount, 3);
      expect(s.total, '1000');
      expect(s.dateCreated, isNull);
      expect(s.customerName, '');

      final d = OrderDetail.fromJson({'id': 1});
      expect(d.items, isEmpty);
      expect(d.shipping.isEmpty, isTrue);
      expect(d.billing, isNull);
      expect(OrdersPage.fromJson({}).items, isEmpty);
    });

    test('state label falls back to the code when the server sends no label', () {
      final a = OrderAddress.fromJson({'state': 'THR', 'country': 'IR'});
      expect(a.stateLabel, 'THR');
      expect(a.countryLabel, 'IR');
    });
  });

  group('dashboard', () {
    test('manager payload: orders, sales and customers are present', () {
      final d = DashboardSummary.fromJson({
        'generated_at': 1780000000,
        'currency': 'IRT',
        'orders': {
          'statuses': [
            {'slug': 'pending', 'label': 'Pending', 'count': 2},
            {'slug': 'processing', 'label': 'Processing', 'count': 4},
          ],
          'new_today': 3,
        },
        'recent_orders': [_summary()],
        'sales': {
          'decimals': 0,
          'paid_statuses': ['processing', 'completed'],
          'today': {'orders': 2, 'gross': '150000', 'refunded': '20000', 'net': '130000'},
          'last_7_days': {'orders': 3, 'gross': '180000', 'refunded': '20000', 'net': '160000'},
          'last_30_days': {'orders': 4, 'gross': '250000', 'refunded': '20000', 'net': '230000'},
          'daily': [
            {'date': '2026-12-04', 'orders': 0, 'net': '0'},
            {'date': '2026-12-05', 'orders': 2, 'net': '130000'},
          ],
          'truncated': false,
        },
        'customers': {'registered': 12},
      });
      expect(d.hasOrders, isTrue);
      expect(d.newToday, 3);
      expect(d.countFor('processing'), 4);
      expect(d.countFor('unknown'), 0);
      expect(d.recentOrders.single.id, 1234);
      expect(d.sales!.today.net, '130000');
      expect(d.sales!.daily.last.date, '2026-12-05');
      expect(d.sales!.truncated, isFalse);
      expect(d.customersRegistered, 12);
    });

    test('seller payload: the sales block is absent -> null (the app shows nothing for it)', () {
      final d = DashboardSummary.fromJson({
        'generated_at': 1,
        'currency': 'IRT',
        'orders': {'statuses': [], 'new_today': 0},
        'recent_orders': [],
        'customers': {'registered': 7},
      });
      expect(d.sales, isNull);
      expect(d.hasOrders, isTrue);
      expect(d.newToday, 0);
      expect(d.customersRegistered, 7);
    });

    test('dashboard.view only: orders, sales and customers are all null', () {
      final d = DashboardSummary.fromJson({'generated_at': 1, 'currency': 'IRT'});
      expect(d.hasOrders, isFalse);
      expect(d.statuses, isNull);
      expect(d.newToday, isNull);
      expect(d.sales, isNull);
      expect(d.customersRegistered, isNull);
      expect(d.recentOrders, isEmpty);
    });

    test('truncated flag is carried through', () {
      final d = DashboardSummary.fromJson({
        'generated_at': 1,
        'currency': 'IRT',
        'sales': {'truncated': true},
      });
      expect(d.sales!.truncated, isTrue);
      expect(d.sales!.today.net, '');
    });
  });
}
