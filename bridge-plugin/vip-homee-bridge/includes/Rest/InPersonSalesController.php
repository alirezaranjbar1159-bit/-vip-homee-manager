<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Core\Cache;

defined('ABSPATH') || exit;

/**
 * Creates staff-entered in-person sales as native WooCommerce orders.
 * Stock changes are delegated to WooCommerce order status hooks (HPOS-safe).
 */
final class InPersonSalesController
{
    public static function payment_methods(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () {
            $items = [
                ['id' => 'vipb_card_reader', 'title' => 'کارت‌خوان'],
                ['id' => 'vipb_card_to_card', 'title' => 'کارت به کارت'],
            ];
            return ApiGuard::ok(['items' => $items], false);
        });
    }

    public static function create(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $body = $request->get_json_params();
            if (!is_array($body)) {
                return new \WP_Error('vipb_invalid_sale', 'Invalid sale request.', ['status' => 400]);
            }

            // This workflow is strictly in-person; telephone sales are intentionally not offered.

            $rows = $body['items'] ?? null;
            if (!is_array($rows) || count($rows) < 1 || count($rows) > 50) {
                return new \WP_Error('vipb_invalid_sale_items', 'A sale must contain 1 to 50 product lines.', ['status' => 400]);
            }

            // Validate and reserve a one-time coupon before creating the order.
            $coupon = null;
            $couponId = 0;
            $couponLock = '';
            $couponCode = isset($body['coupon_code']) ? wc_format_coupon_code((string) $body['coupon_code']) : '';
            if ($couponCode !== '') {
                if (!function_exists('wc_get_coupon_id_by_code')) {
                    return new \WP_Error('vipb_coupon_unavailable', 'Coupon validation is unavailable.', ['status' => 503]);
                }
                $couponId = (int) wc_get_coupon_id_by_code($couponCode);
                if ($couponId < 1) {
                    return new \WP_Error('vipb_coupon_invalid', 'کد تخفیف معتبر نیست.', ['status' => 400]);
                }
                $coupon = new \WC_Coupon($couponId);
                if (!$coupon->get_id() || $coupon->get_status() !== 'publish'
                    || (int) $coupon->get_usage_count() > 0
                    || get_post_meta($couponId, '_vipb_single_use_order_id', true) !== '') {
                    return new \WP_Error('vipb_coupon_used', 'این کد تخفیف قبلاً استفاده شده یا قابل استفاده نیست.', ['status' => 409]);
                }
                $couponLock = 'vipb_coupon_lock_' . $couponId;
                if (!add_option($couponLock, (string) time(), '', 'no')) {
                    $existingLock = (int) get_option($couponLock, 0);
                    if ($existingLock > 0 && time() - $existingLock > 600) {
                        delete_option($couponLock);
                    }
                    if (!add_option($couponLock, (string) time(), '', 'no')) {
                        return new \WP_Error('vipb_coupon_busy', 'این کد در حال بررسی است؛ دوباره تلاش کنید.', ['status' => 409]);
                    }
                }
            }

            $order = wc_create_order(['customer_id' => 0]);
            if (is_wp_error($order) || !($order instanceof \WC_Order)) {
                if ($couponLock !== '') {
                    delete_option($couponLock);
                }
                return new \WP_Error('vipb_sale_create_failed', 'Could not create the sale.', ['status' => 500]);
            }

            try {
                $seen = [];
                $stockQuantitiesByManager = [];
                $outOfStockOverrides = [];
                foreach ($rows as $row) {
                    if (!is_array($row)) {
                        throw new \InvalidArgumentException('Invalid product line.');
                    }
                    $id = isset($row['product_id']) ? absint($row['product_id']) : 0;
                    $qty = isset($row['quantity']) ? filter_var($row['quantity'], FILTER_VALIDATE_INT) : false;
                    if ($id < 1 || $qty === false || $qty < 1 || $qty > 10000 || isset($seen[$id])) {
                        throw new \InvalidArgumentException('Invalid or duplicate product line.');
                    }
                    $seen[$id] = true;
                    $product = wc_get_product($id);
                    $allowOutOfStock = !empty($row['allow_out_of_stock']);
                    if (!($product instanceof \WC_Product) || !$product->is_purchasable()
                        || $product->is_type('variable') || $product->is_type('grouped') || $product->is_type('external')) {
                        throw new \DomainException('A selected product or variation is unavailable for sale.');
                    }
                    if (!$product->is_in_stock() && !$allowOutOfStock) {
                        throw new \DomainException('این کالا ناموجود است و برای فروش آن تأیید لازم است: ' . $product->get_name());
                    }
                    if (!$product->is_in_stock() && $allowOutOfStock) {
                        $saleContext = Authenticator::context();
                        if (!is_array($saleContext) || !in_array('products.update_stock', $saleContext['permissions'] ?? [], true)) {
                            throw new \DomainException('برای فروش کالای ناموجود، مجوز مدیریت موجودی لازم است.');
                        }
                    }
                    if ($product->is_in_stock()) {
                        $stockManagerId = method_exists($product, 'get_stock_managed_by_id')
                            ? (int) $product->get_stock_managed_by_id()
                            : (int) $product->get_id();
                        $stockManager = wc_get_product($stockManagerId);
                        if ($stockManager instanceof \WC_Product && $stockManager->get_manage_stock()) {
                            $requestedForManager = ($stockQuantitiesByManager[$stockManagerId] ?? 0) + $qty;
                            $availableForManager = $stockManager->get_stock_quantity();
                            if ($availableForManager !== null && $requestedForManager > (int) $availableForManager) {
                                throw new \DomainException('Insufficient shared stock for: ' . $product->get_name());
                            }
                            $stockQuantitiesByManager[$stockManagerId] = $requestedForManager;
                        } elseif (!$product->has_enough_stock($qty)) {
                            throw new \DomainException('Insufficient stock for: ' . $product->get_name());
                        }
                    }
                    $itemId = $order->add_product($product, $qty);
                    if (!$itemId) {
                        throw new \RuntimeException('Could not add a product to the sale.');
                    }
                    if (!$product->is_in_stock() && $allowOutOfStock) {
                        $item = $order->get_item($itemId);
                        if ($item) {
                            $item->add_meta_data('_vipb_out_of_stock_override', 'yes', true);
                            $item->save();
                        }
                        $outOfStockOverrides[] = $product->get_name() . ' (' . $qty . ' عدد)';
                    }
                }

                $first = sanitize_text_field((string) ($body['first_name'] ?? ''));
                $last = sanitize_text_field((string) ($body['last_name'] ?? ''));
                $phone = sanitize_text_field((string) ($body['phone'] ?? ''));
                $address1 = sanitize_text_field((string) ($body['address_1'] ?? ''));
                $city = sanitize_text_field((string) ($body['city'] ?? ''));
                $postcode = sanitize_text_field((string) ($body['postcode'] ?? ''));
                $country = strtoupper(sanitize_text_field((string) ($body['country'] ?? 'IR')));
                foreach ([$first, $last, $phone, $address1, $city, $postcode] as $field) {
                    if (strlen($field) > 120) throw new \InvalidArgumentException('Customer field is too long.');
                }
                if ($country !== '' && !preg_match('/^[A-Z]{2}$/', $country)) {
                    throw new \InvalidArgumentException('Invalid country code.');
                }
                $billing = [
                    'first_name' => $first, 'last_name' => $last, 'phone' => $phone,
                    'address_1' => $address1, 'city' => $city, 'postcode' => $postcode,
                    'country' => $country,
                ];
                if ($first !== '' || $last !== '' || $phone !== '' || $address1 !== '' || $city !== '' || $postcode !== '') {
                    $order->set_address($billing, 'billing');
                }
                if ($address1 !== '' || $city !== '' || $postcode !== '') {
                    $order->set_address($billing, 'shipping');
                }

                if ($coupon instanceof \WC_Coupon && !$order->apply_coupon($coupon)) {
                    throw new \DomainException('کد تخفیف برای این سبد خرید قابل استفاده نیست.');
                }

                $order->calculate_totals(false);
                $subtotal = (float) $order->get_subtotal();
                $rawDiscount = $body['discount'] ?? '0';
                if (!is_scalar($rawDiscount) || !is_numeric((string) $rawDiscount) || (float) $rawDiscount < 0
                    || strlen((string) $rawDiscount) > 20 || (float) $rawDiscount > $subtotal) {
                    throw new \InvalidArgumentException('Discount must be between zero and the sale subtotal.');
                }
                $discount = wc_format_decimal((string) $rawDiscount);
                if ((float) $discount > 0) {
                    $fee = new \WC_Order_Item_Fee();
                    $fee->set_name('تخفیف فروش حضوری');
                    $fee->set_amount(0 - (float) $discount);
                    $fee->set_total(0 - (float) $discount);
                    $fee->set_tax_status('none');
                    $order->add_item($fee);
                }

                $methodId = sanitize_key((string) ($body['payment_method'] ?? ''));
                $paymentTitles = ['vipb_card_reader' => 'کارت‌خوان', 'vipb_card_to_card' => 'کارت به کارت'];
                if (!isset($paymentTitles[$methodId])) {
                    throw new \InvalidArgumentException('روش پرداخت معتبر نیست.');
                }
                $order->set_payment_method($methodId);
                $order->set_payment_method_title($paymentTitles[$methodId]);
                $order->set_created_via('vip-homee-manager');
                $order->update_meta_data('_vipb_sale_channel', 'in_store');
                $ctx = Authenticator::context();
                $sellerId = (int) $ctx['user']->ID;
                $order->update_meta_data('_vipb_seller_user_id', $sellerId);
                $order->update_meta_data('_vipb_in_person_sale', 'yes');
                $order->calculate_totals(true);
                $order->save();
                if ($outOfStockOverrides) {
                    $order->add_order_note('فروش حضوری کالای ناموجود با تأیید کاربر ثبت‌کننده: ' . implode('، ', $outOfStockOverrides), false);
                }

                $paid = !empty($body['paid']);
                if ($paid) {
                    $order->payment_complete();
                } else {
                    // WooCommerce reduces stock for on-hold orders and restores it on cancellation.
                    $order->update_status('on-hold', 'فروش ثبت‌شده از اپلیکیشن VIP HOMEE Manager.');
                }

                $order = wc_get_order($order->get_id());
                if (!($order instanceof \WC_Order)) {
                    throw new \RuntimeException('Sale could not be reloaded.');
                }
                AuditLogger::log('in_person_sale_created', 'ok', $sellerId, (int) $ctx['session']['id'], [
                    'order_id' => (int) $order->get_id(), 'channel' => 'in_store',
                    'item_count' => count($rows), 'paid' => $paid,
                    'out_of_stock_override_count' => count($outOfStockOverrides),
                ]);
                if ($couponId > 0) {
                    update_post_meta($couponId, '_vipb_single_use_order_id', (int) $order->get_id());
                    delete_option($couponLock);
                }
                Cache::invalidate();
                return ApiGuard::ok([
                    'order_id' => (int) $order->get_id(),
                    'number' => (string) $order->get_order_number(),
                    'status' => (string) $order->get_status(),
                    'total' => (string) $order->get_total(),
                    'currency' => (string) $order->get_currency(),
                    'paid' => (bool) $order->is_paid(),
                ], false);
            } catch (\Throwable $e) {
                if ($couponLock !== '') {
                    delete_option($couponLock);
                }
                if ($order instanceof \WC_Order && $order->get_stock_reduced()) {
                    // Keep an auditable cancelled order and let WooCommerce restore its stock.
                    $order->update_status('cancelled', 'ثبت فروش ناموفق بود؛ موجودی توسط ووکامرس بازگردانده شد.');
                } elseif ($order instanceof \WC_Order) {
                    $order->delete(true);
                }
                if ($e instanceof \DomainException) {
                    return new \WP_Error('vipb_sale_stock_or_product', $e->getMessage(), ['status' => 409]);
                }
                if ($e instanceof \InvalidArgumentException) {
                    return new \WP_Error('vipb_invalid_sale', $e->getMessage(), ['status' => 400]);
                }
                return new \WP_Error('vipb_sale_failed', 'The sale was not saved. No order was retained.', ['status' => 500]);
            }
        });
    }
}
