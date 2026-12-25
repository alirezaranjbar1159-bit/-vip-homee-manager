<?php
// SIMULATED test (not a real WordPress run): WordPress is replaced by tiny stubs so that the
// routing / read-only logic of Bridge can be exercised with plain PHP:
//   php tests/guard_test.php
declare(strict_types=1);

namespace {
    define('ABSPATH', __DIR__ . '/');
    define('VIPB_REST_NAMESPACE', 'vipmanager/v1');
    $GLOBALS['vipb_test_users'] = [];
    class WP_User { public $ID; public $roles; public $user_login; public function __construct($id, $roles, $login = '') { $this->ID = $id; $this->roles = $roles; $this->user_login = $login; } }
    function get_user_by($field, $value) { return $field === 'id' ? ($GLOBALS['vipb_test_users'][(int) $value] ?? false) : false; }
    function get_user_meta($user_id, $key, $single = false) { return false; }
    // NOTE: VIPB_READ_ONLY is deliberately NOT defined: the option path is what is tested.

    $GLOBALS['vipb_options'] = [];
    $GLOBALS['vipb_registered'] = [];

    class WP_Error
    {
        private $code;
        private $message;
        private $data;

        public function __construct($code = '', $message = '', $data = '')
        {
            $this->code = $code;
            $this->message = $message;
            $this->data = $data;
        }

        public function get_error_code()
        {
            return $this->code;
        }

        public function get_error_data()
        {
            return $this->data;
        }
    }

    class WP_REST_Request
    {
        public function get_route()
        {
            return '/vipmanager/v1/orders/5/status';
        }

        public function get_method()
        {
            return 'POST';
        }
    }

    function get_option($name, $default = false)
    {
        return array_key_exists($name, $GLOBALS['vipb_options']) ? $GLOBALS['vipb_options'][$name] : $default;
    }

    function register_rest_route($ns, $path, $args)
    {
        $GLOBALS['vipb_registered'][] = ['ns' => $ns, 'path' => $path, 'args' => $args];
    }

    function __return_true()
    {
        return true;
    }
}

namespace VipHomee\Bridge\Audit {
    // Stub: records calls instead of touching a database.
    final class AuditLogger
    {
        public static $calls = [];

        public static function log(string $action, string $result, ?int $user_id = null, ?int $session_id = null, array $details = []): void
        {
            self::$calls[] = ['action' => $action, 'result' => $result, 'details' => $details];
        }
    }
}

namespace {
    $root = __DIR__ . '/../includes/';
    require $root . 'Core/WritePolicy.php';
    require $root . 'Core/Settings.php';
    require $root . 'Core/ReadOnlyGuard.php';
    require $root . 'Auth/Authenticator.php';
    require $root . 'Permissions/RoleMapper.php';
    require $root . 'Rest/Routes.php';

    use VipHomee\Bridge\Audit\AuditLogger;
    use VipHomee\Bridge\Core\ReadOnlyGuard;
    use VipHomee\Bridge\Core\WritePolicy;
    use VipHomee\Bridge\Permissions\RoleMapper;
    use VipHomee\Bridge\Rest\Routes;

    $failures = 0;
    function check(string $name, bool $cond): void
    {
        global $failures;
        echo ($cond ? 'PASS  ' : 'FAIL  ') . $name . PHP_EOL;
        if (!$cond) {
            $failures++;
        }
    }

    // --- WritePolicy (pure)
    check('GET is not a write', WritePolicy::is_write_method('GET') === false);
    check('GET, HEAD, OPTIONS are not writes', WritePolicy::is_write_method('GET, HEAD, OPTIONS') === false);
    check('POST is a write', WritePolicy::is_write_method('POST') === true);
    check('POST, PUT, PATCH is a write', WritePolicy::is_write_method('POST, PUT, PATCH') === true);
    check('DELETE (lower case) is a write', WritePolicy::is_write_method('delete') === true);
    check('array with one write method is a write', WritePolicy::is_write_method(['GET', 'POST']) === true);
    check('array of safe methods is not a write', WritePolicy::is_write_method(['GET', 'HEAD']) === false);
    check('empty methods are treated as a write (deny by default)', WritePolicy::is_write_method('') === true);
    check('login is a session route', WritePolicy::is_session_route('/auth/login') === true);
    check('only exact session paths are exempt', WritePolicy::is_session_route('/auth/login/x') === false);
    check('store write is guarded', WritePolicy::requires_guard('POST', '/orders/5/status') === true);
    check('session write is not guarded', WritePolicy::requires_guard('POST', '/auth/refresh') === false);
    check('store read is not guarded', WritePolicy::requires_guard('GET', '/orders') === false);
    check('a write on an exempt-looking prefix is guarded', WritePolicy::requires_guard('POST', '/auth/login-all-orders') === true);

    // --- Owner-only customer deletion permission
    $GLOBALS['vipb_test_users'][42] = new \WP_User(42, ['administrator'], 'Mr.alireza.1159');
    $GLOBALS['vipb_test_users'][43] = new \WP_User(43, ['administrator'], 'another.admin');
    $GLOBALS['vipb_test_users'][44] = new \WP_User(44, ['administrator'], 'mr.alireza.1159');
    $ownerRole = RoleMapper::resolve($GLOBALS['vipb_test_users'][42]);
    $otherAdminRole = RoleMapper::resolve($GLOBALS['vipb_test_users'][43]);
    check('exact owner username receives customers.delete', is_array($ownerRole) && in_array('customers.delete', $ownerRole['permissions'], true));
    check('another administrator cannot receive customers.delete', is_array($otherAdminRole) && !in_array('customers.delete', $otherAdminRole['permissions'], true));
    check('owner username comparison is case-sensitive', \VipHomee\Bridge\Core\Settings::is_customer_delete_owner(44) === false);

    // --- Routes: real registration of the current route table
    Routes::register();
    $reg = Routes::registry();
    check('40 routes registered (7 auth/core + 1 dashboard + 1 notification + 6 order + 4 customer + 13 product + 2 sales + 5 staff routes)', count($reg) === 40);
    $storeRoutes = array_values(array_filter($reg, static function ($r) {
        return strpos($r['path'], '/orders') === 0 || strpos($r['path'], '/dashboard') === 0;
    }));
    check('dashboard and order routes include note history (7 routes)', count($storeRoutes) === 7);
    $productRoutes = array_values(array_filter($reg, static function ($r) {
        return strpos($r['path'], '/products') === 0;
    }));
    check('thirteen product routes are registered, including product creation, media upload and deletion', count($productRoutes) === 13);
    check('product read routes remain GET', count(array_filter($productRoutes, static function ($r) {
        return $r['methods'] === 'GET' && !$r['guarded'];
    })) === 3);
    check('nine product POST routes are guarded', count(array_filter($productRoutes, static function ($r) {
        return $r['methods'] === 'POST' && $r['guarded'];
    })) === 9);
    check('product deletion is a separately guarded DELETE route', count(array_filter($productRoutes, static function ($r) {
        return $r['path'] === '/products/(?P<id>\\d{1,12})' && $r['methods'] === 'DELETE' && $r['guarded'];
    })) === 1);
    check('media upload is a separately guarded product mutation', count(array_filter($productRoutes, static function ($r) {
        return $r['path'] === '/products/media' && $r['methods'] === 'POST' && $r['guarded'];
    })) === 1);
    check('product categories are exposed as a read-only route', count(array_filter($reg, static function ($r) {
        return $r['path'] === '/product-categories' && $r['methods'] === 'GET' && !$r['guarded'];
    })) === 1);
    check('office-code route is a separately guarded product mutation', count(array_filter($productRoutes, static function ($r) {
        return $r['path'] === '/products/(?P<id>\\d{1,12})/office-code'
            && $r['methods'] === 'POST' && $r['guarded'];
    })) === 1);
    check('variation price route is separately guarded', count(array_filter($productRoutes, static function ($r) {
        return $r['path'] === '/products/(?P<id>\\d{1,12})/variations/(?P<variation_id>\\d{1,12})/price'
            && $r['methods'] === 'POST' && $r['guarded'];
    })) === 1);
    check('variation stock route is separately guarded', count(array_filter($productRoutes, static function ($r) {
        return $r['path'] === '/products/(?P<id>\\d{1,12})/variations/(?P<variation_id>\\d{1,12})/stock'
            && $r['methods'] === 'POST' && $r['guarded'];
    })) === 1);
    check('variable variation lookup is read-only', count(array_filter($productRoutes, static function ($r) {
        return strpos($r['path'], '/variations') !== false && $r['methods'] === 'GET' && !$r['guarded'];
    })) === 1);
    check('private order-note history is a GET route', count(array_filter($storeRoutes, static function ($r) {
        return $r['path'] === '/orders/(?P<id>\\d{1,12})/notes' && $r['methods'] === 'GET' && !$r['guarded'];
    })) === 1);
    check('five dashboard/order routes are GET and two order mutation routes are POST', count(array_filter($storeRoutes, static function ($r) {
        return $r['methods'] === 'GET';
    })) === 5 && count(array_filter($storeRoutes, static function ($r) {
        return $r['methods'] === 'POST' && $r['guarded'];
    })) === 2);
    $unguardedWrites = array_filter($storeRoutes, static function ($r) {
        return WritePolicy::is_write_method($r['methods']) && !$r['guarded'];
    });
    check('no unguarded store-write route exists', count($unguardedWrites) === 0);
    check('all eighteen data mutation routes are guarded', count(array_filter($reg, static function ($r) {
        return $r['guarded'];
    })) === 18);
    check('every route is in the vipmanager/v1 namespace', count(array_filter($GLOBALS['vipb_registered'], static function ($x) {
        return $x['ns'] === 'vipmanager/v1';
    })) === 40);
    check('notification inbox is read-only and requires orders.view', count(array_filter($reg, static function ($r) {
        return $r['path'] === '/notifications' && $r['methods'] === 'GET' && !$r['guarded'];
    })) === 1);

    $salesRoutes = array_values(array_filter($reg, static function ($r) {
        return strpos($r['path'], '/sales/') === 0;
    }));
    check('two in-person sales routes are registered', count($salesRoutes) === 2);
    check('payment methods are read-only and sale creation is guarded', count(array_filter($salesRoutes, static function ($r) {
        return ($r['path'] === '/sales/payment-methods' && $r['methods'] === 'GET' && !$r['guarded'])
            || ($r['path'] === '/sales/in-person' && $r['methods'] === 'POST' && $r['guarded']);
    })) === 2);
    $customerRoutes = array_values(array_filter($reg, static function ($r) {
        return strpos($r['path'], '/customers') === 0;
    }));
    check('four customer directory/profile/order/delete routes are registered', count($customerRoutes) === 4);
    check('customer read routes use stable opaque customer identity patterns', count(array_filter($customerRoutes, static function ($r) {
        return $r['methods'] === 'GET' && !$r['guarded'] && in_array($r['path'], [
            '/customers',
            '/customers/(?P<id>c_[a-f0-9]{32})',
            '/customers/(?P<id>c_[a-f0-9]{32})/orders',
        ], true);
    })) === 3);
    check('bulk customer deletion is a guarded DELETE route', count(array_filter($customerRoutes, static function ($r) {
        return $r['path'] === '/customers' && $r['methods'] === 'DELETE' && $r['guarded'];
    })) === 1);

    $staffRoutes = array_values(array_filter($reg, static function ($r) {
        return strpos($r['path'], '/staff') === 0;
    }));
    check('five staff routes are registered', count($staffRoutes) === 5);
    check('staff list is read-only', count(array_filter($staffRoutes, static function ($r) {
        return $r['path'] === '/staff' && $r['methods'] === 'GET' && !$r['guarded'];
    })) === 1);
    check('four staff mutation routes are guarded', count(array_filter($staffRoutes, static function ($r) {
        return WritePolicy::is_write_method($r['methods']) && $r['guarded'];
    })) === 4);
    check('staff route count is exactly five', count($staffRoutes) === 5);
    check('staff mutation routes use numeric WordPress user IDs', count(array_filter($staffRoutes, static function ($r) { return strpos($r['path'], '/staff/(?P<id>\\d{1,12})') === 0; })) === 3);
    $productRoutes = array_values(array_filter($reg, static function ($r) { return strpos($r['path'], '/products') === 0; }));
    check('product detail and mutation routes use numeric WooCommerce product IDs', count(array_filter($productRoutes, static function ($r) { return strpos($r['path'], '/products/(?P<id>\\d{1,12})') === 0; })) === 10);

    // --- Routes::add with a hypothetical future write route and a read route
    $GLOBALS['vipb_registered'] = [];
    $inner = static function ($req) {
        return true;
    };
    Routes::add('/orders/(?P<id>\d+)/status', 'POST', '__return_true', $inner);
    Routes::add('/orders', 'GET', '__return_true', $inner);
    $w = $GLOBALS['vipb_registered'][0]['args']['permission_callback'];
    $g = $GLOBALS['vipb_registered'][1]['args']['permission_callback'];
    check('a new write route gets a wrapped permission callback', $w !== $inner);
    check('a new read route keeps its own permission callback', $g === $inner);

    // --- Guard behaviour on the wrapped write route
    $req = new \WP_REST_Request();

    $GLOBALS['vipb_options'] = []; // option absent => default is read-only ON
    $res = $w($req);
    check('default (no option) blocks writes with vipb_read_only', $res instanceof \WP_Error && $res->get_error_code() === 'vipb_read_only');
    check('blocked write answers HTTP 503', $res instanceof \WP_Error && ($res->get_error_data()['status'] ?? 0) === 503);
    check('blocked write is audit-logged', count(AuditLogger::$calls) === 1 && AuditLogger::$calls[0]['action'] === 'write_blocked');

    $GLOBALS['vipb_options'] = ['vipb_read_only' => 1];
    check('option=1 blocks writes', $w($req) instanceof \WP_Error);

    $GLOBALS['vipb_options'] = ['vipb_read_only' => 0];
    $before = count(AuditLogger::$calls);
    check('option=0 lets an authorised write through', $w($req) === true);
    check('an allowed write adds no write_blocked log', count(AuditLogger::$calls) === $before);

    // authentication errors win over the read-only answer (anonymous callers learn nothing)
    $GLOBALS['vipb_options'] = ['vipb_read_only' => 1];
    $deny = new \WP_Error('vipb_missing_token', 'Authentication required.', ['status' => 401]);
    $wDeny = ReadOnlyGuard::wrap(static function ($r) use ($deny) {
        return $deny;
    });
    $before = count(AuditLogger::$calls);
    check('auth failure is returned as-is, not as read-only', $wDeny($req) === $deny);
    check('auth failure adds no write_blocked log', count(AuditLogger::$calls) === $before);

    echo PHP_EOL . ($failures === 0 ? 'ALL PASSED' : "$failures FAILED") . PHP_EOL;
    exit($failures === 0 ? 0 : 1);
}
