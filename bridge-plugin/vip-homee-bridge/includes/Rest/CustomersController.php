<?php
namespace VipHomee\Bridge\Rest;
defined('ABSPATH') || exit;
/** Stage 5 read-only customer directory and customer order history. */
final class CustomersController
{
    const MAX_PER_PAGE = 50;
    public static function index(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            if (!function_exists('wc_get_customers')) return new \WP_Error('vipb_woocommerce_missing','WooCommerce is required.',['status'=>503]);
            $page=max(1,min(10000,absint($request->get_param('page')?:1)));
            $per=max(1,min(self::MAX_PER_PAGE,absint($request->get_param('per_page')?:20)));
            $search=sanitize_text_field((string)$request->get_param('search'));
            $args=['number'=>$per,'offset'=>($page-1)*$per,'orderby'=>'registered','order'=>'DESC'];
            if($search!==''){$args['search']='*'.(function_exists('mb_substr')?mb_substr($search,0,100):substr($search,0,100)).'*';$args['search_columns']=['user_login','user_email','user_nicename','display_name'];}
            $items=[]; foreach(wc_get_customers($args) as $c) if($c instanceof \WC_Customer)$items[]=self::present($c);
            $count=$args;unset($count['number'],$count['offset'],$count['orderby'],$count['order']);$count['count']=true;
            $total=(int)count(wc_get_customers($count));
            return ApiGuard::ok(['items'=>$items,'pagination'=>['page'=>$page,'per_page'=>$per,'total'=>$total,'total_pages'=>(int)ceil($total/$per)]],false);
        });
    }
    public static function show(\WP_REST_Request $request)
    {
        return ApiGuard::run($request,static function()use($request){
            $id=absint($request->get_param('id'));$c=$id>0&&function_exists('wc_get_customer')?wc_get_customer($id):false;
            if(!($c instanceof \WC_Customer))return new \WP_Error('vipb_not_found','Customer not found.',['status'=>404]);
            return ApiGuard::ok(['customer'=>self::present($c,true)],false);
        });
    }
    public static function orders(\WP_REST_Request $request)
    {
        return ApiGuard::run($request,static function()use($request){
            $id=absint($request->get_param('id'));$c=$id>0&&function_exists('wc_get_customer')?wc_get_customer($id):false;
            if(!($c instanceof \WC_Customer))return new \WP_Error('vipb_not_found','Customer not found.',['status'=>404]);
            $page=max(1,min(10000,absint($request->get_param('page')?:1)));$per=max(1,min(self::MAX_PER_PAGE,absint($request->get_param('per_page')?:20)));
            $r=wc_get_orders(['type'=>'shop_order','customer_id'=>$id,'status'=>array_keys(wc_get_order_statuses()),'limit'=>$per,'page'=>$page,'paginate'=>true,'orderby'=>'date','order'=>'DESC']);
            $items=[];foreach($r->orders as $o)if($o instanceof \WC_Order)$items[]=\VipHomee\Bridge\Woo\OrderPresenter::summary($o,wc_get_order_status_name($o->get_status()));
            return ApiGuard::ok(['customer_id'=>$id,'items'=>$items,'pagination'=>['page'=>$page,'per_page'=>$per,'total'=>(int)$r->total,'total_pages'=>(int)$r->max_num_pages]],false);
        });
    }
    private static function present(\WC_Customer $c,bool $details=false):array
    {
        $v=['id'=>(int)$c->get_id(),'name'=>self::clean($c->get_first_name().' '.$c->get_last_name(),160),'email'=>sanitize_email($c->get_email()),'username'=>self::clean($c->get_username(),100),'date_registered'=>$c->get_date_created()?$c->get_date_created()->date('c'):null,'orders_count'=>(int)$c->get_order_count(),'total_spent'=>(string)$c->get_total_spent()];
        if($details)$v['billing']=['phone'=>self::clean($c->get_billing_phone(),40),'company'=>self::clean($c->get_billing_company(),160),'city'=>self::clean($c->get_billing_city(),100),'postcode'=>self::clean($c->get_billing_postcode(),20),'country'=>self::clean($c->get_billing_country(),2)];
        return $v;
    }
    private static function clean($v,int $n):string{$v=sanitize_text_field((string)$v);return function_exists('mb_substr')?mb_substr($v,0,$n):substr($v,0,$n);}
}
