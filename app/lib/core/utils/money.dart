import 'persian_digits.dart';

final RegExp _decimal = RegExp(r'^(-?)(\d+)(?:\.(\d+))?$');

/// Groups a decimal STRING from the server ("1234567.50") with Persian digits and separators.
/// Strings are used on purpose: money is never converted to double. A value that is not a plain
/// decimal is returned unchanged (never guessed).
String formatAmount(String raw) {
  final m = _decimal.firstMatch(raw.trim());
  if (m == null) return raw;
  final sign = m.group(1)!;
  final whole = m.group(2)!;
  final fraction = (m.group(3) ?? '').replaceFirst(RegExp(r'0+$'), '');

  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write('٬');
    grouped.write(whole[i]);
  }
  final text = '$sign$grouped${fraction.isEmpty ? '' : '٫$fraction'}';
  return toPersianDigits(text);
}

String currencyLabel(String code) {
  switch (code.toUpperCase()) {
    case 'IRT':
      return 'تومان';
    case 'IRR':
      return 'ریال';
    case '':
      return '';
    default:
      return code;
  }
}

String formatMoney(String raw, String currencyCode) {
  final label = currencyLabel(currencyCode);
  final amount = formatAmount(raw);
  return label.isEmpty ? amount : '$amount $label';
}
