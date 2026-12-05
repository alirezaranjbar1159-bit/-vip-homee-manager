import 'persian_digits.dart';

/// Solar Hijri (Jalali) date. Display only: the server always speaks Gregorian ISO 8601.
class JalaliDate {
  const JalaliDate(this.year, this.month, this.day);
  final int year;
  final int month;
  final int day;

  @override
  bool operator ==(Object other) => other is JalaliDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => '$year/$month/$day';
}

const List<int> _gDaysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
const List<int> _jDaysInMonth = [31, 31, 31, 31, 31, 31, 30, 30, 30, 30, 30, 29];

/// 33-year arithmetic conversion (valid for the years the app will ever show; checked against
/// every Nowruz 1400-1406 and the leap years 1399/1403 in test/jalali_test.dart).
JalaliDate gregorianToJalali(int gy, int gm, int gd) {
  final gy2 = gy - 1600;
  final gm2 = gm - 1;
  final gd2 = gd - 1;

  var gDayNo = 365 * gy2 + (gy2 + 3) ~/ 4 - (gy2 + 99) ~/ 100 + (gy2 + 399) ~/ 400;
  for (var i = 0; i < gm2; i++) {
    gDayNo += _gDaysInMonth[i];
  }
  final gregorianLeap = (gy % 4 == 0 && gy % 100 != 0) || gy % 400 == 0;
  if (gm2 > 1 && gregorianLeap) gDayNo += 1;
  gDayNo += gd2;

  var jDayNo = gDayNo - 79;
  final jNp = jDayNo ~/ 12053;
  jDayNo %= 12053;
  var jy = 979 + 33 * jNp + 4 * (jDayNo ~/ 1461);
  jDayNo %= 1461;
  if (jDayNo >= 366) {
    jy += (jDayNo - 1) ~/ 365;
    jDayNo = (jDayNo - 1) % 365;
  }
  var i = 0;
  while (i < 11 && jDayNo >= _jDaysInMonth[i]) {
    jDayNo -= _jDaysInMonth[i];
    i++;
  }
  return JalaliDate(jy, i + 1, jDayNo + 1);
}

final RegExp _isoLocal = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?');

String _two(int n) => n.toString().padLeft(2, '0');

/// The server sends ISO 8601 with the STORE's UTC offset, e.g. 2026-12-05T10:30:00+03:30.
/// The wall-clock fields in that string are already store-local, so they are used as they are
/// (converting through the phone's time zone would show a different day on a travelling phone).
({int y, int m, int d, int? hh, int? mm})? _parseLocal(String? iso) {
  if (iso == null) return null;
  final m = _isoLocal.firstMatch(iso.trim());
  if (m == null) return null;
  return (
    y: int.parse(m.group(1)!),
    m: int.parse(m.group(2)!),
    d: int.parse(m.group(3)!),
    hh: m.group(4) == null ? null : int.parse(m.group(4)!),
    mm: m.group(5) == null ? null : int.parse(m.group(5)!),
  );
}

/// "۱۴۰۵/۰۹/۱۴", or "-" when the value is missing or malformed.
String formatJalaliDate(String? iso) {
  final p = _parseLocal(iso);
  if (p == null) return '-';
  final j = gregorianToJalali(p.y, p.m, p.d);
  return toPersianDigits('${j.year}/${_two(j.month)}/${_two(j.day)}');
}

/// "۱۴۰۵/۰۹/۱۴ - ۱۰:۳۰" (time omitted when the string has none).
String formatJalaliDateTime(String? iso) {
  final p = _parseLocal(iso);
  if (p == null) return '-';
  final date = formatJalaliDate(iso);
  if (p.hh == null || p.mm == null) return date;
  return '$date - ${toPersianDigits('${_two(p.hh!)}:${_two(p.mm!)}')}';
}

/// "۰۹/۱۴" from a plain "YYYY-MM-DD" (chart axis labels).
String formatJalaliMonthDay(String? ymd) {
  final p = _parseLocal(ymd);
  if (p == null) return '-';
  final j = gregorianToJalali(p.y, p.m, p.d);
  return toPersianDigits('${_two(j.month)}/${_two(j.day)}');
}
