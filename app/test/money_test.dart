import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/core/utils/money.dart';

void main() {
  test('groups thousands with Persian separators and digits', () {
    expect(formatAmount('0'), '۰');
    expect(formatAmount('999'), '۹۹۹');
    expect(formatAmount('1000'), '۱٬۰۰۰');
    expect(formatAmount('1234567'), '۱٬۲۳۴٬۵۶۷');
  });

  test('keeps decimals as text (never converts to double) and trims trailing zeros', () {
    expect(formatAmount('1000.50'), '۱٬۰۰۰٫۵');
    expect(formatAmount('1000.00'), '۱٬۰۰۰');
    expect(formatAmount('123456789012345678.25'), '۱۲۳٬۴۵۶٬۷۸۹٬۰۱۲٬۳۴۵٬۶۷۸٫۲۵'); // beyond double precision
  });

  test('negative amounts keep their sign', () {
    expect(formatAmount('-5000'), '-۵٬۰۰۰');
  });

  test('a value that is not a plain decimal is returned unchanged, never guessed', () {
    expect(formatAmount('abc'), 'abc');
    expect(formatAmount(''), '');
    expect(formatAmount('1e5'), '1e5');
  });

  test('currency labels', () {
    expect(currencyLabel('IRT'), 'تومان');
    expect(currencyLabel('irr'), 'ریال');
    expect(currencyLabel(''), '');
    expect(currencyLabel('USD'), 'USD');
  });

  test('formatMoney joins amount and label', () {
    expect(formatMoney('150000', 'IRT'), '۱۵۰٬۰۰۰ تومان');
    expect(formatMoney('150000', ''), '۱۵۰٬۰۰۰');
  });
}
