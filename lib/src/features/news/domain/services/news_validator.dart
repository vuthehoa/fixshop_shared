import 'dart:convert';

import 'package:equatable/equatable.dart';

import '../entities/content_block.dart';
import '../entities/news_article.dart';
import '../entities/news_category.dart';
import '../news_contract.dart';
import 'news_text.dart';

/// Machine-readable issue; the CMS maps [code] to a localized message and
/// focuses [field] (plus [index] for body blocks).
class NewsIssue extends Equatable {
  const NewsIssue(this.field, this.code, {this.index, this.max});

  final String field;
  final NewsIssueCode code;
  final int? index;
  final int? max;

  @override
  List<Object?> get props => [field, code, index, max];

  @override
  String toString() => 'NewsIssue($field${index == null ? '' : '[$index]'}: ${code.name}${max == null ? '' : ' max=$max'})';
}

enum NewsIssueCode {
  required,
  tooLong,
  tooMany,
  invalidPattern,
  reservedSlug,
  invalidLang,
  altRequired,
  linkNotAllowed,
  invalidImage,
  invalidVideo,
  invalidCta,
  levelsOnlyInRecruitment,
  unknownBlock,
  emptyBlock,
  publishAtRequired,

  /// Rules (R-1) accept `published` only with `publishAt <= request.time`:
  /// scheduling is not supported in phase 1 (no Cloud Functions; a list query
  /// cannot be proven to exclude future posts). Publish now or keep as draft.
  publishAtInFuture,
  priorityOutOfRange,
  placementWindowInvalid,
  canonicalInvalid,
  bodyTooLarge,
}

/// Mirrors what firestore.rules enforce (lengths, enums, patterns) plus the
/// editorial rules Rules cannot express (block structure, alt text, links).
/// Run before every save; Rules remain the server-side guarantee.
abstract final class NewsValidator {
  /// [now] defaults to the device clock; a small tolerance absorbs clock skew
  /// against the server's `request.time`.
  static List<NewsIssue> validateArticle(NewsArticle a, {String? articleId, DateTime? now}) {
    final out = <NewsIssue>[];
    void req(String field, String v) {
      if (v.trim().isEmpty) out.add(NewsIssue(field, NewsIssueCode.required));
    }

    void max(String field, String v, int m) {
      if (v.length > m) out.add(NewsIssue(field, NewsIssueCode.tooLong, max: m));
    }

    if (!NewsContract.langs.contains(a.lang)) out.add(const NewsIssue('lang', NewsIssueCode.invalidLang));
    req('translationKey', a.translationKey);

    req('slug', a.slug);
    max('slug', a.slug, NewsContract.slugMax);
    if (a.slug.isNotEmpty && !NewsContract.slugPattern.hasMatch(a.slug)) {
      out.add(const NewsIssue('slug', NewsIssueCode.invalidPattern));
    }
    if (NewsContract.reservedSlugs.contains(a.slug)) out.add(const NewsIssue('slug', NewsIssueCode.reservedSlug));

    req('title', a.title);
    max('title', a.title, NewsContract.titleMax);
    max('summary', a.summary, NewsContract.summaryMax);
    req('categoryId', a.categoryId);
    max('authorName', a.authorName, NewsContract.authorNameMax);
    max('metaTitle', a.metaTitle, NewsContract.metaTitleMax);
    max('metaDescription', a.metaDescription, NewsContract.metaDescriptionMax);
    if (a.canonicalUrl != null && a.canonicalUrl!.isNotEmpty && !NewsText.isHttpsUrl(a.canonicalUrl!)) {
      out.add(const NewsIssue('canonicalUrl', NewsIssueCode.canonicalInvalid));
    }

    if (a.tags.length > NewsContract.tagsMax) out.add(const NewsIssue('tags', NewsIssueCode.tooMany, max: NewsContract.tagsMax));
    for (var i = 0; i < a.tags.length; i++) {
      if (a.tags[i].trim().isEmpty) out.add(NewsIssue('tags', NewsIssueCode.required, index: i));
      if (a.tags[i].length > NewsContract.tagMax) out.add(NewsIssue('tags', NewsIssueCode.tooLong, index: i, max: NewsContract.tagMax));
    }

    _image(out, 'cover', a.cover, articleId ?? a.id);
    _image(out, 'ogImage', a.ogImage, articleId ?? a.id);

    // Publishing requires a date and the fields every public page needs.
    if (a.status == NewsStatus.published) {
      if (a.publishAt == null) out.add(const NewsIssue('publishAt', NewsIssueCode.publishAtRequired));
      final clock = (now ?? DateTime.now()).subtract(const Duration(minutes: 2));
      if (a.publishAt != null && a.publishAt!.isAfter(clock)) {
        out.add(const NewsIssue('publishAt', NewsIssueCode.publishAtInFuture));
      }
      req('summary', a.summary);
      if (a.body.isEmpty) out.add(const NewsIssue('body', NewsIssueCode.required));
    }

    final p = a.placement;
    if (p.priority < NewsContract.priorityMin || p.priority > NewsContract.priorityMax) {
      out.add(const NewsIssue('placement.priority', NewsIssueCode.priorityOutOfRange));
    }
    if (p.startAt != null && p.endAt != null && !p.endAt!.isAfter(p.startAt!)) {
      out.add(const NewsIssue('placement.endAt', NewsIssueCode.placementWindowInvalid));
    }

    out.addAll(validateBody(a.body, kind: a.kind, articleId: articleId ?? a.id));
    return out;
  }

  static List<NewsIssue> validateBody(List<ContentBlock> body, {required NewsKind kind, required String articleId}) {
    final out = <NewsIssue>[];
    if (body.length > NewsContract.blocksMax) {
      out.add(const NewsIssue('body', NewsIssueCode.tooMany, max: NewsContract.blocksMax));
    }
    final bytes = utf8.encode(jsonEncode(ContentBlock.listToJson(body))).length;
    if (bytes > NewsContract.bodyBytesMax) out.add(const NewsIssue('body', NewsIssueCode.bodyTooLarge, max: NewsContract.bodyBytesMax));

    for (var i = 0; i < body.length; i++) {
      final b = body[i];
      void issue(NewsIssueCode c, {int? max}) => out.add(NewsIssue('body', c, index: i, max: max));
      switch (b) {
        case HeadingBlock(:final text):
          if (text.trim().isEmpty) issue(NewsIssueCode.emptyBlock);
          if (text.length > NewsContract.blockTextMax) issue(NewsIssueCode.tooLong, max: NewsContract.blockTextMax);
        case ParagraphBlock(:final spans):
          _spans(spans, issue, requireText: true);
        case QuoteBlock(:final spans, :final cite):
          _spans(spans, issue, requireText: true);
          if ((cite ?? '').length > NewsContract.imageCaptionMax) issue(NewsIssueCode.tooLong, max: NewsContract.imageCaptionMax);
        case ListBlock(:final items):
          if (items.isEmpty) issue(NewsIssueCode.emptyBlock);
          if (items.length > NewsContract.listItemsMax) issue(NewsIssueCode.tooMany, max: NewsContract.listItemsMax);
          for (final it in items) {
            _spans(it, issue, requireText: true);
          }
        case ImageBlock():
          final img = NewsImage(path: b.path, url: b.url, alt: b.alt, caption: b.caption, width: b.width, height: b.height);
          final sub = <NewsIssue>[];
          _image(sub, 'body', img, articleId);
          out.addAll(sub.map((e) => NewsIssue('body', e.code, index: i, max: e.max)));
        case TableBlock(:final head, :final rows):
          final cols = head.length;
          if (cols == 0 || rows.isEmpty) issue(NewsIssueCode.emptyBlock);
          if (cols > NewsContract.tableColsMax) issue(NewsIssueCode.tooMany, max: NewsContract.tableColsMax);
          if (rows.length > NewsContract.tableRowsMax) issue(NewsIssueCode.tooMany, max: NewsContract.tableRowsMax);
          for (final cell in [...head, ...rows.expand((r) => r)]) {
            if (cell.length > NewsContract.tableCellMax) {
              issue(NewsIssueCode.tooLong, max: NewsContract.tableCellMax);
              break;
            }
          }
          if (rows.any((r) => r.length != cols)) issue(NewsIssueCode.invalidPattern);
        case VideoBlock(:final provider, :final id, :final title):
          if (provider != 'youtube' || !NewsContract.youtubeId.hasMatch(id) || title.trim().isEmpty) {
            issue(NewsIssueCode.invalidVideo);
          }
        case LevelsBlock():
          if (kind != NewsKind.recruitment) issue(NewsIssueCode.levelsOnlyInRecruitment);
        case CtaBlock(:final kind):
          if (!const ['apply', 'hotline', 'booking'].contains(kind)) issue(NewsIssueCode.invalidCta);
        case UnknownBlock():
          issue(NewsIssueCode.unknownBlock);
      }
    }
    return out;
  }

  static List<NewsIssue> validateCategory(NewsCategory c) {
    final out = <NewsIssue>[];
    if (c.code.isEmpty) out.add(const NewsIssue('code', NewsIssueCode.required));
    if (c.code.length > NewsContract.categoryCodeMax) out.add(const NewsIssue('code', NewsIssueCode.tooLong, max: NewsContract.categoryCodeMax));
    if (c.code.isNotEmpty && !NewsContract.categoryCodePattern.hasMatch(c.code)) out.add(const NewsIssue('code', NewsIssueCode.invalidPattern));
    if ((c.name['vi'] ?? '').trim().isEmpty) out.add(const NewsIssue('name.vi', NewsIssueCode.required));
    for (final e in c.name.entries) {
      if (!NewsContract.langs.contains(e.key)) out.add(NewsIssue('name.${e.key}', NewsIssueCode.invalidLang));
      if (e.value.length > NewsContract.categoryNameMax) out.add(NewsIssue('name.${e.key}', NewsIssueCode.tooLong, max: NewsContract.categoryNameMax));
    }
    for (final e in c.description.entries) {
      if (!NewsContract.langs.contains(e.key)) out.add(NewsIssue('description.${e.key}', NewsIssueCode.invalidLang));
      if (e.value.length > NewsContract.categoryDescriptionMax) {
        out.add(NewsIssue('description.${e.key}', NewsIssueCode.tooLong, max: NewsContract.categoryDescriptionMax));
      }
    }
    return out;
  }

  static void _spans(List<TextSpanData> spans, void Function(NewsIssueCode, {int? max}) issue, {required bool requireText}) {
    if (spans.length > NewsContract.spansMax) issue(NewsIssueCode.tooMany, max: NewsContract.spansMax);
    final text = spans.map((s) => s.text).join();
    if (requireText && text.trim().isEmpty) issue(NewsIssueCode.emptyBlock);
    if (text.length > NewsContract.blockTextMax) issue(NewsIssueCode.tooLong, max: NewsContract.blockTextMax);
    for (final s in spans) {
      if (s.href != null && !NewsText.isAllowedHref(s.href!)) {
        issue(NewsIssueCode.linkNotAllowed);
        break;
      }
    }
  }

  static void _image(List<NewsIssue> out, String field, NewsImage? img, String articleId) {
    if (img == null) return;
    final prefix = '${NewsContract.imagePrefix}/$articleId/';
    final name = img.path.startsWith(prefix) ? img.path.substring(prefix.length) : '';
    if (!NewsContract.imageFileName.hasMatch(name) || img.url.isEmpty || img.width <= 0 || img.height <= 0) {
      out.add(NewsIssue(field, NewsIssueCode.invalidImage));
    }
    if (img.alt.trim().isEmpty) out.add(NewsIssue(field, NewsIssueCode.altRequired));
    if (img.alt.length > NewsContract.imageAltMax) out.add(NewsIssue(field, NewsIssueCode.tooLong, max: NewsContract.imageAltMax));
    if ((img.caption ?? '').length > NewsContract.imageCaptionMax) {
      out.add(NewsIssue(field, NewsIssueCode.tooLong, max: NewsContract.imageCaptionMax));
    }
  }
}
