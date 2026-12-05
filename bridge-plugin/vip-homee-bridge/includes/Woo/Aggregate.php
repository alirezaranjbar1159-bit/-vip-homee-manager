<?php
namespace VipHomee\Bridge\Woo;

/**
 * Pure sales arithmetic over order-like objects exposing get_total(), get_total_refunded()
 * and get_date_created() (WC_Order does). "Net" = total - refunded.
 */
final class Aggregate
{
    /**
     * One pass over the orders: fills the rolling windows and the per-day series.
     *
     * @param iterable<object>                         $orders
     * @param array<string,array{start:int,end:int}>   $windows from Periods::windows()
     * @param string[]                                 $dates   Y-m-d list for the daily series
     * @return array{windows:array<string,array{orders:int,gross:string,refunded:string,net:string}>,daily:array<int,array{date:string,orders:int,net:string}>}
     */
    public static function build(iterable $orders, array $windows, array $dates, \DateTimeZone $tz, int $decimals): array
    {
        $acc = [];
        foreach ($windows as $name => $w) {
            $acc[$name] = ['orders' => 0, 'gross' => 0.0, 'refunded' => 0.0];
        }
        $daily = [];
        foreach ($dates as $d) {
            $daily[$d] = ['orders' => 0, 'net' => 0.0];
        }

        foreach ($orders as $order) {
            $created = $order->get_date_created();
            if (!$created) {
                continue;
            }
            $ts = (int) $created->getTimestamp();
            $gross = (float) $order->get_total();
            $refunded = (float) $order->get_total_refunded();

            foreach ($windows as $name => $w) {
                if ($ts >= $w['start'] && $ts <= $w['end']) {
                    $acc[$name]['orders']++;
                    $acc[$name]['gross'] += $gross;
                    $acc[$name]['refunded'] += $refunded;
                }
            }
            $day = (new \DateTimeImmutable('@' . $ts))->setTimezone($tz)->format('Y-m-d');
            if (isset($daily[$day])) {
                $daily[$day]['orders']++;
                $daily[$day]['net'] += $gross - $refunded;
            }
        }

        $out = ['windows' => [], 'daily' => []];
        foreach ($acc as $name => $a) {
            $out['windows'][$name] = [
                'orders'   => $a['orders'],
                'gross'    => self::money($a['gross'], $decimals),
                'refunded' => self::money($a['refunded'], $decimals),
                'net'      => self::money($a['gross'] - $a['refunded'], $decimals),
            ];
        }
        foreach ($daily as $date => $d) {
            $out['daily'][] = ['date' => $date, 'orders' => $d['orders'], 'net' => self::money($d['net'], $decimals)];
        }
        return $out;
    }

    public static function money(float $value, int $decimals): string
    {
        return number_format(round($value, $decimals), $decimals, '.', '');
    }
}
