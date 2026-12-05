<?php
// Pure-logic + stubbed tests for the stage 2 read-only features (no WordPress, no WooCommerce):
//   php tests/orders_test.php
// Fake orders stand in for WC_Order, so this proves OUR mapping/validation/permission logic,
// NOT that WooCommerce returns what we expect on a real site.
declare(strict_types=1);

define('ABSPATH', __DIR__ . '/');

$root = __DIR__ . '/../includes/';
require $root . 'Woo/Periods.php';
require $root . 'Woo/Aggregate.php';
require $root . 'Woo/DashboardData.php';
require $root . 'Woo/OrdersQuery.php';
require $root . 'Woo/OrderPresenter.php';
require $root . 'Core/Cache.php';

use VipHomee\Bridge\Core\Cache;
use VipHomee\Bridge\Woo\Aggregate;
use VipHomee\Bridge\Woo\DashboardData;
use VipHomee\Bridge\Woo\OrderPresenter;
use VipHomee\Bridge\Woo\OrdersQuery;
use VipHomee\Bridge\Woo\Periods;

$failures = 0;
function check(string $name, bool $cond): void
{
    global $failures;
    echo ($cond ? 'PASS  ' : 'FAIL  ') . $name . PHP_EOL;
    if (!$cond) {
        $failures++;
    }
}

// ---- WordPress option/transient stubs (for Cache)
$GLOBALS['opts'] = [];
$GLOBALS['transients'] = [];
function get_option($k, $d = false) { return array_key_exists($k, $GLOBALS['opts']) ? $GLOBALS['opts'][$k] : $d; }
function update_option($k, $v, $autoload = null) { $GLOBALS['opts'][$k] = $v; return true; }
function get_transient($k) { return array_key_exists($k, $GLOBALS['transients']) ? $GLOBALS['transients'][$k] : false; }
function set_transient($k, $v, $ttl) { $GLOBALS['transients'][$k] = $v; return true; }

// ---- fakes standing in for WooCommerce objects
class FakeDate
{
    private $ts;
    private $tz;
    public function __construct(string $when, string $tz)
    {
        $this->tz = new DateTimeZone($tz);
        $this->ts = (new DateTimeImmutable($when, $this->tz))->getTimestamp();
    }
    public function getTimestamp(): int { return $this->ts; }
    public function format(string $f): string { return (new DateTimeImmutable('@' . $this->ts))->setTimezone($this->tz)->format($f); }
}

class FakeProduct { public function get_sku() { return 'SKU-1'; } }

class FakeItem
{
    public $name = 'Item';
    public $qty = 1;
    public $subtotal = '1000';
    public $total = '1000';
    public function get_id() { return 7; }
    public function get_name() { return $this->name; }
    public function get_product() { return new FakeProduct(); }
    public function get_product_id() { return 11; }
    public function get_variation_id() { return 0; }
    public function get_quantity() { return $this->qty; }
    public function get_subtotal() { return $this->subtotal; }
    public function get_total() { return $this->total; }
}

class FakeShipping { public function get_name() { return 'Post <i>Express</i>'; } }

class FakeOrder
{
    public $f = [];
    public $items = [];
    public function __construct(array $f = [], array $items = [])
    {
        $this->f = $f + [
            'id' => 1234, 'number' => '1234', 'status' => 'processing', 'total' => '150000', 'refunded' => '0',
            'currency' => 'IRT', 'created' => null, 'bfn' => 'Ali', 'bln' => 'Rezaei', 'sfn' => '', 'sln' => '', 'company' => '',
        ];
        $this->items = $items;
    }
    public function get_id() { return $this->f['id']; }
    public function get_order_number() { return $this->f['number']; }
    public function get_status() { return $this->f['status']; }
    public function get_date_created() { return $this->f['created']; }
    public function get_date_paid() { return null; }
    public function get_date_completed() { return null; }
    public function get_total() { return $this->f['total']; }
    public function get_total_refunded() { return $this->f['refunded']; }
    public function get_currency() { return $this->f['currency']; }
    public function get_item_count() { return count($this->items); }
    public function get_payment_method() { return 'cod'; }
    public function get_payment_method_title() { return 'Pay <b>on</b> delivery'; }
    public function get_billing_first_name() { return $this->f['bfn']; }
    public function get_billing_last_name() { return $this->f['bln']; }
    public function get_billing_company() { return $this->f['company']; }
    public function get_billing_email() { return 'ali@example.com'; }
    public function get_billing_phone() { return '09120000000'; }
    public function get_billing_address_1() { return 'Valiasr St'; }
    public function get_billing_address_2() { return ''; }
    public function get_billing_city() { return 'Tehran'; }
    public function get_billing_state() { return 'THR'; }
    public function get_billing_postcode() { return '1234567890'; }
    public function get_billing_country() { return 'IR'; }
    public function get_shipping_first_name() { return $this->f['sfn']; }
    public function get_shipping_last_name() { return $this->f['sln']; }
    public function get_shipping_address_1() { return 'Shipping St'; }
    public function get_shipping_city() { return 'Karaj'; }
    public function get_shipping_state() { return 'ALZ'; }
    public function get_shipping_country() { return 'IR'; }
    public function get_customer_note() { return 'Please call first'; }
    public function get_customer_id() { return 5; }
    public function get_subtotal() { return '160000'; }
    public function get_discount_total() { return '10000'; }
    public function get_shipping_total() { return '0'; }
    public function get_total_tax() { return '0'; }
    public function get_items() { return $this->items; }
    public function get_shipping_methods() { return [new FakeShipping()]; }
    public function get_coupon_codes() { return ['WELCOME']; }
    public function is_paid() { return true; }
    // Secrets the presenter must NEVER read or expose:
    public function get_order_key() { return 'wc_order_SECRETKEY'; }
    public function get_customer_ip_address() { return '203.0.113.9'; }
    public function get_customer_user_agent() { return 'UA-SECRET'; }
    public function get_transaction_id() { return 'TX-SECRET-42'; }
    public function get_cart_hash() { return 'CARTHASH-SECRET'; }
}

$tehran = new DateTimeZone('Asia/Tehran');

// ---------------------------------------------------------------- Periods
$now = new DateTimeImmutable('2026-12-05 15:30:00', $tehran);
$w = Periods::windows($now);
$midnight = (new DateTimeImmutable('2026-12-05 00:00:00', $tehran))->getTimestamp();
check('today starts at store-local midnight', $w['today']['start'] === $midnight);
check('today lasts exactly one day (inclusive end)', $w['today']['end'] - $w['today']['start'] === 86399);
check('last_7_days starts 6 days before today', $w['last_7_days']['start'] === (new DateTimeImmutable('2026-11-29 00:00:00', $tehran))->getTimestamp());
check('last_30_days starts 29 days before today', $w['last_30_days']['start'] === (new DateTimeImmutable('2026-11-06 00:00:00', $tehran))->getTimestamp());
check('all windows end at the end of today', $w['last_7_days']['end'] === $w['today']['end'] && $w['last_30_days']['end'] === $w['today']['end']);
$at_midnight = Periods::windows(new DateTimeImmutable('2026-12-05 00:00:00', $tehran));
$at_last_second = Periods::windows(new DateTimeImmutable('2026-12-05 23:59:59', $tehran));
check('window is the same at 00:00:00 and 23:59:59', $at_midnight['today'] === $at_last_second['today']);
$dates = Periods::last_dates($now, 7);
check('last_dates returns 7 days oldest first', count($dates) === 7 && $dates[0] === '2026-11-29' && $dates[6] === '2026-12-05');
$m = Periods::last_dates(new DateTimeImmutable('2026-03-02 10:00:00', $tehran), 7);
check('last_dates crosses a month boundary', $m[0] === '2026-02-24' && $m[6] === '2026-03-02');

// ---------------------------------------------------------------- Aggregate
$mk = static function (string $when, string $total, string $refunded = '0') {
    return new FakeOrder(['created' => new FakeDate($when, 'Asia/Tehran'), 'total' => $total, 'refunded' => $refunded]);
};
$orders = [
    $mk('2026-12-05 10:00:00', '100000'),
    $mk('2026-12-05 11:00:00', '50000', '20000'),
    $mk('2026-12-01 09:00:00', '30000'),          // inside 7 days
    $mk('2026-11-20 09:00:00', '70000'),          // inside 30 days only
    $mk('2026-10-01 09:00:00', '999999'),         // outside every window
    new FakeOrder(['created' => null, 'total' => '5555']), // no date: ignored
];
$agg = Aggregate::build($orders, $w, $dates, $tehran, 0);
check('today: 2 orders, gross 150000, refunded 20000, net 130000',
    $agg['windows']['today'] === ['orders' => 2, 'gross' => '150000', 'refunded' => '20000', 'net' => '130000']);
check('last 7 days includes the 1 Dec order', $agg['windows']['last_7_days']['orders'] === 3 && $agg['windows']['last_7_days']['net'] === '160000');
check('last 30 days includes the 20 Nov order', $agg['windows']['last_30_days']['orders'] === 4 && $agg['windows']['last_30_days']['net'] === '230000');
check('order outside every window and order without date are ignored', $agg['windows']['last_30_days']['gross'] === '250000');
check('daily series has 7 entries ending today with net 130000', count($agg['daily']) === 7 && $agg['daily'][6]['date'] === '2026-12-05' && $agg['daily'][6]['net'] === '130000');
check('daily series puts 1 Dec order on 2026-12-01', $agg['daily'][2]['date'] === '2026-12-01' && $agg['daily'][2]['net'] === '30000');
$late = new FakeOrder(['created' => new FakeDate('2026-12-04 21:00:00 UTC', 'UTC'), 'total' => '1000']); // = 00:30 on 5 Dec in Tehran
$aggLate = Aggregate::build([$late], $w, $dates, $tehran, 0);
check('store timezone decides the day (21:00 UTC = next day in Tehran)', $aggLate['windows']['today']['orders'] === 1 && $aggLate['daily'][6]['orders'] === 1);
check('decimals are respected', Aggregate::build($orders, $w, $dates, $tehran, 2)['windows']['today']['gross'] === '150000.00');

// ---------------------------------------------------------------- DashboardData (permissions)
$raw = [
    'currency' => 'IRT', 'decimals' => 0,
    'order_statuses' => [['slug' => 'processing', 'label' => 'P', 'count' => 3]],
    'new_today' => 2, 'recent_orders' => [['id' => 1]],
    'sales' => ['today' => ['net' => '1']], 'customers' => 12,
];
$manager = ['dashboard.view', 'dashboard.financials', 'orders.view', 'customers.view'];
$seller = ['dashboard.view', 'orders.view', 'customers.view'];
$viewOnly = ['dashboard.view'];
$mgrOut = DashboardData::shape($raw, $manager, 1700000000);
check('manager receives orders, sales, customers', isset($mgrOut['orders'], $mgrOut['sales'], $mgrOut['customers'], $mgrOut['recent_orders']));
$sellerOut = DashboardData::shape($raw, $seller, 1700000000);
check('seller does NOT receive the sales block (omitted, not zeroed)', !array_key_exists('sales', $sellerOut) && isset($sellerOut['orders'], $sellerOut['customers']));
$viewOut = DashboardData::shape($raw, $viewOnly, 1700000000);
check('dashboard.view alone receives no orders, sales, customers or recent orders',
    !isset($viewOut['orders']) && !isset($viewOut['sales']) && !isset($viewOut['customers']) && !isset($viewOut['recent_orders']));
check('shaped payload carries generated_at and currency', $mgrOut['generated_at'] === 1700000000 && $mgrOut['currency'] === 'IRT');
check('needs() only requests what the permissions allow',
    DashboardData::needs($seller) === ['orders' => true, 'sales' => false, 'customers' => true]
    && DashboardData::needs($viewOnly) === ['orders' => false, 'sales' => false, 'customers' => false]);
check('sales are not leaked even if the raw data contains them and the seller asks', strpos(json_encode($sellerOut), '"sales"') === false);

// ---------------------------------------------------------------- OrdersQuery
$valid = ['pending', 'processing', 'completed'];
$ok = OrdersQuery::parse([], $valid);
check('defaults: page 1, 20 per page, no status, no refresh', $ok === ['ok' => true, 'page' => 1, 'per_page' => 20, 'status' => null, 'refresh' => false]);
check('page 3 / per_page 50 accepted', OrdersQuery::parse(['page' => '3', 'per_page' => '50'], $valid)['per_page'] === 50);
check('per_page 51 rejected', OrdersQuery::parse(['per_page' => '51'], $valid)['ok'] === false);
check('per_page 0 rejected', OrdersQuery::parse(['per_page' => '0'], $valid)['ok'] === false);
check('page 0 rejected', OrdersQuery::parse(['page' => '0'], $valid)['ok'] === false);
check('page "abc" rejected', OrdersQuery::parse(['page' => 'abc'], $valid)['ok'] === false);
check('page "1; DROP TABLE" rejected', OrdersQuery::parse(['page' => '1; DROP TABLE'], $valid)['ok'] === false);
check('page as an array rejected', OrdersQuery::parse(['page' => ['1']], $valid)['ok'] === false);
check('page 10001 rejected', OrdersQuery::parse(['page' => '10001'], $valid)['ok'] === false);
check('known status accepted', OrdersQuery::parse(['status' => 'processing'], $valid)['status'] === 'processing');
check('wc- prefix is normalised', OrdersQuery::parse(['status' => 'wc-completed'], $valid)['status'] === 'completed');
check('"any" means no filter', OrdersQuery::parse(['status' => 'any'], $valid)['status'] === null);
check('unknown status rejected', OrdersQuery::parse(['status' => 'bogus'], $valid)['ok'] === false);
check('status as an array rejected', OrdersQuery::parse(['status' => ['processing']], $valid)['ok'] === false);
check('refresh=1 is true, 0 false, anything else rejected',
    OrdersQuery::parse(['refresh' => '1'], $valid)['refresh'] === true
    && OrdersQuery::parse(['refresh' => '0'], $valid)['refresh'] === false
    && OrdersQuery::parse(['refresh' => 'yes'], $valid)['ok'] === false);
$vis = OrdersQuery::visible_statuses(['wc-pending' => 'Pending', 'wc-processing' => 'Processing', 'wc-checkout-draft' => 'Draft', 'trash' => 'Trash']);
check('draft/trash statuses are hidden and the wc- prefix is removed', $vis === ['pending' => 'Pending', 'processing' => 'Processing']);
check('prefix() adds wc-', OrdersQuery::prefix(['pending', 'on-hold']) === ['wc-pending', 'wc-on-hold']);

// ---------------------------------------------------------------- OrderPresenter
$item = new FakeItem();
$item->name = '<b>Tea &amp; Co</b>';
$item->qty = 2;
$item->subtotal = '1000';
$item->total = '800';
$order = new FakeOrder(['created' => new FakeDate('2026-12-05 10:00:00', 'Asia/Tehran')], [$item]);
$sum = OrderPresenter::summary($order, 'Processing');
check('summary has number, status, label, total, currency, customer, count',
    $sum['id'] === 1234 && $sum['number'] === '1234' && $sum['status'] === 'processing' && $sum['status_label'] === 'Processing'
    && $sum['total'] === '150000' && $sum['currency'] === 'IRT' && $sum['customer_name'] === 'Ali Rezaei' && $sum['items_count'] === 1);
check('date is ISO 8601 with the store offset', $sum['date_created'] === '2026-12-05T10:00:00+03:30');
check('summary carries no phone, email or address', !isset($sum['customer']) && !isset($sum['billing']) && strpos(json_encode($sum), '0912') === false);
check('HTML is stripped from payment titles', $sum['payment_method_title'] === 'Pay on delivery');
$labels = [
    'country' => static function ($c) { return $c === 'IR' ? 'Iran' : $c; },
    'state'   => static function ($c, $s) { return $s === 'THR' ? 'Tehran Province' : $s; },
];
$d = OrderPresenter::detail($order, 'Processing', $labels);
check('detail line item: name decoded, sku, qty, per-line discount', $d['items'][0]['name'] === 'Tea & Co' && $d['items'][0]['sku'] === 'SKU-1' && $d['items'][0]['quantity'] === 2 && $d['items'][0]['discount'] === '200');
check('detail has customer contact data (needed by the screen)', $d['customer']['email'] === 'ali@example.com' && $d['customer']['phone'] === '09120000000');
check('billing address with resolved labels', $d['billing']['city'] === 'Tehran' && $d['billing']['state_label'] === 'Tehran Province' && $d['billing']['country_label'] === 'Iran');
check('shipping address present', $d['shipping']['address_1'] === 'Shipping St' && $d['shipping']['city'] === 'Karaj');
check('totals, coupons, shipping methods, note', $d['totals']['discount'] === '10000' && $d['totals']['total'] === '150000' && $d['coupons'] === ['WELCOME'] && $d['shipping_methods'] === ['Post Express'] && $d['customer_note'] === 'Please call first');
$json = json_encode($d);
check('SECURITY: order key / IP / user agent / transaction id / cart hash are never exposed',
    strpos($json, 'SECRETKEY') === false && strpos($json, '203.0.113.9') === false && strpos($json, 'UA-SECRET') === false
    && strpos($json, 'TX-SECRET') === false && strpos($json, 'CARTHASH') === false);
check('SECURITY: no key named like a secret exists in the payload',
    strpos($json, 'order_key') === false && strpos($json, 'customer_ip') === false && strpos($json, 'transaction') === false);
$guest = new FakeOrder(['bfn' => '', 'bln' => '', 'sfn' => 'Sara', 'sln' => 'K', 'created' => null]);
check('customer name falls back to the shipping name; missing date is null', OrderPresenter::summary($guest, 'x')['customer_name'] === 'Sara K' && OrderPresenter::summary($guest, 'x')['date_created'] === null);
$co = new FakeOrder(['bfn' => '', 'bln' => '', 'company' => 'ACME']);
check('customer name falls back to the company', OrderPresenter::summary($co, 'x')['customer_name'] === 'ACME');
// Without customers.view: no e-mail / phones / billing address, but name + shipping address stay.
$noc = OrderPresenter::detail($order, 'Processing', $labels, false);
$nocJson = json_encode($noc);
check('PRIVACY: without customers.view the detail has no e-mail, phone numbers or billing block',
    $noc['contact_visible'] === false && !isset($noc['billing']) && !isset($noc['customer']['email']) && !isset($noc['customer']['phone'])
    && strpos($nocJson, 'ali@example.com') === false && strpos($nocJson, '09120000000') === false && $noc['shipping']['phone'] === ''
    && !isset($noc['customer_note']) && strpos($nocJson, 'Please call first') === false);
check('PRIVACY: without customers.view the name and shipping address are still there (needed to ship)',
    $noc['customer']['name'] === 'Ali Rezaei' && $noc['shipping']['city'] === 'Karaj' && $noc['items'][0]['quantity'] === 2);
check('with customers.view the detail says contact_visible=true', $d['contact_visible'] === true && isset($d['billing']));
check('text() caps very long values', mb_strlen(OrderPresenter::text(str_repeat('a', 900))) === 500);

// ---------------------------------------------------------------- Cache
$calls = 0;
$producer = static function () use (&$calls) { $calls++; return ['n' => $calls]; };
$r1 = Cache::remember('t', ['a' => 1], 30, $producer);
$r2 = Cache::remember('t', ['a' => 1], 30, $producer);
check('first call computes, second is served from cache', $r1['cached'] === false && $r2['cached'] === true && $calls === 1 && $r2['data']['n'] === 1);
$r3 = Cache::remember('t', ['a' => 1], 30, $producer, true);
check('refresh=true bypasses the cache and recomputes', $r3['cached'] === false && $calls === 2);
Cache::remember('t', ['a' => 2], 30, $producer);
check('different parts (e.g. permission variant) use a different entry', $calls === 3);
Cache::invalidate();
$r4 = Cache::remember('t', ['a' => 1], 30, $producer);
check('invalidate() retires existing entries', $r4['cached'] === false && $calls === 4);
$cd = 0;
$prod2 = static function () use (&$cd) { $cd++; return ['n' => $cd]; };
$c1 = Cache::remember('cool', [], 30, $prod2, true);
$c2 = Cache::remember('cool', [], 30, $prod2, true);
check('first forced refresh is honoured, an immediate second one is served from cache (cooldown)', $c1['cached'] === false && $c2['cached'] === true && $cd === 1);
check('cache key is stable for the same parts in any order', Cache::key('x', ['b' => 1, 'a' => 2]) === Cache::key('x', ['a' => 2, 'b' => 1]));

echo PHP_EOL . ($failures === 0 ? 'ALL PASSED' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
