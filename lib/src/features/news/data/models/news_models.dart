import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/content_block.dart';
import '../../domain/entities/news_article.dart';
import '../../domain/entities/news_category.dart';
import '../../domain/news_contract.dart';
import '../../domain/services/news_text.dart';

DateTime? _date(Object? v) => v is Timestamp ? v.toDate() : (v is DateTime ? v : null);
Timestamp? _ts(DateTime? d) => d == null ? null : Timestamp.fromDate(d);

/// Firestore mapping for `news_articles/{id}` (schemaVersion 1).
///
/// Writes stamp `updatedAt` (and `createdAt` on create) with
/// `FieldValue.serverTimestamp()` — Rules require `== request.time`.
/// `titleSearch` and `readingMinutes` are always derived here, never typed.
abstract final class NewsArticleMapper {
  static NewsArticle fromMap(String id, Map<String, dynamic> d) {
    final p = d['placement'] is Map ? Map<String, dynamic>.from(d['placement'] as Map) : const <String, dynamic>{};
    return NewsArticle(
      id: id,
      lang: d['lang'] as String? ?? 'vi',
      translationKey: d['translationKey'] as String? ?? id,
      kind: NewsKind.fromName(d['kind'] as String?),
      slug: d['slug'] as String? ?? '',
      title: d['title'] as String? ?? '',
      summary: d['summary'] as String? ?? '',
      body: ContentBlock.listFromJson(d['body']),
      cover: NewsImage.maybeFrom(d['cover']),
      ogImage: NewsImage.maybeFrom(d['ogImage']),
      categoryId: d['categoryId'] as String? ?? '',
      tags: (d['tags'] as List?)?.whereType<String>().toList(growable: false) ?? const [],
      authorName: d['authorName'] as String? ?? '',
      metaTitle: d['metaTitle'] as String? ?? '',
      metaDescription: d['metaDescription'] as String? ?? '',
      canonicalUrl: (d['canonicalUrl'] as String?)?.isNotEmpty == true ? d['canonicalUrl'] as String : null,
      status: NewsStatus.fromName(d['status'] as String?),
      publishAt: _date(d['publishAt']),
      publishedAt: _date(d['publishedAt']),
      contentUpdatedAt: _date(d['contentUpdatedAt']),
      placement: NewsPlacement(
        featured: p['featured'] == true,
        home: p['home'] == true,
        priority: (p['priority'] as num?)?.toInt() ?? 0,
        startAt: _date(p['startAt']),
        endAt: _date(p['endAt']),
      ),
      readingMinutes: (d['readingMinutes'] as num?)?.toInt() ?? 1,
      createdAt: _date(d['createdAt']),
      createdBy: d['createdBy'] as String?,
      updatedAt: _date(d['updatedAt']),
      updatedBy: d['updatedBy'] as String?,
    );
  }

  static NewsArticle fromSnapshot(DocumentSnapshot<Map<String, dynamic>> s) => fromMap(s.id, s.data() ?? const {});

  /// Full document for create (`isCreate`) or full replacement on update.
  /// `createdAt`/`createdBy` are only written on create (Rules keep them immutable).
  static Map<String, dynamic> toMap(NewsArticle a, {required String actorUid, required bool isCreate}) {
    final p = a.placement;
    return {
      'schemaVersion': NewsContract.version,
      'lang': a.lang,
      'translationKey': a.translationKey,
      'kind': a.kind.name,
      'slug': a.slug,
      'title': a.title,
      'titleSearch': NewsText.searchKey(a.title),
      'summary': a.summary,
      'body': ContentBlock.listToJson(a.body),
      'cover': a.cover?.toJson(),
      'ogImage': a.ogImage?.toJson(),
      'categoryId': a.categoryId,
      'tags': a.tags,
      'authorName': a.authorName,
      'metaTitle': a.metaTitle,
      'metaDescription': a.metaDescription,
      'canonicalUrl': a.canonicalUrl,
      'status': a.status.name,
      'publishAt': _ts(a.publishAt),
      'publishedAt': _ts(a.publishedAt),
      'contentUpdatedAt': _ts(a.contentUpdatedAt),
      'placement': {
        'featured': p.featured,
        'home': p.home,
        'priority': p.priority,
        'startAt': _ts(p.startAt),
        'endAt': _ts(p.endAt),
      },
      'readingMinutes': NewsText.readingMinutes(a.title, a.summary, a.body),
      if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
      if (isCreate) 'createdBy': actorUid,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': actorUid,
    };
  }
}

abstract final class NewsCategoryMapper {
  static NewsCategory fromMap(String id, Map<String, dynamic> d) => NewsCategory(
        code: id,
        name: _strMap(d['name']),
        description: _strMap(d['description']),
        sortOrder: (d['sortOrder'] as num?)?.toInt() ?? 0,
        status: NewsCategoryStatus.fromName(d['status'] as String?),
        createdAt: _date(d['createdAt']),
        updatedAt: _date(d['updatedAt']),
        updatedBy: d['updatedBy'] as String?,
      );

  static NewsCategory fromSnapshot(DocumentSnapshot<Map<String, dynamic>> s) => fromMap(s.id, s.data() ?? const {});

  static Map<String, dynamic> toMap(NewsCategory c, {required String actorUid, required bool isCreate}) => {
        'code': c.code,
        'name': {for (final e in c.name.entries) if (e.value.trim().isNotEmpty) e.key: e.value.trim()},
        'description': {for (final e in c.description.entries) if (e.value.trim().isNotEmpty) e.key: e.value.trim()},
        'sortOrder': c.sortOrder,
        'status': c.status.name,
        if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': actorUid,
      };

  static Map<String, String> _strMap(Object? raw) => raw is Map
      ? {for (final e in raw.entries) if (e.key is String && e.value is String) e.key as String: e.value as String}
      : const {};
}
