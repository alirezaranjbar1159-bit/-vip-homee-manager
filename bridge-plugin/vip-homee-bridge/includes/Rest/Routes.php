<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Core\ReadOnlyGuard;
use VipHomee\Bridge\Core\WritePolicy;

defined('ABSPATH') || exit;

final class Routes
{
    /** @var array<int,array{path:string,methods:string,guarded:bool}> */
    private static $registry = [];

    public static function register(): void
    {
        self::add('/health', 'GET', [HealthController::class, 'basic'], '__return_true');
        self::add('/health/details', 'GET', [HealthController::class, 'details'], Authenticator::guard('settings.manage'));

        self::add('/auth/login', 'POST', [AuthController::class, 'login'], '__return_true');
        self::add('/auth/refresh', 'POST', [AuthController::class, 'refresh'], '__return_true');
        self::add('/auth/logout', 'POST', [AuthController::class, 'logout'], Authenticator::guard());
        self::add('/auth/logout-all', 'POST', [AuthController::class, 'logout_all'], Authenticator::guard());

        self::add('/me', 'GET', [MeController::class, 'show'], Authenticator::guard());

        // In-app notification inbox: new orders and cancellations only.
        self::add('/notifications', 'GET', [NotificationsController::class, 'index'], Authenticator::guard('orders.view'));

        // Stage 2 - read-only store data (WooCommerce required)
        self::add('/dashboard/summary', 'GET', [DashboardController::class, 'summary'], Authenticator::guard('dashboard.view'));
        self::add('/orders', 'GET', [OrdersController::class, 'index'], Authenticator::guard('orders.view'));
        self::add('/orders/statuses', 'GET', [OrdersController::class, 'statuses'], Authenticator::guard('orders.view'));
        self::add('/orders/(?P<id>\d{1,12})/status', 'POST', [OrdersController::class, 'update_status'], Authenticator::guard('orders.update_status'));
        self::add('/orders/(?P<id>\d{1,12})/notes', 'GET', [OrdersController::class, 'notes'], Authenticator::guard('orders.view'));
        self::add('/orders/(?P<id>\d{1,12})/notes', 'POST', [OrdersController::class, 'add_private_note'], Authenticator::guard('orders.add_note'));

        // Customer management - registered WooCommerce customers and purchase history.
        self::add('/customers', 'GET', [CustomersController::class, 'index'], Authenticator::guard('customers.view'));
        self::add('/customers/(?P<id>c_[a-f0-9]{32})', 'GET', [CustomersController::class, 'show'], Authenticator::guard('customers.view'));
        self::add('/customers/(?P<id>c_[a-f0-9]{32})/orders', 'GET', [CustomersController::class, 'orders'], Authenticator::guard('customers.view'));
        self::add('/customers', 'DELETE', [CustomersController::class, 'bulk_delete'], Authenticator::guard('customers.delete'));

        // Stage 4 - product catalogue and controlled product updates
        self::add('/products', 'GET', [ProductsController::class, 'index'], Authenticator::guard('products.view'));
        self::add('/products', 'POST', [ProductCreateController::class, 'create'], Authenticator::guard('products.edit'));
        self::add('/product-categories', 'GET', [ProductCreateController::class, 'categories'], Authenticator::guard('products.view'));
        self::add('/products/media', 'POST', [ProductCreateController::class, 'upload_image'], Authenticator::guard('products.edit'));
        self::add('/products/(?P<id>\\d{1,12})', 'DELETE', [ProductsController::class, 'delete_product'], Authenticator::guard('products.edit'));
        self::add('/products/(?P<id>\\d{1,12})/variations', 'GET', [ProductsController::class, 'variations'], Authenticator::guard('products.view'));
        self::add('/products/(?P<id>\\d{1,12})', 'GET', [ProductsController::class, 'show'], Authenticator::guard('products.view'));
        self::add('/products/(?P<id>\\d{1,12})/price', 'POST', [ProductsController::class, 'update_price'], Authenticator::guard('products.edit'));
        self::add('/products/(?P<id>\\d{1,12})/sale-price', 'POST', [ProductsController::class, 'update_sale_price'], Authenticator::guard('products.edit'));
        self::add('/products/(?P<id>\\d{1,12})/stock', 'POST', [ProductsController::class, 'update_stock'], Authenticator::guard('products.update_stock'));
        self::add('/products/(?P<id>\\d{1,12})/variations/(?P<variation_id>\\d{1,12})/price', 'POST', [ProductsController::class, 'update_variation_price'], Authenticator::guard('products.edit'));
        self::add('/products/(?P<id>\\d{1,12})/variations/(?P<variation_id>\\d{1,12})/stock', 'POST', [ProductsController::class, 'update_variation_stock'], Authenticator::guard('products.update_stock'));
        self::add('/products/(?P<id>\\d{1,12})/status', 'POST', [ProductsController::class, 'update_status'], Authenticator::guard('products.edit'));
        self::add('/products/(?P<id>\\d{1,12})/office-code', 'POST', [ProductsController::class, 'update_office_code'], Authenticator::guard('products.edit'));
        self::add('/orders/(?P<id>\d{1,12})', 'GET', [OrdersController::class, 'show'], Authenticator::guard('orders.view'));
        // Stage 7 - seller management.
        self::add('/staff', 'GET', [StaffController::class, 'index'], Authenticator::guard('users.manage'));
        self::add('/staff', 'POST', [StaffController::class, 'create'], Authenticator::guard('users.manage'));
        self::add('/staff/(?P<id>\\d{1,12})/permissions', 'POST', [StaffController::class, 'update_permissions'], Authenticator::guard('users.manage'));
        self::add('/staff/(?P<id>\\d{1,12})/status', 'POST', [StaffController::class, 'update_status'], Authenticator::guard('users.manage'));
        self::add('/staff/(?P<id>\\d{1,12})', 'DELETE', [StaffController::class, 'delete'], Authenticator::guard('users.manage'));

        // Stage 5 - staff-entered in-person sales.
        self::add('/sales/payment-methods', 'GET', [InPersonSalesController::class, 'payment_methods'], Authenticator::guard('orders.create_in_person'));
        self::add('/sales/in-person', 'POST', [InPersonSalesController::class, 'create'], Authenticator::guard('orders.create_in_person'));

    }

    /**
     * The ONLY way routes are registered. Any route that can change data (see WritePolicy)
     * is wrapped with the read-only guard automatically.
     *
     * @param string|string[] $methods
     * @param callable        $callback
     * @param callable        $permission
     */
    public static function add(string $path, $methods, $callback, $permission): void
    {
        $methods_label = is_array($methods) ? implode(',', $methods) : (string) $methods;
        $guarded = WritePolicy::requires_guard($methods, $path);
        if ($guarded) {
            $permission = ReadOnlyGuard::wrap($permission);
        }
        self::$registry[] = ['path' => $path, 'methods' => $methods_label, 'guarded' => $guarded];

        register_rest_route(VIPB_REST_NAMESPACE, $path, [
            'methods'             => $methods,
            'callback'            => $callback,
            'permission_callback' => $permission,
        ]);
    }

    /** @return array<int,array{path:string,methods:string,guarded:bool}> */
    public static function registry(): array
    {
        return self::$registry;
    }
}
