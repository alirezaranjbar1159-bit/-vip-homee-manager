const _fa = '۰۱۲۳۴۵۶۷۸۹';

/// Replaces ASCII digits with Persian digits (display only; never used for data sent to the server).
String toPersianDigits(Object value) {
  final s = value.toString();
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x30 && r <= 0x39) {
      b.write(_fa[r - 0x30]);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}
