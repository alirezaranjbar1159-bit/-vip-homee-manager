/// Helper for the Bale shortcut. It only builds a link that opens the bot's chat in the Bale app.
/// There is no API call, token or technical connection to the bot.
class BaleLink {
  BaleLink._();

  static final RegExp _name = RegExp(r'^[A-Za-z0-9_]{3,64}$');

  /// Accepts "@name", "name" or "https://ble.ir/name". Returns the username, or null if invalid.
  static String? parseUsername(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('@')) s = s.substring(1);
    if (s.contains('/') || s.contains(':')) {
      final uri = Uri.tryParse(s.contains('://') ? s : 'https://$s');
      if (uri == null || uri.scheme != 'https') return null;
      final host = uri.host.toLowerCase();
      if (host != 'ble.ir' && host != 'www.ble.ir') return null;
      final segs = uri.pathSegments.where((e) => e.isNotEmpty).toList();
      if (segs.length != 1) return null;
      s = segs.first;
      if (s.startsWith('@')) s = s.substring(1);
    }
    return _name.hasMatch(s) ? s : null;
  }

  static Uri? toUri(String input) {
    final n = parseUsername(input);
    return n == null ? null : Uri.https('ble.ir', '/$n');
  }
}
