<?php
namespace VipHomee\Bridge\Woo;

/** Pure (WordPress-free) date windows for the dashboard, computed in the timezone of $now. */
final class Periods
{
    /**
     * Calendar-neutral rolling windows (Gregorian arithmetic only; the app formats dates itself).
     * Both timestamps are inclusive UTC epoch seconds.
     *
     * @return array<string,array{start:int,end:int}>
     */
    public static function windows(\DateTimeImmutable $now): array
    {
        $today = $now->setTime(0, 0, 0);
        $end = $today->modify('+1 day')->getTimestamp() - 1;
        return [
            'today'        => ['start' => $today->getTimestamp(), 'end' => $end],
            'last_7_days'  => ['start' => $today->modify('-6 days')->getTimestamp(), 'end' => $end],
            'last_30_days' => ['start' => $today->modify('-29 days')->getTimestamp(), 'end' => $end],
        ];
    }

    /** Local calendar dates (Y-m-d) of the last $days days, oldest first, ending today. */
    public static function last_dates(\DateTimeImmutable $now, int $days): array
    {
        $today = $now->setTime(0, 0, 0);
        $out = [];
        for ($i = $days - 1; $i >= 0; $i--) {
            $out[] = $today->modify('-' . $i . ' days')->format('Y-m-d');
        }
        return $out;
    }
}
