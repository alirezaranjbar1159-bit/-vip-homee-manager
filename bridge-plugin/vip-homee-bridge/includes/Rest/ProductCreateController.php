<?php
namespace VipHomee\\Bridge\\Rest;

use VipHomee\\Bridge\\Auth\\Authenticator;
use VipHomee\\Bridge\\Core\\Cache;
use VipHomee\\Bridge\\Audit\\AuditLogger;

defined('ABSPATH') || exit;

/** Creates WooCommerce simple and variable products from the Manager app. */
final class ProductCreateController
{
    public static function create(\\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            if (!function_exists('wc_get_product')) {
                return new \\WP_Error('vipb_woocommerce_required', 'ووکامرس فعال نیست.', ['status' => 503]);
            }
            $name = sanitize_text_field((string) $request->get_param('name'));
            $type = sanitize_key((string) ($request->get_param('type') ?: 'simple'));
            $status = sanitize_key((string) ($request->get_param('status') ?: 'draft'));
            if ($name === '' || !in_array($type, ['simple', 'variable'], true) ||
                !in_array($status, ['draft', 'publish'], true)) {
                return new \\WP_Error('vipb_invalid_product', 'نام، نوع یا وضعیت محصول معتبر نیست.', ['status' => 400]);
            }
            $office_code = sanitize_text_field((string) $request->get_param('office_code'));
            $office_code = function_exists('mb_substr') ? mb_substr($office_code, 0, 64) : substr($office_code, 0, 64);
            global $wpdb;
            if ($office_code !== '') {
                $duplicate = (int) $wpdb->get_var($wpdb->prepare(
                    "SELECT post_id FROM {$wpdb->postmeta} WHERE meta_key = %s AND meta_value = %s LIMIT 1",
                    '_vipb_office_code', $office_code
                ));
                if ($duplicate > 0) return new \\WP_Error('vipb_duplicate_office_code', 'این کد دفتر قبلاً برای کالای دیگری ثبت شده است.', ['status' => 409]);
            }
            $sku = sanitize_text_field((string) $request->get_param('sku'));
            if ($sku !== '' && wc_get_product_id_by_sku($sku)) {
                return new \\WP_Error('vipb_duplicate_sku', 'شناسه کالا تکراری است.', ['status' => 409]);
            }

            try {
                if ($type === 'simple') {
                    $product = new \\WC_Product_Simple();
                    $regular = self::price($request->get_param('regular_price'), 'قیمت عادی');
                    $sale_raw = $request->get_param('sale_price');
                    $sale = ($sale_raw === '' || $sale_raw === null) ? '' : self::price($sale_raw, 'قیمت ویژه');
                    if ($sale !== '' && (float) $sale >= (float) $regular) {
                        return new \\WP_Error('vipb_invalid_sale_price', 'قیمت ویژه باید کمتر از قیمت عادی باشد.', ['status' => 400]);
                    }
                    $product->set_regular_price($regular);
                    $product->set_sale_price($sale);
                    $stock = self::stock($request->get_param('stock_quantity'));
                    $product->set_manage_stock(true);
                    $product->set_stock_quantity($stock);
                    $product->set_stock_status($stock > 0 ? 'instock' : 'outofstock');
                } else {
                    $product = new \\WC_Product_Variable();
                    $attributes_input = $request->get_param('attributes');
                    if (!is_array($attributes_input) || !$attributes_input) {
                        return new \\WP_Error('vipb_attributes_required', 'برای کالای متغیر حداقل یک ویژگی مانند سایز وارد کنید.', ['status' => 400]);
                    }
                    $attributes = [];
                    $attribute_names = [];
                    foreach ($attributes_input as $index => $item) {
                        if (!is_array($item)) continue;
                        $label = sanitize_text_field((string) ($item['name'] ?? ''));
                        $options = isset($item['options']) && is_array($item['options']) ? array_values(array_filter(array_map('sanitize_text_field', $item['options']))) : [];
                        if ($label === '' || !$options) continue;
                        $attribute = new \\WC_Product_Attribute();
                        $attribute->set_id(0);
                        $attribute->set_name($label);
                        $attribute->set_options($options);
                        $attribute->set_position((int) $index);
                        $attribute->set_visible(true);
                        $attribute->set_variation(true);
                        $attributes[] = $attribute;
                        $attribute_names[] = $label;
                    }
                    if (!$attributes) return new \\WP_Error('vipb_attributes_required', 'نام ویژگی و گزینه‌های آن را وارد کنید.', ['status' => 400]);
                    $product->set_attributes($attributes);
                }
                $product->set_name($name);
                $product->set_status($status);
                if ($sku !== '') $product->set_sku($sku);
                $product_id = $product->save();
                if (!$product_id) return new \\WP_Error('vipb_product_create_failed', 'ذخیره محصول ناموفق بود.', ['status' => 500]);
                if ($office_code !== '') update_post_meta($product_id, '_vipb_office_code', $office_code);

                if ($type === 'variable') {
                    $attribute_names = array_map(static function ($a) { return $a->get_name(); }, $attributes);
                    $rows = $request->get_param('variations');
                    if (!is_array($rows) || !$rows) {
                        wp_delete_post($product_id, true);
                        return new \\WP_Error('vipb_variations_required', 'برای محصول متغیر حداقل یک مدل/سایز تعریف کنید.', ['status' => 400]);
                    }
                    foreach ($rows as $row) {
                        if (!is_array($row) || !is_array($row['attributes'] ?? null)) continue;
                        $variation_attributes = [];
                        foreach ($attribute_names as $attribute_name) {
                            $value = sanitize_text_field((string) ($row['attributes'][$attribute_name] ?? ''));
                            if ($value === '') continue 2;
                            $variation_attributes[$attribute_name] = $value;
                        }
                        $variation = new \\WC_Product_Variation();
                        $variation->set_parent_id($product_id);
                        $variation->set_attributes($variation_attributes);
                        $regular = self::price($row['regular_price'] ?? null, 'قیمت مدل');
                        $sale_raw = $row['sale_price'] ?? '';
                        $sale = ($sale_raw === '' || $sale_raw === null) ? '' : self::price($sale_raw, 'قیمت ویژه مدل');
                        if ($sale !== '' && (float) $sale >= (float) $regular) {
                            wp_delete_post($product_id, true);
                            return new \\WP_Error('vipb_invalid_sale_price', 'قیمت ویژه هر مدل باید کمتر از قیمت عادی باشد.', ['status' => 400]);
                        }
                        $variation->set_regular_price($regular);
                        $variation->set_sale_price($sale);
                        $variation->set_manage_stock(true);
                        $quantity = self::stock($row['stock_quantity'] ?? 0);
                        $variation->set_stock_quantity($quantity);
                        $variation->set_stock_status($quantity > 0 ? 'instock' : 'outofstock');
                        $variation->save();
                    }
                    \\WC_Product_Variable::sync($product_id);
                    wc_delete_product_transients($product_id);
                }
                $saved = wc_get_product($product_id);
                $ctx = Authenticator::context();
                AuditLogger::log('product_created', 'ok', (int) $ctx['user']->ID, (int) $ctx['session']['id'],
                    ['product_id' => (int) $product_id, 'type' => $type, 'office_code' => $office_code]);
                Cache::invalidate();
                return ApiGuard::ok(['product' => self::present($saved, true)], false);
            } catch (\\InvalidArgumentException $e) {
                return new \\WP_Error('vipb_invalid_product_input', $e->getMessage(), ['status' => 400]);
            } catch (\\Throwable $e) {
                if (!empty($product_id)) wp_delete_post((int) $product_id, true);
                return new \\WP_Error('vipb_product_create_failed', 'ثبت محصول انجام نشد. ورودی‌ها را بررسی کنید.', ['status' => 500]);
            }
        });
    }

    private static function price($raw, string $label): string
    {
        if (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20) {
            throw new \\InvalidArgumentException($label . ' معتبر نیست.');
        }
        return wc_format_decimal((string) $raw);
    }

    private static function stock($raw): int
    {
        if (!is_numeric((string) $raw) || (string) $raw === '' || (float) $raw < 0 ||
            floor((float) $raw) !== (float) $raw || (float) $raw > 100000000) {
            throw new \\InvalidArgumentException('موجودی باید عدد صحیح و غیرمنفی باشد.');
        }
        return (int) $raw;
    }

    private static function present(\\WC_Product $p, bool $include_variations = false): array
    {
        $data = [
            'id' => (int) $p->get_id(), 'name' => sanitize_text_field($p->get_name()),
            'sku' => sanitize_text_field($p->get_sku()), 'type' => sanitize_key($p->get_type()),
            'status' => sanitize_key($p->get_status()), 'regular_price' => (string) $p->get_regular_price(),
            'sale_price' => (string) $p->get_sale_price(), 'price' => (string) $p->get_price(),
            'currency' => get_woocommerce_currency(), 'stock_quantity' => $p->get_stock_quantity(),
            'stock_status' => sanitize_key($p->get_stock_status()), 'manage_stock' => (bool) $p->get_manage_stock(),
            'image_url' => $p->get_image_id() ? esc_url_raw((string) wp_get_attachment_image_url($p->get_image_id(), 'woocommerce_thumbnail')) : '',
            'office_code' => sanitize_text_field((string) $p->get_meta('_vipb_office_code', true)),
            'variations' => [],
        ];
        if ($include_variations && $p->is_type('variable')) {
            foreach ($p->get_children() as $id) {
                $v = wc_get_product($id);
                if (!$v instanceof \\WC_Product_Variation) continue;
                $labels = [];
                foreach ($v->get_attributes() as $key => $value) $labels[] = sanitize_text_field($key . ': ' . $value);
                $data['variations'][] = [
                    'id' => (int) $v->get_id(), 'attributes' => $labels, 'sku' => sanitize_text_field($v->get_sku()),
                    'regular_price' => (string) $v->get_regular_price(), 'sale_price' => (string) $v->get_sale_price(),
                    'price' => (string) $v->get_price(), 'stock_quantity' => $v->get_stock_quantity(),
                    'stock_status' => sanitize_key($v->get_stock_status()), 'manage_stock' => (bool) $v->get_manage_stock(),
                ];
            }
        }
        return $data;
    }
}
