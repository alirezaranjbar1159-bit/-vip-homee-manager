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
            $search = sanitize_text_field((string) $request->get_param('search'));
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
                $args['s'] = function_exists('mb_substr') ? mb_substr($search, 0, 100) : substr($search, 0, 100);
            }
            $result = wc_get_products($args);
            $items = [];
            foreach ($result->products as $product) {
                if ($product instanceof \WC_Product) {
                    $items[] = self::present($product);
                }
            }
            return ApiGuard::ok([
                'items' => $items,
                'pagination' => ['page' => $page, 'per_page' => $per_page, 'total' => (int) $result->total, 'total_pages' => (int) $result->max_num_pages],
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


    public static function update_variation(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $parent = self::find((int) $request->get_param('id'));
            $variation_id = absint($request->get_param('variation_id'));
            if (!$parent || !$parent->is_type('variable')) return new \WP_Error('vipb_not_variable', 'Variable product not found.', ['status' => 404]);
            $variation = wc_get_product($variation_id);
            if (!$variation instanceof \WC_Product_Variation || (int) $variation->get_parent_id() !== (int) $parent->get_id()) {
                return new \WP_Error('vipb_variation_not_found', 'Variation does not belong to this product.', ['status' => 404]);
            }
            $updated = [];
            if ($request->has_param('regular_price')) {
                $raw = $request->get_param('regular_price');
                if (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20) return new \WP_Error('vipb_invalid_price', 'Invalid variation regular price.', ['status' => 400]);
                $variation->set_regular_price(wc_format_decimal((string) $raw));
                if ($variation->get_sale_price() !== '' && (float) $variation->get_sale_price() >= (float) $variation->get_regular_price()) $variation->set_sale_price('');
                $updated[] = 'regular_price';
            }
            if ($request->has_param('sale_price')) {
                $raw = $request->get_param('sale_price');
                if ($raw === '' || $raw === null) $variation->set_sale_price('');
                elseif (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20 || (float) $raw >= (float) $variation->get_regular_price()) return new \WP_Error('vipb_invalid_sale_price', 'Variation sale price must be lower than regular price.', ['status' => 400]);
                else $variation->set_sale_price(wc_format_decimal((string) $raw));
                $updated[] = 'sale_price';
            }
            if ($request->has_param('stock_quantity')) {
                $raw = $request->get_param('stock_quantity');
                if (!is_numeric((string) $raw) || (string) $raw === '' || (float) $raw < 0 || floor((float) $raw) !== (float) $raw || (float) $raw > 100000000) return new \WP_Error('vipb_invalid_stock', 'Stock must be a non-negative whole number.', ['status' => 400]);
                $variation->set_manage_stock(true);
                $variation->set_stock_quantity((int) $raw);
                $variation->set_stock_status((int) $raw > 0 ? 'instock' : 'outofstock');
                $updated[] = 'stock_quantity';
            }
            if (!$updated) return new \WP_Error('vipb_empty_update', 'No supported variation fields supplied.', ['status' => 400]);
            $variation->save();
            \WC_Product_Variable::sync($parent->get_id());
            wc_delete_product_transients($parent->get_id());
            self::audit('product_variation_updated', $parent, ['variation_id' => $variation_id, 'updated_fields' => $updated]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($parent, true), 'updated' => $updated], false);
        });
    }

    public static function update_variation_price(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $parent = self::find((int) $request->get_param('id'));
            $variation_id = absint($request->get_param('variation_id'));
            if (!$parent || !$parent->is_type('variable')) return new \WP_Error('vipb_not_variable', 'Variable product not found.', ['status' => 404]);
            $variation = wc_get_product($variation_id);
            if (!$variation instanceof \WC_Product_Variation || (int) $variation->get_parent_id() !== (int) $parent->get_id()) {
                return new \WP_Error('vipb_variation_not_found', 'Variation does not belong to this product.', ['status' => 404]);
            }
            $updated = [];
            if ($request->has_param('regular_price')) {
                $raw = $request->get_param('regular_price');
                if (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20) return new \WP_Error('vipb_invalid_price', 'Invalid variation regular price.', ['status' => 400]);
                $variation->set_regular_price(wc_format_decimal((string) $raw));
                if ($variation->get_sale_price() !== '' && (float) $variation->get_sale_price() >= (float) $variation->get_regular_price()) $variation->set_sale_price('');
                $updated[] = 'regular_price';
            }
            if ($request->has_param('sale_price')) {
                $raw = $request->get_param('sale_price');
                if ($raw === '' || $raw === null) $variation->set_sale_price('');
                elseif (!is_scalar($raw) || !is_numeric((string) $raw) || (float) $raw < 0 || strlen((string) $raw) > 20 || (float) $raw >= (float) $variation->get_regular_price()) return new \WP_Error('vipb_invalid_sale_price', 'Variation sale price must be lower than regular price.', ['status' => 400]);
                else $variation->set_sale_price(wc_format_decimal((string) $raw));
                $updated[] = 'sale_price';
            }
            if (!$updated) return new \WP_Error('vipb_empty_update', 'No variation price fields supplied.', ['status' => 400]);
            $variation->save();
            \WC_Product_Variable::sync($parent->get_id());
            wc_delete_product_transients($parent->get_id());
            self::audit('product_variation_price_updated', $parent, ['variation_id' => $variation_id, 'updated_fields' => $updated]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($parent, true), 'updated' => $updated], false);
        });
    }

    public static function update_variation_stock(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $parent = self::find((int) $request->get_param('id'));
            $variation_id = absint($request->get_param('variation_id'));
            if (!$parent || !$parent->is_type('variable')) return new \WP_Error('vipb_not_variable', 'Variable product not found.', ['status' => 404]);
            $variation = wc_get_product($variation_id);
            if (!$variation instanceof \WC_Product_Variation || (int) $variation->get_parent_id() !== (int) $parent->get_id()) {
                return new \WP_Error('vipb_variation_not_found', 'Variation does not belong to this product.', ['status' => 404]);
            }
            $raw = $request->get_param('stock_quantity');
            if (!is_numeric((string) $raw) || (string) $raw === '' || (float) $raw < 0 || floor((float) $raw) !== (float) $raw || (float) $raw > 100000000) {
                return new \WP_Error('vipb_invalid_stock', 'Stock must be a non-negative whole number.', ['status' => 400]);
            }
            $before = $variation->get_stock_quantity();
            $variation->set_manage_stock(true);
            $variation->set_stock_quantity((int) $raw);
            $variation->set_stock_status((int) $raw > 0 ? 'instock' : 'outofstock');
            $variation->save();
            \WC_Product_Variable::sync($parent->get_id());
            wc_delete_product_transients($parent->get_id());
            self::audit('product_variation_stock_updated', $parent, ['variation_id' => $variation_id, 'from' => $before, 'to' => (int) $raw]);
            Cache::invalidate();
            return ApiGuard::ok(['product' => self::present($parent, true), 'updated' => ['stock_quantity']], false);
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
            'image_url' => $p->get_image_id() ? esc_url_raw(wp_get_attachment_image_url($p->get_image_id(), 'woocommerce_thumbnail') ?: '') : '',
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
                    $label = wc_attribute_label(str_replace('attribute_', '', $key), $p);
                    $attrs[] = sanitize_text_field($label . ': ' . $value);
                }
$variation_stock = $variation->get_stock_quantity();
                $variation_manages_stock = (bool) $variation->get_manage_stock();
                if ($variation_stock === null && !$variation_manages_stock && $p->get_manage_stock()) {
                    $variation_stock = $p->get_stock_quantity();
                }
                $data['variations'][] = [
                    'id' => (int) $variation->get_id(), 'sku' => sanitize_text_field($variation->get_sku()),
                    'attributes' => $attrs, 'regular_price' => (string) $variation->get_regular_price(),
                    'sale_price' => (string) $variation->get_sale_price(), 'price' => (string) $variation->get_price(),
                    'stock_quantity' => $variation_stock !== null ? (int) $variation_stock : null,
                    'stock_status' => sanitize_key($variation->get_stock_status()), 'manage_stock' => $variation_manages_stock,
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
