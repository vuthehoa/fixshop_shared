import '../entities/content_block.dart';
import '../news_contract.dart';

/// Text helpers shared by the CMS editor and (mirrored) the web.
abstract final class NewsText {
  static const Map<String, String> _vi = {
    'à': 'a', 'á': 'a', 'ả': 'a', 'ã': 'a', 'ạ': 'a',
    'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a',
    'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a',
    'đ': 'd',
    'è': 'e', 'é': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ẹ': 'e',
    'ê': 'e', 'ề': 'e', 'ế': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
    'ì': 'i', 'í': 'i', 'ỉ': 'i', 'ĩ': 'i', 'ị': 'i',
    'ò': 'o', 'ó': 'o', 'ỏ': 'o', 'õ': 'o', 'ọ': 'o',
    'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o',
    'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o',
    'ù': 'u', 'ú': 'u', 'ủ': 'u', 'ũ': 'u', 'ụ': 'u',
    'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u',
    'ỳ': 'y', 'ý': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ỵ': 'y',
  };
  static final RegExp _combining = RegExp('[̀-ͯ]');

  /// Lowercase, Vietnamese diacritics removed (precomposed and combining).
  static String fold(String s) {
    final lower = s.toLowerCase();
    final b = StringBuffer();
    for (final ch in lower.split('')) {
      b.write(_vi[ch] ?? ch);
    }
    return b.toString().replaceAll(_combining, '');
  }

  /// "Tuyển Cộng Tác Viên Kỹ Thuật" → "tuyen-cong-tac-vien-ky-thuat".
  static String slugify(String title) {
    var s = fold(title).replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (s.length > NewsContract.slugMax) {
      s = s.substring(0, NewsContract.slugMax).replaceAll(RegExp(r'-+$'), '');
    }
    return s;
  }

  /// Stored as `titleSearch` for CMS prefix search (`orderBy titleSearch,
  /// startAt q, endAt q + '\uf8ff'`).
  static String searchKey(String title) => fold(title).replaceAll(RegExp(r'\s+'), ' ').trim();

  static int wordCount(String s) => s.trim().isEmpty ? 0 : s.trim().split(RegExp(r'\s+')).length;

  /// ~200 words/minute, at least 1.
  static int readingMinutes(String title, String summary, List<ContentBlock> body) {
    final words = wordCount(title) + wordCount(summary) + body.fold<int>(0, (n, b) => n + wordCount(b.plainText));
    final m = (words / 200).ceil();
    return m < 1 ? 1 : m;
  }

  /// Link allowlist: internal paths (`/dich-vu/apple`), `https:`, `http:`,
  /// `tel:`, `mailto:`. Rejects `javascript:`, `data:`, protocol-relative
  /// `//host`, whitespace and over-long URLs.
  static bool isAllowedHref(String href) {
    if (href.isEmpty || href.length > NewsContract.urlMax || href != href.trim()) return false;
    if (href.startsWith('/')) return NewsContract.internalLink.hasMatch(href);
    final uri = Uri.tryParse(href);
    if (uri == null || !uri.hasScheme) return false;
    final scheme = '${uri.scheme.toLowerCase()}:';
    if (!NewsContract.linkSchemes.contains(scheme)) return false;
    if (scheme == 'https:' || scheme == 'http:') return uri.host.isNotEmpty && !href.contains(RegExp(r'\s'));
    return uri.path.isNotEmpty;
  }

  /// Absolute https URL (canonical override).
  static bool isHttpsUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && url.length <= NewsContract.urlMax;
  }

  /// Accepts a bare id or a YouTube URL (watch, youtu.be, embed, shorts) and
  /// returns the 11-char id, or null.
  static String? youtubeId(String input) {
    final s = input.trim();
    if (NewsContract.youtubeId.hasMatch(s)) return s;
    final uri = Uri.tryParse(s);
    if (uri == null || !uri.hasScheme) return null;
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www\.|m\.)'), '');
    String? id;
    if (host == 'youtu.be') {
      id = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
    } else if (host == 'youtube.com' || host == 'youtube-nocookie.com') {
      final seg = uri.pathSegments;
      if (seg.isNotEmpty && seg.first == 'watch') {
        id = uri.queryParameters['v'];
      } else if (seg.length >= 2 && (seg.first == 'embed' || seg.first == 'shorts' || seg.first == 'live')) {
        id = seg[1];
      }
    }
    return id != null && NewsContract.youtubeId.hasMatch(id) ? id : null;
  }
}
