<?php
namespace VipHomee\Bridge\Woo;

/**
 * Pure: shapes the dashboard payload and enforces what each permission may see.
 * Whatever the caller may not see is OMITTED from the response (not zeroed), so the
 * server - not the app - is the authority.
 */
final class DashboardData
{
    /**
     * @param array<string,mixed> $raw keys: currency, decimals, order_statuses, new_today, recent_orders,
     *                                 sales, customers (any may be null when not collected)
     * @param string[]            $permissions
     * @return array<string,mixed>
     */
    public static function shape(array $raw, array $permissions, int $generated_at): array
    {
        $out = [
            'generated_at' => $generated_at,
            'currency'     => (string) ($raw['currency'] ?? ''),
        ];

        if (in_array('orders.view', $permissions, true)) {
            $out['orders'] = [
                'statuses'  => array_values((array) ($raw['order_statuses'] ?? [])),
                'new_today' => (int) ($raw['new_today'] ?? 0),
            ];
            $out['recent_orders'] = array_values((array) ($raw['recent_orders'] ?? []));
        }
        if (in_array('dashboard.financials', $permissions, true) && isset($raw['sales'])) {
            $out['sales'] = $raw['sales'];
        }
        if (in_array('customers.view', $permissions, true) && isset($raw['customers'])) {
            $out['customers'] = ['registered' => (int) $raw['customers']];
        }
        return $out;
    }

    /** What must be collected for these permissions (avoids needless queries). */
    public static function needs(array $permissions): array
    {
        return [
            'orders'    => in_array('orders.view', $permissions, true),
            'sales'     => in_array('dashboard.financials', $permissions, true),
            'customers' => in_array('customers.view', $permissions, true),
        ];
    }
}
