// Models of GET /orders and GET /orders/{id} (see docs/API.md).
// Parsing is defensive: missing or oddly typed fields become empty values.

String _s(Object? v) => v == null ? '' : v.toString();
int _i(Object? v) => v is num ? v.toInt() : (int.tryParse(_s(v)) ?? 0);
bool _b(Object? v) => v == true;
String _firstNonEmpty(Object? a, Object? b) => _s(a).isNotEmpty ? _s(a) : _s(b);
Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _list(Object? v) => v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

class StatusCount {
  const StatusCount({required this.slug, required this.label, required this.count});
  final String slug;
  final String label;
  final int count;

  factory StatusCount.fromJson(Map<String, dynamic> j) =>
      StatusCount(slug: _s(j['slug']), label: _s(j['label']), count: _i(j['count']));
}

class OrderSummary {
  const OrderSummary({
    required this.id,
    required this.number,
    required this.status,
    required this.statusLabel,
    required this.dateCreated,
    required this.total,
    required this.currency,
    required this.customerName,
    required this.itemsCount,
    required this.paymentMethodTitle,
    this.orderSource = 'registered_account',
  });

  final int id;
  final String number;
  final String status;
  final String statusLabel;
  final String? dateCreated; // ISO 8601 with the store offset
  final String total; // decimal string, never a double
  final String currency;
  final String customerName;
  final int itemsCount;
  final String paymentMethodTitle;
  /// registered_account or guest_email_match (customer-history endpoint only).
  final String orderSource;

  factory OrderSummary.fromJson(Map<String, dynamic> j) => OrderSummary(
        id: _i(j['id']),
        number: _s(j['number']),
        status: _s(j['status']),
        statusLabel: _s(j['status_label']),
        dateCreated: j['date_created'] == null ? null : _s(j['date_created']),
        total: _s(j['total']),
        currency: _s(j['currency']),
        customerName: _s(j['customer_name']),
        itemsCount: _i(j['items_count']),
        paymentMethodTitle: _s(j['payment_method_title']),
        orderSource: _s(j['order_source']).isEmpty ? 'registered_account' : _s(j['order_source']),
      );
}

class Pagination {
  const Pagination({required this.page, required this.perPage, required this.total, required this.totalPages});
  final int page;
  final int perPage;
  final int total;
  final int totalPages;

  bool get hasMore => page < totalPages;

  factory Pagination.fromJson(Map<String, dynamic> j) => Pagination(
        page: _i(j['page']),
        perPage: _i(j['per_page']),
        total: _i(j['total']),
        totalPages: _i(j['total_pages']),
      );
}

class OrdersPage {
  const OrdersPage({required this.items, required this.pagination, required this.statuses, required this.generatedAt});
  final List<OrderSummary> items;
  final Pagination pagination;
  final List<StatusCount> statuses;
  final int generatedAt; // epoch seconds (server clock)

  factory OrdersPage.fromJson(Map<String, dynamic> j) => OrdersPage(
        items: _list(j['items']).map(OrderSummary.fromJson).toList(),
        pagination: Pagination.fromJson(_m(j['pagination'])),
        statuses: _list(j['statuses']).map(StatusCount.fromJson).toList(),
        generatedAt: _i(j['generated_at']),
      );
}

class OrderItem {
  const OrderItem({
    required this.id,
    required this.name,
    required this.sku,
    required this.productId,
    required this.variationId,
    required this.quantity,
    required this.subtotal,
    required this.total,
    required this.discount,
  });

  final int id;
  final String name;
  final String sku;
  final int productId;
  final int variationId;
  final int quantity;
  final String subtotal;
  final String total;
  final String discount;

  bool get hasDiscount => discount.isNotEmpty && discount != '0';

  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
        id: _i(j['id']),
        name: _s(j['name']),
        sku: _s(j['sku']),
        productId: _i(j['product_id']),
        variationId: _i(j['variation_id']),
        quantity: _i(j['quantity']),
        subtotal: _s(j['subtotal']),
        total: _s(j['total']),
        discount: _s(j['discount']),
      );
}

class OrderAddress {
  const OrderAddress({
    required this.firstName,
    required this.lastName,
    required this.company,
    required this.address1,
    required this.address2,
    required this.city,
    required this.stateLabel,
    required this.postcode,
    required this.countryLabel,
    required this.phone,
  });

  final String firstName;
  final String lastName;
  final String company;
  final String address1;
  final String address2;
  final String city;
  final String stateLabel;
  final String postcode;
  final String countryLabel;
  final String phone;

  String get fullName => '$firstName $lastName'.trim();

  bool get isEmpty => fullName.isEmpty && address1.isEmpty && address2.isEmpty && city.isEmpty && postcode.isEmpty;

  /// Address lines in reading order, empty parts removed.
  List<String> get lines {
    final region = [stateLabel, city].where((e) => e.isNotEmpty).join('، ');
    return [region, address1, address2].where((e) => e.isNotEmpty).toList();
  }

  factory OrderAddress.fromJson(Map<String, dynamic> j) => OrderAddress(
        firstName: _s(j['first_name']),
        lastName: _s(j['last_name']),
        company: _s(j['company']),
        address1: _s(j['address_1']),
        address2: _s(j['address_2']),
        city: _s(j['city']),
        stateLabel: _firstNonEmpty(j['state_label'], j['state']),
        postcode: _s(j['postcode']),
        countryLabel: _firstNonEmpty(j['country_label'], j['country']),
        phone: _s(j['phone']),
      );
}

class OrderTotals {
  const OrderTotals({
    required this.subtotal,
    required this.discount,
    required this.shipping,
    required this.tax,
    required this.total,
    required this.refunded,
  });

  final String subtotal;
  final String discount;
  final String shipping;
  final String tax;
  final String total;
  final String refunded;

  static bool isZero(String v) => v.isEmpty || double.tryParse(v) == 0;

  factory OrderTotals.fromJson(Map<String, dynamic> j) => OrderTotals(
        subtotal: _s(j['subtotal']),
        discount: _s(j['discount']),
        shipping: _s(j['shipping']),
        tax: _s(j['tax']),
        total: _s(j['total']),
        refunded: _s(j['refunded']),
      );
}

class OrderDetail {
  const OrderDetail({
    required this.summary,
    required this.isPaid,
    required this.datePaid,
    required this.dateCompleted,
    required this.paymentMethod,
    required this.shippingMethods,
    required this.coupons,
    required this.customerNote,
    required this.contactVisible,
    required this.customerEmail,
    required this.customerPhone,
    required this.billing,
    required this.shipping,
    required this.totals,
    required this.items,
  });

  final OrderSummary summary;
  final bool isPaid;
  final String? datePaid;
  final String? dateCompleted;
  final String paymentMethod;
  final List<String> shippingMethods;
  final List<String> coupons;
  final String customerNote;

  /// False when the server withheld contact data because the user lacks customers.view.
  final bool contactVisible;
  final String customerEmail;
  final String customerPhone;
  final OrderAddress? billing; // null when contact data is withheld
  final OrderAddress shipping;
  final OrderTotals totals;
  final List<OrderItem> items;

  /// Parses the "order" object of GET /orders/{id}.
  factory OrderDetail.fromJson(Map<String, dynamic> j) {
    final customer = _m(j['customer']);
    final billing = j['billing'] is Map ? OrderAddress.fromJson(_m(j['billing'])) : null;
    return OrderDetail(
      summary: OrderSummary.fromJson(j),
      isPaid: _b(j['is_paid']),
      datePaid: j['date_paid'] == null ? null : _s(j['date_paid']),
      dateCompleted: j['date_completed'] == null ? null : _s(j['date_completed']),
      paymentMethod: _s(j['payment_method']),
      shippingMethods: ((j['shipping_methods'] as List?) ?? const []).map(_s).where((e) => e.isNotEmpty).toList(),
      coupons: ((j['coupons'] as List?) ?? const []).map(_s).where((e) => e.isNotEmpty).toList(),
      customerNote: _s(j['customer_note']),
      contactVisible: _b(j['contact_visible']),
      customerEmail: _s(customer['email']),
      customerPhone: _s(customer['phone']),
      billing: billing,
      shipping: OrderAddress.fromJson(_m(j['shipping'])),
      totals: OrderTotals.fromJson(_m(j['totals'])),
      items: _list(j['items']).map(OrderItem.fromJson).toList(),
    );
  }
}


/// A private (staff-only) WooCommerce order note.
class OrderNote {
  const OrderNote({required this.id, required this.content, required this.dateCreated, required this.addedBy});
  final int id;
  final String content;
  final String? dateCreated;
  final String addedBy;

  factory OrderNote.fromJson(Map<String, dynamic> j) => OrderNote(
    id: _i(j['id']), content: _s(j['content']),
    dateCreated: j['date_created'] == null ? null : _s(j['date_created']),
    addedBy: _s(j['added_by']),
  );
}
