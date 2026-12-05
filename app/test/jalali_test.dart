import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/core/utils/jalali.dart';

void main() {
  test('Gregorian -> Jalali for a known day (5 Dec 2026 = 14 Azar 1405)', () {
    expect(gregorianToJalali(2026, 12, 5), const JalaliDate(1405, 9, 14));
  });

  test('every Nowruz 1400-1406 lands on 1 Farvardin (dates from the official equinox rule)', () {
    const nowruz = {
      1400: [2021, 3, 21],
      1401: [2022, 3, 21],
      1402: [2023, 3, 21],
      1403: [2024, 3, 20],
      1404: [2025, 3, 21],
      1405: [2026, 3, 21],
      1406: [2027, 3, 21],
    };
    nowruz.forEach((jy, g) {
      expect(gregorianToJalali(g[0], g[1], g[2]), JalaliDate(jy, 1, 1), reason: 'Nowruz $jy');
    });
  });

  test('the day before Nowruz is the last day of Esfand: 30 in leap years (1399, 1403), 29 otherwise', () {
    expect(gregorianToJalali(2021, 3, 20), const JalaliDate(1399, 12, 30));
    expect(gregorianToJalali(2022, 3, 20), const JalaliDate(1400, 12, 29));
    expect(gregorianToJalali(2024, 3, 19), const JalaliDate(1402, 12, 29));
    expect(gregorianToJalali(2025, 3, 20), const JalaliDate(1403, 12, 30));
    expect(gregorianToJalali(2026, 3, 20), const JalaliDate(1404, 12, 29));
  });

  test('month lengths: Shahrivar has 31 days, Mehr starts the 30-day months', () {
    expect(gregorianToJalali(2026, 9, 22), const JalaliDate(1405, 6, 31));
    expect(gregorianToJalali(2026, 9, 23), const JalaliDate(1405, 7, 1));
  });

  test('formatJalaliDate / DateTime use the wall-clock fields of the store (offset is ignored on purpose)', () {
    expect(formatJalaliDate('2026-12-05T10:30:00+03:30'), '۱۴۰۵/۰۹/۱۴');
    expect(formatJalaliDateTime('2026-12-05T10:30:00+03:30'), '۱۴۰۵/۰۹/۱۴ - ۱۰:۳۰');
    // A phone in another time zone must not move the order to another day.
    expect(formatJalaliDateTime('2026-12-05T23:30:00-05:00'), '۱۴۰۵/۰۹/۱۴ - ۲۳:۳۰');
    expect(formatJalaliDateTime('2026-12-05'), '۱۴۰۵/۰۹/۱۴');
  });

  test('missing or malformed dates show a dash instead of crashing', () {
    expect(formatJalaliDate(null), '-');
    expect(formatJalaliDateTime(null), '-');
    expect(formatJalaliDate('not a date'), '-');
    expect(formatJalaliDateTime(''), '-');
    expect(formatJalaliMonthDay(null), '-');
  });

  test('chart axis label is month/day in Jalali', () {
    expect(formatJalaliMonthDay('2026-12-05'), '۰۹/۱۴');
  });
}
