<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Core\Cache;
use VipHomee\Bridge\Audit\AuditLogger;

defined('ABSPATH') || exit;

/** Stage 4 product API. Every mutation is permission-checked and wrapped by ReadOnlyGuard in Routes. */
final class ProductsController
{
    const MAX_PER_PAGE = 50;

    public static function index(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $page = max(1, min(10000, absint($request->get_param('page') ?: 1)));
            $per_page = max(1, min(self::MAX_PER_PAGE, absint($request->get_param('per_page') ?: 20)));
            $raw_search = sanitize_text_field((string) $request->get_param('search'));
            $search = function_exists('mb_substr') ? mb_substr($raw_search, 0, 100) : substr($raw_search, 0, 100);
            $args = [
                'status' => ['publish', 'private', 'draft'],
                'limit' => $per_page,
                'page' => $page,
                'paginate' => true,
                'orderby' => 'date',
                'order' => 'DESC',
                'return' => 'objects',
            ];
            if ($search !== '') {
                // Search only product titles and SKUs; do not match descriptions or page content.
                global $wpdb;
                $like = '%' . $wpdb->esc_like($search) . '%';
                $from_where = "FROM {$wpdb->posts} AS p
                    LEFT JOIN {$wpdb->postmeta} AS sku
                        ON sku.post_id = p.ID AND sku.meta_key = '_sku'
                    LEFT JOIN {$wpdb->postmeta} AS office_code
                        ON office_code.post_id = p.ID AND office_code.meta_key = '_vipb_office_code'
                    WHERE p.post_type = 'product'
                        AND p.post_status IN ('publish', 'private', 'draft')
                        AND (p.post_title LIKE %s OR sku.meta_value LIKE %s OR office_code.meta_value LIKE %s)";
                $total = (int) $wpdb->get_var($wpdb->prepare(
                    "SELECT COUNT(DISTINCT p.ID) {$from_where}",
                    $like,
                    $like,
                    $like
                ));
                $ids = $wpdb->get_col($wpdb->prepare(
                    "SELECT DISTINCT p.ID {$from_where}
                     ORDER BY p.post_date DESC, p.ID DESC
                     LIMIT %d OFFSET %d",
                    $like,
                    $like,
                    $like,
                    $per_page,
                    ($page - 1) * $per_page
                ));
                $products = [];
                foreach ($ids as $id) {
                    $product = wc_get_product((int) $id);
                    if ($product instanceof \WC_Product) {
                        $products[] = $product;
                    }
                }
                $total_pages = (int) ceil($total / $per_page);
            } else {
                $result = wc_get_products($args);
                $products = $result->products;
                $total = (int) $result->total;
                $total_pages = (int) $result->max_num_pages;
            }

            $items = [];
            foreach ($products as $product) {
                if ($product instanceof \WC_Product) {
                    $items[] = self::present($product);
                }
            }
            return ApiGuard::ok([
                'items' => $items,
                'pagination' => ['page' => $page, 'per_page' => $per_page, 'total' => $total, 'total_pages' => $total_pages],
            ], false);
        });
    }

    public static function show(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product) return new \WP_Error('vipb_not_found', 'Product not found.', ['status' => 404]);
            return ApiGuard::ok(['product' => self::present($product, true)], false);
        });
    }

    public static function variations(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product || !$product->is_type('variable')) {
                return new \WP_Error('vipb_not_variable', 'این محصول تنوع قابل انتخاب ندارد.', ['status' => 400]);
            }
            $items = [];
            foreach ($product->get_children() as $variation_id) {
                $variation = wc_get_product((int) $variation_id);
                if (!($variation instanceof \WC_Product_Variation) || !$variation->variation_is_visible()) {
                    continue;
                }
                $labels = [];
                foreach ($variation->get_attributes() as $key => $value) {
                    $label = function_exists('wc_attribute_label') ? wc_attribute_label($key, $product) : $key;
                    $display = (string) $value;
                    if (taxonomy_exists($key)) {
                        $term = get_term_by('slug', (string) $value, $key);
                        if ($term && !is_wp_error($term)) {
                            $display = (string) $term->name;
                        }
                    }
                    $labels[] = sanitize_text_field($label . ': ' . $display);
                }
                $stockManagerId = method_exists($variation, 'get_stock_managed_by_id')
                    ? (int) $variation->get_stock_managed_by_id()
                    : (int) $variation->get_id();
                $stockManager = $stockManagerId === (int) $variation->get_id()
                    ? $variation
                    : wc_get_product($stockManagerId);
                $stockQuantity = $stockManager instanceof \WC_Product ? $stockManager->get_stock_quantity() : $variation->get_stock_quantity();
                $items[] = [
                    'id' => (int) $variation->get_id(),
                    'parent_id' => (int) $product->get_id(),
                    'name' => sanitize_text_field($product->get_name() . ' — ' . implode(' / ', $labels)),
                    'price' => (string) $variation->get_price(),
                    'currency' => get_woocommerce_currency(),
                    'stock_quantity' => $stockQuantity !== null ? (int) $stockQuantity : null,
                    'manage_stock' => $variation->get_manage_stock() === true,
                    'stock_source' => $stockManagerId === (int) $variation->get_id() ? 'variation' : 'parent',
                    'stock_status' => sanitize_key($variation->get_stock_status()),
                    'type' => 'variation',
                    'status' => $variation->variation_is_active() && $variation->variation_is_visible() ? 'publish' : 'private',
                    'attributes' => $variation->get_attributes(),
                ];
            }
            return ApiGuard::ok(['items' => $items], false);
        });
    }

    public static function update_price(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product) return new \WP_Error('vipb_not_found', 'Product not found.', ['status' => 404]);
            if ($product->is_type('variable')) {
                return new \WP_Error('vipb_variable_price_unsupported', 'Edit variation prices individually; the parent price is read-only.', ['status' => 400]);
            }
            $raw = $request->get_param('regular_price');
            if (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20) {
                return new \WP_Error('vipb_invalid_price', 'Invalid product price.', ['status' => 400]);
            }
            $before = (string) $product->get_regular_price();
            $price = wc_format_decimal((string) $raw);
            $product->set_regular_price($price);
            $sale = (string) $product->get_sale_price();
            if ($sale !== '' && (float) $sale > (float) $price) $product->set_sale_price('');
            $product->save();
            self::audit('product_price_updated', $product, ['from' => $before, 'to' => $price]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($product), 'updated' => 'price'], false);
        });
    }

    public static function update_sale_price(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product) return new \WP_Error('vipb_not_found', 'Product not found.', ['status' => 404]);
            if ($product->is_type('variable')) return new \WP_Error('vipb_variable_price_unsupported', 'Edit variation prices individually.', ['status' => 400]);
            $raw = $request->get_param('sale_price');
            $before = (string) $product->get_sale_price();
            if ($raw === '' || $raw === null) {
                $sale = '';
            } elseif (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 ||
                strlen((string) $raw) > 20 || (float) $raw >= (float) $product->get_regular_price()) {
                return new \WP_Error('vipb_invalid_sale_price', 'Sale price must be lower than regular price.', ['status' => 400]);
            } else {
                $sale = wc_format_decimal((string) $raw);
            }
            $product->set_sale_price($sale);
            $product->save();
            self::audit('product_sale_price_updated', $product, ['from' => $before, 'to' => $sale]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($product), 'updated' => 'sale_price'], false);
        });
    }

    public static function update_stock(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product) return new \WP_Error('vipb_not_found', 'Product not found.', ['status' => 404]);
            $raw = $request->get_param('stock_quantity');
            if (!is_numeric((string) $raw) || (string) $raw === '' || (float) $raw < 0 || floor((float) $raw) !== (float) $raw || (float) $raw > 100000000) {
                return new \WP_Error('vipb_invalid_stock', 'Stock must be a non-negative whole number.', ['status' => 400]);
            }
            $before = $product->get_stock_quantity();
            $product->set_manage_stock(true);
            $product->set_stock_quantity((int) $raw);
            $product->set_stock_status((int) $raw > 0 ? 'instock' : 'outofstock');
            $product->save();
            self::audit('product_stock_updated', $product, ['from' => $before, 'to' => (int) $raw]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($product), 'updated' => 'stock'], false);
        });
    }

    public static function update_variation_price(\WP_REST_Request $request)
    {
        return self::mutate_variation($request, ['regular_price', 'sale_price']);
    }

    public static function update_variation_stock(\WP_REST_Request $request)
    {
        return self::mutate_variation($request, ['stock_quantity']);
    }

    private static function mutate_variation(\WP_REST_Request $request, array $allowed_fields)
    {
        return ApiGuard::run($request, static function () use ($request, $allowed_fields) {
            $parent = self::find((int) $request->get_param('id'));
            $variation_id = absint($request->get_param('variation_id'));
            if (!$parent || !$parent->is_type('variable')) return new \WP_Error('vipb_not_variable', 'Variable product not found.', ['status' => 404]);
            $variation = wc_get_product($variation_id);
            if (!$variation instanceof \WC_Product_Variation || (int) $variation->get_parent_id() !== (int) $parent->get_id()) {
                return new \WP_Error('vipb_variation_not_found', 'Variation does not belong to this product.', ['status' => 404]);
            }
            $updated = [];
            if (in_array('regular_price', $allowed_fields, true) && $request->has_param('regular_price')) {
                $raw = $request->get_param('regular_price');
                if (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20) return new \WP_Error('vipb_invalid_price', 'Invalid variation regular price.', ['status' => 400]);
                $variation->set_regular_price(wc_format_decimal((string) $raw));
                if ($variation->get_sale_price() !== '' && (float) $variation->get_sale_price() >= (float) $variation->get_regular_price()) $variation->set_sale_price('');
                $updated[] = 'regular_price';
            }
            if (in_array('sale_price', $allowed_fields, true) && $request->has_param('sale_price')) {
                $raw = $request->get_param('sale_price');
                if ($raw === '' || $raw === null) $variation->set_sale_price('');
                elseif (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20 || (float) $raw >= (float) $variation->get_regular_price()) return new \WP_Error('vipb_invalid_sale_price', 'Variation sale price must be lower than regular price.', ['status' => 400]);
                else $variation->set_sale_price(wc_format_decimal((string) $raw));
                $updated[] = 'sale_price';
            }
            if (in_array('stock_quantity', $allowed_fields, true) && $request->has_param('stock_quantity')) {
                $raw = $request->get_param('stock_quantity');
                if (!is_numeric((string) $raw) || (string) $raw === '' || (float) $raw < 0 || floor((float) $raw) !== (float) $raw || (float) $raw > 100000000) return new \WP_Error('vipb_invalid_stock', 'Stock must be a non-negative whole number.', ['status' => 400]);
                $variation->set_manage_stock(true);
                $variation->set_stock_quantity((int) $raw);
                $variation->set_stock_status((int) $raw > 0 ? 'instock' : 'outofstock');
                $updated[] = 'stock_quantity';
            }
            if (!$updated) return new \WP_Error('vipb_empty_update', 'No supported variation fields supplied.', ['status' => 400]);
            $variation->save();
            WC_Product_Variable::sync($parent->get_id());
            wc_delete_product_transients($parent->get_id());
            self::audit('product_variation_updated', $parent, ['variation_id' => $variation_id, 'updated_fields' => $updated]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($parent, true), 'updated' => $updated], false);
        });
    }

    public static function update_office_code(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product) return new \WP_Error('vipb_not_found', 'Product not found.', ['status' => 404]);
            $raw = $request->get_param('office_code');
            if (!is_scalar($raw)) return new \WP_Error('vipb_invalid_office_code', 'Invalid office product code.', ['status' => 400]);
            $code = sanitize_text_field(trim((string) $raw));
            if (function_exists('mb_substr')) $code = mb_substr($code, 0, 64);
            else $code = substr($code, 0, 64);
            global $wpdb;
            if ($code !== '') {
                $duplicate = (int) $wpdb->get_var($wpdb->prepare(
                    "SELECT post_id FROM {$wpdb->postmeta}
                     WHERE meta_key = %s AND meta_value = %s AND post_id <> %d
                     LIMIT 1",
                    '_vipb_office_code', $code, (int) $product->get_id()
                ));
                if ($duplicate > 0) return new \WP_Error('vipb_duplicate_office_code', 'This office code is already assigned to another product.', ['status' => 409]);
                update_post_meta($product->get_id(), '_vipb_office_code', $code);
            } else {
                delete_post_meta($product->get_id(), '_vipb_office_code');
            }
            self::audit('product_office_code_updated', $product, ['office_code' => $code]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($product), 'updated' => 'office_code'], false);
        });
    }

    public static function delete_product(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product) return new \WP_Error('vipb_not_found', 'محصول پیدا نشد.', ['status' => 404]);
            $product_id = (int) $product->get_id();
            $name = sanitize_text_field($product->get_name());
            $ctx = Authenticator::context();
            if (!wp_trash_post($product_id)) {
                return new \WP_Error('vipb_product_delete_failed', 'حذف محصول انجام نشد.', ['status' => 500]);
            }
            AuditLogger::log('product_trashed', 'ok', (int) $ctx['user']->ID, (int) $ctx['session']['id'],
                ['product_id' => $product_id, 'name' => $name]);
            Cache::invalidate();
            return ApiGuard::ok(['deleted' => true, 'product_id' => $product_id], false);
        });
    }

    public static function update_status(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $product = self::find((int) $request->get_param('id'));
            if (!$product) return new \WP_Error('vipb_not_found', 'Product not found.', ['status' => 404]);
            $status = sanitize_key((string) $request->get_param('status'));
            if (!in_array($status, ['publish', 'draft', 'private'], true)) {
                return new \WP_Error('vipb_invalid_status', 'Invalid product status.', ['status' => 400]);
            }
            $before = $product->get_status();
            $product->set_status($status);
            $product->save();
            self::audit('product_status_updated', $product, ['from' => $before, 'to' => $status]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($product), 'updated' => 'status'], false);
        });
    }

    private static function find(int $id)
    {
        if ($id < 1 || !function_exists('wc_get_product')) return null;
        $product = wc_get_product($id);
        return $product instanceof \WC_Product && !$product->is_type('variation') ? $product : null;
    }

    private static function present(\WC_Product $p, bool $include_variations = false): array
    {
        $data = [
            'id' => (int) $p->get_id(),
            'name' => sanitize_text_field($p->get_name()),
            'sku' => sanitize_text_field($p->get_sku()),
            'type' => sanitize_key($p->get_type()),
            'status' => sanitize_key($p->get_status()),
            'regular_price' => (string) $p->get_regular_price(),
            'sale_price' => (string) $p->get_sale_price(),
            'price' => (string) $p->get_price(),
            'currency' => get_woocommerce_currency(),
            'stock_quantity' => $p->get_stock_quantity() !== null
                ? (int) $p->get_stock_quantity()
                : (is_numeric($p->get_meta('_stock', true)) ? (int) $p->get_meta('_stock', true) : null),
            'stock_status' => sanitize_key($p->get_stock_status()),
            'manage_stock' => (bool) $p->get_manage_stock(),
            'permalink' => esc_url_raw($p->get_permalink()),
            // WooCommerce thumbnail URL; empty string when the product has no featured image.
            'image_url' => $p->get_image_id() ? esc_url_raw((string) wp_get_attachment_image_url($p->get_image_id(), 'woocommerce_thumbnail')) : '',
            'office_code' => sanitize_text_field((string) $p->get_meta('_vipb_office_code', true)),
        ];
        if ($include_variations && $p->is_type('variable')) {
            $data['attributes'] = [];
            foreach ($p->get_attributes() as $attribute) {
                if ($attribute instanceof \WC_Product_Attribute) {
                    $data['attributes'][] = ['name' => sanitize_text_field(wc_attribute_label($attribute->get_name())), 'options' => array_map('sanitize_text_field', $attribute->get_options())];
                }
            }
            $data['variations'] = [];
            foreach ($p->get_children() as $variation_id) {
                $variation = wc_get_product($variation_id);
                if (!$variation instanceof \WC_Product_Variation) continue;
                $attrs = [];
                foreach ($variation->get_attributes() as $key => $value) {
                    $attribute_name = str_replace('attribute_', '', $key);
                    $label = wc_attribute_label($attribute_name, $p);
                    $display_value = $value;
                    if (taxonomy_exists($attribute_name)) {
                        $term = get_term_by('slug', $value, $attribute_name);
                        if ($term && !is_wp_error($term)) $display_value = $term->name;
                    }
                    $attrs[] = sanitize_text_field($label . ': ' . $display_value);
                }
                $stock_manager_id = method_exists($variation, 'get_stock_managed_by_id')
                    ? (int) $variation->get_stock_managed_by_id()
                    : (int) $variation->get_id();
                $stock_manager = $stock_manager_id === (int) $variation->get_id()
                    ? $variation
                    : wc_get_product($stock_manager_id);
                $stock_quantity = $stock_manager instanceof \WC_Product
                    ? $stock_manager->get_stock_quantity()
                    : $variation->get_stock_quantity();
                $manage_stock = (bool) $variation->get_manage_stock();
                $data['variations'][] = [
                    'id' => (int) $variation->get_id(), 'sku' => sanitize_text_field($variation->get_sku()),
                    'attributes' => $attrs, 'regular_price' => (string) $variation->get_regular_price(),
                    'sale_price' => (string) $variation->get_sale_price(), 'price' => (string) $variation->get_price(),
                    'stock_quantity' => $stock_quantity !== null ? (int) $stock_quantity : null,
                    'stock_status' => sanitize_key($variation->get_stock_status()), 'manage_stock' => $variation->get_manage_stock() === true,
                    'stock_source' => $stock_manager_id === (int) $variation->get_id() ? 'variation' : 'parent',
                ];
            }
        }
        return $data;
    }

    private static function audit(string $action, \WC_Product $product, array $details): void
    {
        $ctx = Authenticator::context();
        AuditLogger::log($action, 'ok', (int) $ctx['user']->ID, (int) $ctx['session']['id'],
            ['product_id' => (int) $product->get_id()] + $details);
    }
}
