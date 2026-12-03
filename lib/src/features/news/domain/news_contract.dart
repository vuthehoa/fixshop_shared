/// News data contract v1 — Dart mirror of `contract/news_recruitment_v1.json`.
///
/// `test/news_recruitment_contract_test.dart` fails when this file and the JSON
/// drift apart. The same JSON is mirrored by fixshop_web (zod) and enforced by
/// firestore.rules, so a change here is a contract change for all three.
abstract final class NewsContract {
  static const int version = 1;

  // ── Collections / storage ────────────────────────────────────────────────
  static const String categoriesCollection = 'news_categories';
  static const String articlesCollection = 'news_articles';

  /// `news_slugs/{lang}__{slug}` → `{articleId}`; created in the same batch as
  /// the article so Rules can enforce slug uniqueness per language.
  static const String slugsCollection = 'news_slugs';
  static const String imagePrefix = 'content/news';
  static final RegExp imageFileName = RegExp(r'^[0-9]+[.](jpg|png|webp)$');
  static const int maxImageBytes = 5242880;
  static const List<String> imageContentTypes = ['image/jpeg', 'image/png', 'image/webp'];

  // ── Values ───────────────────────────────────────────────────────────────
  static const List<String> langs = ['vi', 'en'];
  static final RegExp slugPattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
  static const List<String> reservedSlugs = ['danh-muc', 'tuyen-dung', 'trang', 'tim-kiem', 'rss', 'feed'];
  static final RegExp categoryCodePattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
  static final RegExp youtubeId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static const List<String> linkSchemes = ['https:', 'http:', 'tel:', 'mailto:'];
  static final RegExp internalLink = RegExp(r'^/(?!/)[^\s]*$');

  // ── Limits ───────────────────────────────────────────────────────────────
  static const int slugMax = 96;
  static const int titleMax = 140;
  static const int summaryMax = 300;
  static const int metaTitleMax = 70;
  static const int metaDescriptionMax = 170;
  static const int authorNameMax = 80;
  static const int tagsMax = 10;
  static const int tagMax = 40;
  static const int categoryCodeMax = 60;
  static const int categoryNameMax = 80;
  static const int categoryDescriptionMax = 300;
  static const int imageAltMax = 160;
  static const int imageCaptionMax = 200;
  static const int blocksMax = 400;
  static const int blockTextMax = 5000;
  static const int spansMax = 200;
  static const int listItemsMax = 100;
  static const int tableRowsMax = 60;
  static const int tableColsMax = 8;
  static const int tableCellMax = 500;
  static const int urlMax = 2048;
  static const int priorityMin = 0;
  static const int priorityMax = 100;
  static const int bodyBytesMax = 600000;

  static String slugKey(String lang, String slug) => '${lang}__$slug';
}
