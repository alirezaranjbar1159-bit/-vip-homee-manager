/// Normalises the site address typed by the user.
/// Returns null when it is not acceptable (empty, no host, query/fragment/credentials,
/// or plain http while insecure mode is off).
class SiteUrl {
  SiteUrl._();

  static String? normalize(String input, {bool allowInsecure = false}) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && !(allowInsecure && scheme == 'http')) return null;
    if (uri.hasQuery || uri.fragment.isNotEmpty || uri.userInfo.isNotEmpty) return null;
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host.toLowerCase()}$port$path';
  }
}
