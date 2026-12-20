<?php
namespace VipHomee\Bridge\Woo;

/**
 * Turns a WC_Order (any object with the same getters) into the JSON shapes of the Bridge API.
 *
 * Whitelist only: every exposed field is listed here. NEVER exposed: order key, customer IP,
 * user agent, transaction id, cart hash, payment tokens or raw meta data.
 */
final class OrderPresenter
{
    /** @return array<string,mixed> light shape used by lists */
    public static function summary($order, string $status_label): array
    {
        return [
            'id'                   => (int) $order->get_id(),
            'number'               => self::text($order->get_order_number()),
            'status'               => self::text($order->get_status()),
            'status_label'         => self::text($status_label),
            'date_created'         => self::iso($order->get_date_created()),
            'total'                => self::text($order->get_total()),
            'currency'             => self::text($order->get_currency()),
            'customer_name'        => self::customer_name($order),
            'items_count'          => (int) $order->get_item_count(),
            'payment_method_title' => self::text($order->get_payment_method_title()),
        ];
    }

    /**
     * @param array{state?:callable,country?:callable} $labels optional label resolvers (code => name)
     * @param bool $include_contact false (caller lacks customers.view): e-mail, phone numbers and the
     *             billing address are OMITTED; only the name and the shipping address remain, because
     *             they are needed to fulfil the order.
     * @return array<string,mixed> full shape used by the detail screen
     */
    public static function detail($order, string $status_label, array $labels = [], bool $include_contact = true): array
    {
        $out = self::summary($order, $status_label);

        $items = [];
        foreach ($order->get_items() as $item) {
            $subtotal = (float) $item->get_subtotal();
            $total = (float) $item->get_total();
            $product = method_exists($item, 'get_product') ? $item->get_product() : null;
            $items[] = [
                'id'           => (int) $item->get_id(),
                'name'         => self::text($item->get_name()),
                'sku'          => $product ? self::text($product->get_sku()) : '',
                'product_id'   => (int) $item->get_product_id(),
                'variation_id' => (int) $item->get_variation_id(),
                'quantity'     => (int) $item->get_quantity(),
                'subtotal'     => self::text($item->get_subtotal()),
                'total'        => self::text($item->get_total()),
                'discount'     => self::num($subtotal - $total),
            ];
        }

        $shipping_titles = [];
        foreach ($order->get_shipping_methods() as $method) {
            $title = self::text($method->get_name());
            if ($title !== '') {
                $shipping_titles[] = $title;
            }
        }

        $coupons = [];
        foreach ((array) (method_exists($order, 'get_coupon_codes') ? $order->get_coupon_codes() : []) as $code) {
            $coupons[] = self::text($code);
        }

        $discount_total = (float) $order->get_discount_total();
        // Staff-entered sale discounts are stored as a negative, non-taxable fee.
        if (method_exists($order, 'get_total_fees')) {
            $fee_total = (float) $order->get_total_fees();
            if ($fee_total < 0) {
                $discount_total += abs($fee_total);
            }
        }

        $customer = ['name' => self::customer_name($order)];
        if ($include_contact) {
            $customer['email'] = self::text($order->get_billing_email());
            $customer['phone'] = self::text($order->get_billing_phone());
        }

        $out += [
            'is_paid'          => (bool) $order->is_paid(),
            'date_paid'        => self::iso($order->get_date_paid()),
            'date_completed'   => self::iso($order->get_date_completed()),
            'payment_method'   => self::text($order->get_payment_method()),
            'shipping_methods' => $shipping_titles,
            'coupons'          => $coupons,
            'customer_id'      => (int) $order->get_customer_id(),
            'contact_visible'  => $include_contact,
            'customer'         => $customer,
            'shipping'         => self::address($order, 'shipping', $labels, $include_contact),
            'totals'           => [
                'subtotal' => self::text($order->get_subtotal()),
                'discount' => self::num($discount_total),
                'shipping' => self::text($order->get_shipping_total()),
                'tax'      => self::text($order->get_total_tax()),
                'total'    => self::text($order->get_total()),
                'refunded' => self::text($order->get_total_refunded()),
            ],
            'items'            => $items,
        ];
        if ($include_contact) {
            $out['customer_note'] = self::text($order->get_customer_note(), 1000);
            $out['billing'] = self::address($order, 'billing', $labels, true);
        }
        return $out;
    }

    /** @param array{state?:callable,country?:callable} $labels @return array<string,string> */
    private static function address($order, string $kind, array $labels, bool $with_phone): array
    {
        $g = static function (string $field) use ($order, $kind) {
            $method = 'get_' . $kind . '_' . $field;
            return method_exists($order, $method) ? self::text($order->$method()) : '';
        };
        $country = $g('country');
        $state = $g('state');
        $addr = [
            'first_name'    => $g('first_name'),
            'last_name'     => $g('last_name'),
            'company'       => $g('company'),
            'address_1'     => $g('address_1'),
            'address_2'     => $g('address_2'),
            'city'          => $g('city'),
            'state'         => $state,
            'state_label'   => isset($labels['state']) && $state !== '' ? self::text(call_user_func($labels['state'], $country, $state)) : $state,
            'postcode'      => $g('postcode'),
            'country'       => $country,
            'country_label' => isset($labels['country']) && $country !== '' ? self::text(call_user_func($labels['country'], $country)) : $country,
        ];
        // The shipping phone exists only on WooCommerce >= 5.6; billing phone lives in "customer".
        $addr['phone'] = ($kind === 'shipping' && $with_phone) ? $g('phone') : '';
        return $addr;
    }

    private static function customer_name($order): string
    {
        $billing = trim(self::text($order->get_billing_first_name()) . ' ' . self::text($order->get_billing_last_name()));
        if ($billing !== '') {
            return $billing;
        }
        $shipping = trim(self::text($order->get_shipping_first_name()) . ' ' . self::text($order->get_shipping_last_name()));
        if ($shipping !== '') {
            return $shipping;
        }
        return self::text($order->get_billing_company());
    }

    /** ISO 8601 with the store's UTC offset, or null. @param object|null $date WC_DateTime / DateTime */
    private static function iso($date)
    {
        return $date ? $date->format('c') : null;
    }

    /** Plain text for a native app: tags stripped, entities decoded, trimmed, length-capped. @param mixed $value */
    public static function text($value, int $max = 500): string
    {
        $s = html_entity_decode(strip_tags((string) $value), ENT_QUOTES | ENT_HTML5, 'UTF-8');
        $s = trim($s);
        return function_exists('mb_substr') ? mb_substr($s, 0, $max) : substr($s, 0, $max);
    }

    private static function num(float $v): string
    {
        return rtrim(rtrim(number_format($v, 6, '.', ''), '0'), '.') ?: '0';
    }
}
