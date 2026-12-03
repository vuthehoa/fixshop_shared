import 'package:equatable/equatable.dart';

import 'content_block.dart';

/// `draft` → `published` (scheduled when `publishAt` is in the future) → `hidden`.
/// There is no separate "scheduled" status: Rules expose a published article
/// publicly only once `publishAt <= request.time`.
enum NewsStatus {
  draft,
  published,
  hidden;

  static NewsStatus fromName(String? v) =>
      NewsStatus.values.firstWhere((e) => e.name == v, orElse: () => NewsStatus.draft);
}

enum NewsKind {
  article,
  recruitment;

  static NewsKind fromName(String? v) =>
      NewsKind.values.firstWhere((e) => e.name == v, orElse: () => NewsKind.article);
}

/// Display state derived for CMS lists.
enum NewsDisplayState { draft, scheduled, published, hidden }

class NewsImage extends Equatable {
  const NewsImage({
    required this.path,
    required this.url,
    required this.alt,
    this.caption,
    required this.width,
    required this.height,
  });

  /// Storage object path, `content/news/{articleId}/{n}.{jpg|png|webp}`.
  final String path;
  final String url;
  final String alt;
  final String? caption;
  final int width;
  final int height;

  factory NewsImage.fromJson(Map<String, dynamic> j) => NewsImage(
        path: j['path'] as String? ?? '',
        url: j['url'] as String? ?? '',
        alt: j['alt'] as String? ?? '',
        caption: (j['caption'] as String?)?.isNotEmpty == true ? j['caption'] as String : null,
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
      );

  static NewsImage? maybeFrom(Object? raw) =>
      raw is Map ? NewsImage.fromJson(Map<String, dynamic>.from(raw)) : null;

  Map<String, dynamic> toJson() => {
        'path': path,
        'url': url,
        'alt': alt,
        if (caption != null && caption!.isNotEmpty) 'caption': caption,
        'width': width,
        'height': height,
      };

  @override
  List<Object?> get props => [path, url, alt, caption, width, height];
}

/// Featured / homepage placement chosen by staff in the CMS.
/// Featured Recruitment on the homepage = `kind == recruitment && featured && home`.
class NewsPlacement extends Equatable {
  const NewsPlacement({this.featured = false, this.home = false, this.priority = 0, this.startAt, this.endAt});

  final bool featured;
  final bool home;

  /// 0..100, higher first.
  final int priority;
  final DateTime? startAt;
  final DateTime? endAt;

  static const none = NewsPlacement();

  bool isActiveAt(DateTime now) =>
      (startAt == null || !now.isBefore(startAt!)) && (endAt == null || now.isBefore(endAt!));

  NewsPlacement copyWith({bool? featured, bool? home, int? priority, DateTime? startAt, DateTime? endAt, bool clearStart = false, bool clearEnd = false}) =>
      NewsPlacement(
        featured: featured ?? this.featured,
        home: home ?? this.home,
        priority: priority ?? this.priority,
        startAt: clearStart ? null : (startAt ?? this.startAt),
        endAt: clearEnd ? null : (endAt ?? this.endAt),
      );

  @override
  List<Object?> get props => [featured, home, priority, startAt, endAt];
}

/// One LANGUAGE VERSION of an article (`news_articles/{id}`). The VI and EN
/// versions are separate documents linked by [translationKey]; each has its
/// own slug, content and SEO. Nothing is ever auto-translated.
class NewsArticle extends Equatable {
  const NewsArticle({
    required this.id,
    required this.lang,
    required this.translationKey,
    this.kind = NewsKind.article,
    required this.slug,
    required this.title,
    this.summary = '',
    this.body = const [],
    this.cover,
    this.ogImage,
    required this.categoryId,
    this.tags = const [],
    this.authorName = '',
    this.metaTitle = '',
    this.metaDescription = '',
    this.canonicalUrl,
    this.status = NewsStatus.draft,
    this.publishAt,
    this.publishedAt,
    this.contentUpdatedAt,
    this.placement = NewsPlacement.none,
    this.readingMinutes = 1,
    this.createdAt,
    this.createdBy,
    this.updatedAt,
    this.updatedBy,
  });

  final String id;
  final String lang;
  final String translationKey;
  final NewsKind kind;
  final String slug;
  final String title;
  final String summary;
  final List<ContentBlock> body;
  final NewsImage? cover;
  final NewsImage? ogImage;
  final String categoryId;
  final List<String> tags;
  final String authorName;
  final String metaTitle;
  final String metaDescription;
  final String? canonicalUrl;
  final NewsStatus status;
  final DateTime? publishAt;
  final DateTime? publishedAt;
  final DateTime? contentUpdatedAt;
  final NewsPlacement placement;
  final int readingMinutes;
  final DateTime? createdAt;
  final String? createdBy;
  final DateTime? updatedAt;
  final String? updatedBy;

  NewsDisplayState displayStateAt(DateTime now) => switch (status) {
        NewsStatus.draft => NewsDisplayState.draft,
        NewsStatus.hidden => NewsDisplayState.hidden,
        NewsStatus.published =>
          publishAt != null && publishAt!.isAfter(now) ? NewsDisplayState.scheduled : NewsDisplayState.published,
      };

  NewsArticle copyWith({
    String? lang,
    String? translationKey,
    NewsKind? kind,
    String? slug,
    String? title,
    String? summary,
    List<ContentBlock>? body,
    NewsImage? cover,
    bool clearCover = false,
    NewsImage? ogImage,
    bool clearOgImage = false,
    String? categoryId,
    List<String>? tags,
    String? authorName,
    String? metaTitle,
    String? metaDescription,
    String? canonicalUrl,
    bool clearCanonical = false,
    NewsStatus? status,
    DateTime? publishAt,
    DateTime? publishedAt,
    DateTime? contentUpdatedAt,
    NewsPlacement? placement,
    int? readingMinutes,
  }) =>
      NewsArticle(
        id: id,
        lang: lang ?? this.lang,
        translationKey: translationKey ?? this.translationKey,
        kind: kind ?? this.kind,
        slug: slug ?? this.slug,
        title: title ?? this.title,
        summary: summary ?? this.summary,
        body: body ?? this.body,
        cover: clearCover ? null : (cover ?? this.cover),
        ogImage: clearOgImage ? null : (ogImage ?? this.ogImage),
        categoryId: categoryId ?? this.categoryId,
        tags: tags ?? this.tags,
        authorName: authorName ?? this.authorName,
        metaTitle: metaTitle ?? this.metaTitle,
        metaDescription: metaDescription ?? this.metaDescription,
        canonicalUrl: clearCanonical ? null : (canonicalUrl ?? this.canonicalUrl),
        status: status ?? this.status,
        publishAt: publishAt ?? this.publishAt,
        publishedAt: publishedAt ?? this.publishedAt,
        contentUpdatedAt: contentUpdatedAt ?? this.contentUpdatedAt,
        placement: placement ?? this.placement,
        readingMinutes: readingMinutes ?? this.readingMinutes,
        createdAt: createdAt,
        createdBy: createdBy,
        updatedAt: updatedAt,
        updatedBy: updatedBy,
      );

  @override
  List<Object?> get props => [
        id, lang, translationKey, kind, slug, title, summary, body, cover, ogImage, categoryId, tags, authorName,
        metaTitle, metaDescription, canonicalUrl, status, publishAt, publishedAt, contentUpdatedAt, placement,
        readingMinutes, createdAt, createdBy, updatedAt, updatedBy,
      ];
}
