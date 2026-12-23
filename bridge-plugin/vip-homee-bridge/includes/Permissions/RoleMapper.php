<?php
namespace VipHomee\Bridge\Permissions;

use VipHomee\Bridge\Core\Settings;

defined('ABSPATH') || exit;

/**
 * Deny by default: only administrators and the two dedicated roles get app access.
 * (WooCommerce "shop_manager" does NOT automatically get access.)
 */
final class RoleMapper
{
    /** @return string[] */
    public static function all_permissions(): array
    {
        return [
            'dashboard.view', 'dashboard.financials',
            'orders.view', 'orders.edit', 'orders.update_status', 'orders.add_note', 'orders.create_in_person',
            'products.view', 'products.edit', 'products.update_stock',
            'customers.view', 'customers.delete',
            'invoices.view', 'invoices.manage',
            'reports.view',
            'notifications.view',
            'users.manage', 'settings.manage',
        ];
    }

    /** @return string[] */
    public static function manager_only_permissions(): array
    {
        return ['dashboard.financials', 'orders.edit', 'products.edit', 'invoices.manage', 'reports.view', 'users.manage', 'settings.manage', 'customers.delete'];
    }

    /** @return string[] */
    public static function default_seller_permissions(): array
    {
        return ['dashboard.view', 'orders.view', 'orders.update_status', 'orders.add_note', 'products.view', 'products.update_stock', 'customers.view', 'notifications.view'];
    }

    /** @return array{role:string,permissions:string[]}|null */
    public static function resolve(\WP_User $user): ?array
    {
        $roles = (array) $user->roles;
        if (in_array('administrator', $roles, true) || in_array('vipb_manager', $roles, true)) {
            $permissions = self::all_permissions();
            if (!Settings::is_customer_delete_owner((int) $user->ID)) {
                $permissions = array_values(array_diff($permissions, ['customers.delete']));
            }
            return ['role' => 'manager', 'permissions' => $permissions];
        }
        if (in_array('vipb_seller', $roles, true)) {
            if ((bool) get_user_meta((int) $user->ID, 'vipb_app_disabled', true)) {
                return null;
            }
            if ((bool) get_user_meta((int) $user->ID, 'vipb_internal_manager', true)) {
                return ['role' => 'internal_manager', 'permissions' => array_values(array_diff(self::all_permissions(), ['users.manage', 'customers.delete']))];
            }
            return ['role' => 'seller', 'permissions' => Settings::seller_permissions((int) $user->ID)];
        }
        return null;
    }
}
