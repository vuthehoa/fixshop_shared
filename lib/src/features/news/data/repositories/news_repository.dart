import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/utils/paginated_result.dart';
import '../../domain/entities/news_article.dart';
import '../../domain/entities/news_category.dart';
import '../../domain/news_contract.dart';
import '../../domain/services/news_text.dart';
import '../../domain/services/news_validator.dart';
import '../models/news_models.dart';

/// Validation failed before anything was written; [issues] drive the editor.
class NewsValidationFailure extends Failure {
  const NewsValidationFailure(this.issues) : super('news_validation');
  final List<NewsIssue> issues;
  @override
  List<Object> get props => [message, issues];
}

/// The slug is already used by another article in the same language.
class NewsSlugTakenFailure extends Failure {
  const NewsSlugTakenFailure() : super('news_slug_taken');
}

/// Server-side list filter for the CMS. Firestore needs a composite index per
/// combination (fixshop_cms firestore.indexes.json, R-1): any of lang/status/
/// category ordered by `updatedAt desc`. A title prefix search ignores the
/// other filters (ordered by `titleSearch`).
class NewsArticleFilter extends Equatable {
  const NewsArticleFilter({this.lang, this.status, this.categoryId, this.titlePrefix, this.pageSize = 20});
  final String? lang;
  final NewsStatus? status;
  final String? categoryId;
  final String? titlePrefix;
  final int pageSize;

  NewsArticleFilter copyWith({
    String? lang, bool clearLang = false,
    NewsStatus? status, bool clearStatus = false,
    String? categoryId, bool clearCategory = false,
    String? titlePrefix,
  }) =>
      NewsArticleFilter(
        lang: clearLang ? null : (lang ?? this.lang),
        status: clearStatus ? null : (status ?? this.status),
        categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
        titlePrefix: titlePrefix ?? this.titlePrefix,
        pageSize: pageSize,
      );

  @override
  List<Object?> get props => [lang, status, categoryId, titlePrefix, pageSize];
}

/// News data access for the CMS (admin/manager — Rules R-1).
///
/// Every article write is ONE batch: the article plus its
/// `news_slugs/{lang}__{slug}` key (and the release of the old key when the
/// slug changes), exactly what the Rules require.
class NewsRepository {
  NewsRepository({required FirebaseFirestore firestore, FirebaseStorage? storage, DateTime Function()? clock})
      : _db = firestore,
        _storage = storage,
        _clock = clock ?? DateTime.now;

  final FirebaseFirestore _db;
  final FirebaseStorage? _storage;
  final DateTime Function() _clock;

  CollectionReference<Map<String, dynamic>> get _articles => _db.collection(NewsContract.articlesCollection);
  CollectionReference<Map<String, dynamic>> get _categories => _db.collection(NewsContract.categoriesCollection);
  DocumentReference<Map<String, dynamic>> _slug(String lang, String slug) =>
      _db.collection(NewsContract.slugsCollection).doc(NewsContract.slugKey(lang, slug));

  /// New article id (doc id) — also the Storage folder for its images.
  String newArticleId() => _articles.doc().id;

  // ── Articles ─────────────────────────────────────────────────────────────
  /// Filter + order only; the caller applies the cursor, then `limit`.
  Query<Map<String, dynamic>> buildListQuery(NewsArticleFilter f) {
    final prefix = NewsText.searchKey(f.titlePrefix ?? '');
    if (prefix.isNotEmpty) {
      return _articles.orderBy('titleSearch').startAt([prefix]).endAt(['$prefix\uf8ff']);
    }
    Query<Map<String, dynamic>> q = _articles;
    if (f.lang != null) q = q.where('lang', isEqualTo: f.lang);
    if (f.status != null) q = q.where('status', isEqualTo: f.status!.name);
    if (f.categoryId != null) q = q.where('categoryId', isEqualTo: f.categoryId);
    return q.orderBy('updatedAt', descending: true);
  }

  Future<Either<Failure, PaginatedResult<NewsArticle>>> listArticles(NewsArticleFilter f, {DocumentSnapshot? startAfter}) =>
      _guard(() async {
        var q = buildListQuery(f);
        if (startAfter != null) q = q.startAfterDocument(startAfter);
        final s = await q.limit(f.pageSize).get();
        return PaginatedResult(
          items: s.docs.map(NewsArticleMapper.fromSnapshot).toList(growable: false),
          lastDocument: s.docs.isEmpty ? null : s.docs.last,
          hasMore: s.docs.length == f.pageSize,
        );
      });

  Future<Either<Failure, NewsArticle>> getArticle(String id) => _guard(() async {
        final s = await _articles.doc(id).get();
        if (!s.exists) throw const _NotFound();
        return NewsArticleMapper.fromSnapshot(s);
      });

  /// All language versions sharing [translationKey] (VI ↔ EN link).
  Future<Either<Failure, List<NewsArticle>>> translations(String translationKey) => _guard(() async {
        final s = await _articles.where('translationKey', isEqualTo: translationKey).get();
        return s.docs.map(NewsArticleMapper.fromSnapshot).toList(growable: false);
      });

  Future<Either<Failure, bool>> isSlugAvailable(String lang, String slug, {String? articleId}) => _guard(() async {
        final s = await _slug(lang, slug).get();
        return !s.exists || s.data()?['articleId'] == articleId;
      });

  /// Create or update. [previous] = the stored version (null on create).
  /// [publishNow]: sets `status = published` with `publishAt`/`publishedAt`
  /// stamped by the SERVER (Rules require `publishAt <= request.time`).
  Future<Either<Failure, NewsArticle>> saveArticle(
    NewsArticle article, {
    required String actorUid,
    NewsArticle? previous,
    bool publishNow = false,
  }) =>
      _guard(() async {
        final isCreate = previous == null;
        final id = article.id.isEmpty ? newArticleId() : article.id;
        var a = article.id == id ? article : _withId(article, id);
        if (publishNow) {
          a = a.copyWith(status: NewsStatus.published, publishAt: _clock().subtract(const Duration(minutes: 5)));
        }
        final issues = NewsValidator.validateArticle(a, articleId: id, now: _clock());
        if (issues.isNotEmpty) throw _Invalid(issues);

        final slugChanged = previous == null || previous.slug != a.slug || previous.lang != a.lang;
        if (slugChanged) {
          final taken = await _slug(a.lang, a.slug).get();
          if (taken.exists && taken.data()?['articleId'] != id) throw const _SlugTaken();
        }

        final data = NewsArticleMapper.toMap(a, actorUid: actorUid, isCreate: isCreate);
        if (publishNow) {
          data['publishAt'] = FieldValue.serverTimestamp();
          data['publishedAt'] = FieldValue.serverTimestamp();
        }
        if (previous != null && (previous.title != a.title || previous.body != a.body)) {
          data['contentUpdatedAt'] = FieldValue.serverTimestamp();
        }

        final b = _db.batch();
        b.set(_articles.doc(id), data, SetOptions(merge: !isCreate));
        if (slugChanged) {
          b.set(_slug(a.lang, a.slug), {'articleId': id});
          if (previous != null) b.delete(_slug(previous.lang, previous.slug));
        }
        await b.commit();
        final saved = await _articles.doc(id).get();
        return NewsArticleMapper.fromSnapshot(saved);
      });

  /// Published content is hidden, never deleted (Rules).
  Future<Either<Failure, NewsArticle>> hide(NewsArticle a, {required String actorUid}) =>
      saveArticle(a.copyWith(status: NewsStatus.hidden), actorUid: actorUid, previous: a);

  /// Admin only, drafts only (Rules) — the slug key is released in the same batch.
  Future<Either<Failure, void>> deleteDraft(NewsArticle a) => _guard(() async {
        if (a.status != NewsStatus.draft) throw const _NotAllowed();
        final b = _db.batch();
        b.delete(_articles.doc(a.id));
        b.delete(_slug(a.lang, a.slug));
        await b.commit();
      });

  /// Uploads to `content/news/{articleId}/{millis}.{ext}` (create-only).
  Future<Either<Failure, NewsImage>> uploadImage({
    required String articleId,
    required Uint8List bytes,
    required String contentType,
    required int width,
    required int height,
    required String alt,
    String? caption,
  }) =>
      _guard(() async {
        final storage = _storage;
        if (storage == null) throw const _NotAllowed();
        final ext = switch (contentType) { 'image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp', _ => '' };
        if (ext.isEmpty || bytes.length > NewsContract.maxImageBytes) throw const _InvalidImage();
        final path = '${NewsContract.imagePrefix}/$articleId/${_clock().millisecondsSinceEpoch}.$ext';
        final ref = storage.ref(path);
        await ref.putData(bytes, SettableMetadata(contentType: contentType));
        final url = await ref.getDownloadURL();
        return NewsImage(path: path, url: url, alt: alt, caption: caption, width: width, height: height);
      });

  // ── Categories ───────────────────────────────────────────────────────────
  Future<Either<Failure, List<NewsCategory>>> listCategories() => _guard(() async {
        final s = await _categories.orderBy('sortOrder').get();
        return s.docs.map(NewsCategoryMapper.fromSnapshot).toList(growable: false);
      });

  Future<Either<Failure, NewsCategory>> saveCategory(NewsCategory c, {required String actorUid, required bool isCreate}) =>
      _guard(() async {
        final issues = NewsValidator.validateCategory(c);
        if (issues.isNotEmpty) throw _Invalid(issues);
        final ref = _categories.doc(c.code);
        if (isCreate && (await ref.get()).exists) throw const _SlugTaken();
        await ref.set(NewsCategoryMapper.toMap(c, actorUid: actorUid, isCreate: isCreate), SetOptions(merge: !isCreate));
        return NewsCategoryMapper.fromSnapshot(await ref.get());
      });

  // ── helpers ──────────────────────────────────────────────────────────────
  NewsArticle _withId(NewsArticle a, String id) => NewsArticle(
        id: id, lang: a.lang, translationKey: a.translationKey.isEmpty ? id : a.translationKey, kind: a.kind,
        slug: a.slug, title: a.title, summary: a.summary, body: a.body, cover: a.cover, ogImage: a.ogImage,
        categoryId: a.categoryId, tags: a.tags, authorName: a.authorName, metaTitle: a.metaTitle,
        metaDescription: a.metaDescription, canonicalUrl: a.canonicalUrl, status: a.status, publishAt: a.publishAt,
        publishedAt: a.publishedAt, contentUpdatedAt: a.contentUpdatedAt, placement: a.placement,
        readingMinutes: a.readingMinutes,
      );

  Future<Either<Failure, T>> _guard<T>(Future<T> Function() body) async {
    try {
      return Right(await body());
    } on _Invalid catch (e) {
      return Left(NewsValidationFailure(e.issues));
    } on _SlugTaken {
      return const Left(NewsSlugTakenFailure());
    } on _NotFound {
      return const Left(NotFoundFailure('news_not_found'));
    } on _NotAllowed {
      return const Left(OperationNotAllowedFailure('news_not_allowed'));
    } on _InvalidImage {
      return const Left(StorageFailure('news_image_invalid'));
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return const Left(OperationNotAllowedFailure('permission-denied'));
      if (e.code == 'unavailable' || e.code == 'resource-exhausted') return Left(NetworkFailure(e.code));
      return Left(ServerFailure(e.code));
    }
  }
}

class _Invalid implements Exception {
  const _Invalid(this.issues);
  final List<NewsIssue> issues;
}

class _SlugTaken implements Exception {
  const _SlugTaken();
}

class _NotFound implements Exception {
  const _NotFound();
}

class _NotAllowed implements Exception {
  const _NotAllowed();
}

class _InvalidImage implements Exception {
  const _InvalidImage();
}
