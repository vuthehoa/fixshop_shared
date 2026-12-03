import 'package:dartz/dartz.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fixshop_shared/fixshop_shared.dart';
import 'package:flutter_test/flutter_test.dart';

NewsArticle draft({String id = '', String slug = 'meo-giu-pin', String lang = 'vi', String title = 'Mẹo giữ pin'}) => NewsArticle(
      id: id, lang: lang, translationKey: '', slug: slug, title: title, summary: 'Tóm tắt', categoryId: 'meo-hay',
      body: const [ParagraphBlock(spans: [TextSpanData('Nội dung')])],
    );

void main() {
  late FakeFirebaseFirestore db;
  late NewsRepository news;
  setUp(() {
    db = FakeFirebaseFirestore();
    news = NewsRepository(firestore: db, clock: () => DateTime(2026, 12, 3, 12));
  });

  group('NewsRepository', () {
    test('create writes the article and its slug key in one batch', () async {
      final r = await news.saveArticle(draft(), actorUid: 'm1');
      final a = r.getOrElse(() => throw r);
      expect(a.id, isNotEmpty);
      expect(a.translationKey, a.id);
      final key = await db.collection('news_slugs').doc('vi__meo-giu-pin').get();
      expect(key.data(), {'articleId': a.id});
      final raw = (await db.collection('news_articles').doc(a.id).get()).data()!;
      expect(raw['createdBy'], 'm1');
      expect(raw['titleSearch'], 'meo giu pin');
      expect(raw['schemaVersion'], 1);
    });

    test('slug change creates the new key and releases the old one; taken slug fails', () async {
      final a = (await news.saveArticle(draft(), actorUid: 'm1')).getOrElse(() => throw 'x');
      final b = (await news.saveArticle(draft(slug: 'bai-khac', title: 'Bài khác'), actorUid: 'm1')).getOrElse(() => throw 'x');
      final moved = await news.saveArticle(a.copyWith(slug: 'meo-moi'), actorUid: 'm2', previous: a);
      expect(moved.isRight(), isTrue);
      expect((await db.collection('news_slugs').doc('vi__meo-giu-pin').get()).exists, isFalse);
      expect((await db.collection('news_slugs').doc('vi__meo-moi').get()).data(), {'articleId': a.id});
      final clash = await news.saveArticle(b.copyWith(slug: 'meo-moi'), actorUid: 'm2', previous: b);
      expect(clash, const Left<Failure, NewsArticle>(NewsSlugTakenFailure()));
      // same slug in the other language is allowed
      expect((await news.saveArticle(draft(slug: 'meo-moi', lang: 'en', title: 'Battery tips'), actorUid: 'm1')).isRight(), isTrue);
      expect((await news.isSlugAvailable('vi', 'meo-moi')).getOrElse(() => true), isFalse);
      expect((await news.isSlugAvailable('vi', 'meo-moi', articleId: a.id)).getOrElse(() => false), isTrue);
    });

    test('validation failure writes nothing', () async {
      final r = await news.saveArticle(draft(slug: 'tuyen-dung'), actorUid: 'm1');
      expect(r.fold((f) => f is NewsValidationFailure && f.issues.any((i) => i.code == NewsIssueCode.reservedSlug), (_) => false), isTrue);
      expect((await db.collection('news_articles').get()).docs, isEmpty);
      expect((await db.collection('news_slugs').get()).docs, isEmpty);
    });

    test('publishNow stamps publishAt/publishedAt with server time', () async {
      final a = (await news.saveArticle(draft(), actorUid: 'm1')).getOrElse(() => throw 'x');
      final p = (await news.saveArticle(a, actorUid: 'm1', previous: a, publishNow: true)).getOrElse(() => throw 'x');
      expect(p.status, NewsStatus.published);
      expect(p.publishAt, isNotNull);
      expect(p.publishedAt, isNotNull);
      final hidden = (await news.hide(p, actorUid: 'm1')).getOrElse(() => throw 'x');
      expect(hidden.status, NewsStatus.hidden);
      expect(hidden.createdBy, 'm1');
    });

    test('deleteDraft removes article + slug key; published cannot be deleted', () async {
      final a = (await news.saveArticle(draft(), actorUid: 'm1')).getOrElse(() => throw 'x');
      expect((await news.deleteDraft(a.copyWith(status: NewsStatus.published))).isLeft(), isTrue);
      expect((await news.deleteDraft(a)).isRight(), isTrue);
      expect((await db.collection('news_articles').doc(a.id).get()).exists, isFalse);
      expect((await db.collection('news_slugs').doc('vi__meo-giu-pin').get()).exists, isFalse);
    });

    test('list: server-side filters + prefix search', () async {
      await news.saveArticle(draft(), actorUid: 'm1');
      await news.saveArticle(draft(slug: 'thay-man', title: 'Thay màn hình'), actorUid: 'm1');
      await news.saveArticle(draft(slug: 'battery', title: 'Battery', lang: 'en'), actorUid: 'm1');
      final vi = (await news.listArticles(const NewsArticleFilter(lang: 'vi'))).getOrElse(() => throw 'x');
      expect(vi.items.map((e) => e.lang).toSet(), {'vi'});
      expect(vi.items.length, 2);
      final search = (await news.listArticles(const NewsArticleFilter(titlePrefix: 'THAY'))).getOrElse(() => throw 'x');
      expect(search.items.single.slug, 'thay-man');
    });

    test('categories: create, duplicate code rejected, invalid rejected', () async {
      const c = NewsCategory(code: 'tuyen-dung', name: {'vi': 'Tuyển dụng', 'en': 'Careers'});
      expect((await news.saveCategory(c, actorUid: 'a', isCreate: true)).isRight(), isTrue);
      expect((await news.saveCategory(c, actorUid: 'a', isCreate: true)), const Left<Failure, NewsCategory>(NewsSlugTakenFailure()));
      expect((await news.saveCategory(const NewsCategory(code: 'Bad', name: {}), actorUid: 'a', isCreate: true)).isLeft(), isTrue);
      final list = (await news.listCategories()).getOrElse(() => throw 'x');
      expect(list.single.nameIn('en'), 'Careers');
    });
  });

  group('RecruitmentRepository', () {
    late RecruitmentRepository rec;
    setUp(() async {
      rec = RecruitmentRepository(firestore: db);
      for (final (id, status, type, levels) in [
        ('u1', 'NEW', 'individual', ['LV1']),
        ('u2', 'NEW', 'shop', ['LV3']),
        ('u3', 'CONTACTING', 'shop', ['LV1', 'LV3']),
      ]) {
        await db.collection('technician_applications').doc(id).set({
          'uid': id, 'status': status, 'applicantType': type, 'levelsClaimed': levels, 'phone': '0905555538',
          'area': 'q10', 'province': 'hcm', 'fullName': 'A $id', 'specialties': ['screen'], 'brands': ['apple'],
          'experienceYears': 1, 'locale': 'vi', 'createdAt': DateTime(2026, 12, int.parse(id.substring(1))),
        });
      }
    });

    test('server-side filters; at most status + one secondary filter', () async {
      final shops = (await rec.list(const ApplicationFilter(status: 'NEW', applicantType: 'shop'))).getOrElse(() => throw 'x');
      expect(shops.items.map((e) => e.id), ['u2']);
      final lv3 = (await rec.list(const ApplicationFilter(level: 'LV3'))).getOrElse(() => throw 'x');
      expect(lv3.items.map((e) => e.id), ['u3', 'u2']); // newest first
      expect(const ApplicationFilter(applicantType: 'shop', area: 'q1', level: 'LV1').effective,
          const ApplicationFilter(applicantType: 'shop'));
    });

    test('apply writes the update and its event together; history lists it', () async {
      final app = (await rec.get('u1')).getOrElse(() => throw 'x');
      final r = await rec.apply(app, const LevelVerificationChange('LV1', 'verified'), actorUid: 'm1', actorRole: 'manager');
      final updated = r.getOrElse(() => throw r);
      expect(updated.verifiedLevels, {'LV1': 'verified'});
      final h = (await rec.history('u1')).getOrElse(() => throw 'x');
      expect(h.single.type, 'level');
      expect(h.single.to, 'verified');
      expect(h.single.actorUid, 'm1');
      final raw = (await db.collection('technician_applications').doc('u1').get()).data()!;
      expect(raw['lastEventId'], h.single.id);
      final bad = await rec.apply(updated, const StatusChange('APPROVED'), actorUid: 'm1', actorRole: 'manager');
      expect(bad, const Left<Failure, TechnicianApplication>(InvalidApplicationChangeFailure('transition_not_allowed')));
    });
  });
}
