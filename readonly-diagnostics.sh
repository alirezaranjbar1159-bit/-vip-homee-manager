#!/usr/bin/env bash
# READ-ONLY diagnostics for the guest-order count issue. Run on the server in the WordPress root.
# Uses only: wp plugin get, wp option get, grep, SELECT queries, and a wp eval that only READS.
# Nothing here writes to orders, customers, options or files.
set -u
EMAIL="${1:-info@halsho.ir}"
WP="wp"

echo "== 1) Plugin installed/active + version"
$WP plugin get vip-homee-bridge --fields=name,status,version

echo; echo "== 2) Does the deployed code contain the PR #6 guest logic? (count of matches; 0 = OLD code)"
PLUG="$($WP plugin path vip-homee-bridge --dir)"
grep -c "guest_email_orders_count" "$PLUG/includes/Rest/CustomersController.php"

echo; echo "== 3) HPOS enabled? (yes = HPOS tables, no = legacy posts)"
$WP option get woocommerce_custom_orders_table_enabled

echo; echo "== 4) The customer account for $EMAIL"
$WP user list --search="$EMAIL" --fields=ID,user_email,roles --format=table

echo; echo "== 5) Orders with that billing email (all statuses incl. trash/draft) - READ ONLY"
$WP eval '
$email = strtolower(trim("'"$EMAIL"'"));
$statuses = array_merge(array_keys(wc_get_order_statuses()), ["trash", "wc-checkout-draft"]);
$orders = wc_get_orders(["limit" => -1, "status" => $statuses, "billing_email" => $email, "type" => "shop_order"]);
printf("matched by exact billing_email: %d\n", count($orders));
foreach ($orders as $o) {
    printf("  #%d status=%s customer_id=%d type=%s billing_email=[%s] created=%s\n",
        $o->get_id(), $o->get_status(), $o->get_customer_id(), $o->get_type(),
        $o->get_billing_email(), $o->get_date_created() ? $o->get_date_created()->date("c") : "-");
}
'

echo; echo "== 6) Near-miss search (typos / different spelling), HPOS table - SELECT only"
P="$($WP db prefix)"
$WP db query "SELECT o.id, o.status, o.customer_id, o.type, a.email FROM ${P}wc_orders o JOIN ${P}wc_order_addresses a ON a.order_id=o.id AND a.address_type='billing' WHERE a.email LIKE '%halsho%' ORDER BY o.id DESC LIMIT 20" 2>&1 | head -30
echo "(If HPOS is OFF, step 6 errors out - use the legacy query below.)"
$WP db query "SELECT p.ID, p.post_status, pm.meta_value AS billing_email FROM ${P}posts p JOIN ${P}postmeta pm ON pm.post_id=p.ID AND pm.meta_key='_billing_email' WHERE p.post_type='shop_order' AND pm.meta_value LIKE '%halsho%' ORDER BY p.ID DESC LIMIT 20" 2>&1 | head -30
