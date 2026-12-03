import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixshop_shared/fixshop_shared.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _contract() =>
    jsonDecode(File('contract/news_recruitment_v1.json').readAsStringSync()) as Map<String, dynamic>;

List<String> _l(Object? v) => (v as List).cast<String>();

NewsArticle _article({
  String id = 'a1',
  NewsStatus status = NewsStatus.draft,
  List<ContentBlock> body = const [ParagraphBlock(spans: [TextSpanData('Nội dung bài viết.')])],
  NewsKind kind = NewsKind.article,
  String slug = 'meo-giu-pin-iphone',
  NewsImage? cover,
  DateTime? publishAt,
  String summary = 'Tóm tắt',
  NewsPlacement placement = NewsPlacement.none,
}) =>
    NewsArticle(
      id: id,
      lang: 'vi',
      translationKey: id,
      kind: kind,
      slug: slug,
      title: 'Mẹo giữ pin iPhone',
      summary: summary,
      body: body,
      cover: cover,
      categoryId: 'meo-hay',
      status: status,
      publishAt: publishAt,
      placement: placement,
    );

NewsImage _img(String id, {String alt = 'Thay pin iPhone tại FixShop', String name = '1.webp'}) =>
    NewsImage(path: 'content/news/$id/$name', url: 'https://firebasestorage.googleapis.com/x', alt: alt, width: 1600, height: 900);

Set<NewsIssueCode> _codes(List<NewsIssue> i) => i.map((e) => e.code).toSet();

void main() {
  group('contract parity (Dart ↔ contract/news_recruitment_v1.json)', () {
    final c = _contract();
    final news = c['news'] as Map<String, dynamic>;
    final rec = c['recruitment'] as Map<String, dynamic>;
    final lim = news['limits'] as Map<String, dynamic>;
    final rlim = rec['limits'] as Map<String, dynamic>;

    test('version + collections + storage', () {
      expect(c['version'], NewsContract.version);
      final col = c['collections'] as Map<String, dynamic>;
      expect(col['newsCategories'], NewsContract.categoriesCollection);
      expect(col['newsArticles'], NewsContract.articlesCollection);
      expect(col['newsSlugs'], NewsContract.slugsCollection);
      expect(col['technicianApplications'], RecruitmentContract.applicationsCollection);
      expect(col['technicianApplicationKeys'], RecruitmentContract.applicationKeysCollection);
      expect(col['technicianApplicationEvents'], RecruitmentContract.eventsSubcollection);
      expect(FirestoreConstants.newsArticles, NewsContract.articlesCollection);
      expect(FirestoreConstants.technicianApplications, RecruitmentContract.applicationsCollection);
      final st = c['storage'] as Map<String, dynamic>;
      expect(st['newsImagePrefix'], NewsContract.imagePrefix);
      expect(st['imageFileNamePattern'], NewsContract.imageFileName.pattern);
      expect(st['maxImageBytes'], NewsContract.maxImageBytes);
      expect(_l(st['imageContentTypes']), NewsContract.imageContentTypes);
    });

    test('news enums, patterns and limits', () {
      expect(_l(news['langs']), NewsContract.langs);
      expect(_l(news['statuses']), NewsStatus.values.map((e) => e.name).toList());
      expect(_l(news['kinds']), NewsKind.values.map((e) => e.name).toList());
      expect(news['slugPattern'], NewsContract.slugPattern.pattern);
      expect(_l(news['reservedSlugs']), NewsContract.reservedSlugs);
      expect(news['categoryCodePattern'], NewsContract.categoryCodePattern.pattern);
      expect(news['youtubeIdPattern'], NewsContract.youtubeId.pattern);
      expect(_l(news['linkSchemes']), NewsContract.linkSchemes);
      expect(news['internalLinkPattern'], NewsContract.internalLink.pattern);
      expect(_l(news['ctaKinds']), ['apply', 'hotline', 'booking']);
      final dart = {
        'slug': NewsContract.slugMax, 'title': NewsContract.titleMax, 'summary': NewsContract.summaryMax,
        'metaTitle': NewsContract.metaTitleMax, 'metaDescription': NewsContract.metaDescriptionMax,
        'authorName': NewsContract.authorNameMax, 'tags': NewsContract.tagsMax, 'tag': NewsContract.tagMax,
        'categoryCode': NewsContract.categoryCodeMax, 'categoryName': NewsContract.categoryNameMax,
        'categoryDescription': NewsContract.categoryDescriptionMax, 'imageAlt': NewsContract.imageAltMax,
        'imageCaption': NewsContract.imageCaptionMax, 'blocks': NewsContract.blocksMax,
        'blockText': NewsContract.blockTextMax, 'spans': NewsContract.spansMax, 'listItems': NewsContract.listItemsMax,
        'tableRows': NewsContract.tableRowsMax, 'tableCols': NewsContract.tableColsMax,
        'tableCell': NewsContract.tableCellMax, 'url': NewsContract.urlMax, 'priorityMin': NewsContract.priorityMin,
        'priorityMax': NewsContract.priorityMax, 'bodyBytes': NewsContract.bodyBytesMax,
      };
      expect(lim, dart);
    });

    test('every block type in the contract has a Dart class (and nothing else)', () {
      final types = _l(news['blockTypes']);
      for (final t in types) {
        final b = ContentBlock.fromJson({'t': t, 'kind': 'apply'});
        expect(b, isNot(isA<UnknownBlock>()), reason: t);
      }
      expect(ContentBlock.fromJson(const {'t': 'html', 'raw': '<script>'}), isA<UnknownBlock>());
    });

    test('recruitment enums, codes and limits', () {
      expect(_l(rec['applicantTypes']), RecruitmentContract.applicantTypes);
      expect(_l(rec['levels']), RecruitmentContract.levels);
      expect(_l(rec['verificationStates']), RecruitmentContract.verificationStates);
      expect(_l(rec['statuses']), RecruitmentContract.statuses);
      expect((rec['transitions'] as Map).map((k, v) => MapEntry(k, _l(v))), RecruitmentContract.transitions);
      expect(_l(rec['eventTypes']), RecruitmentContract.eventTypes);
      expect(_l(rec['provinces']), RecruitmentContract.provinces);
      expect(_l(rec['areas']), RecruitmentContract.areas);
      expect(_l(rec['specialties']), RecruitmentContract.specialties);
      expect(_l(rec['brands']), RecruitmentContract.brands);
      expect((rec['families'] as Map).map((k, v) => MapEntry(k, _l(v))), RecruitmentContract.families);
      expect(rec['phonePattern'], RecruitmentContract.phonePattern.pattern);
      expect(rlim, {
        'fullName': RecruitmentContract.fullNameMax, 'email': RecruitmentContract.emailMax,
        'areaNote': RecruitmentContract.areaNoteMax, 'modelsNote': RecruitmentContract.modelsNoteMax,
        'capabilityNote': RecruitmentContract.capabilityNoteMax, 'equipmentNote': RecruitmentContract.equipmentNoteMax,
        'evidenceLinks': RecruitmentContract.evidenceLinksMax, 'url': RecruitmentContract.urlMax,
        'experienceYearsMax': RecruitmentContract.experienceYearsMax, 'staffNote': RecruitmentContract.staffNoteMax,
        'consentVersion': RecruitmentContract.consentVersionMax,
      });
      // Every status is reachable and every transition target is a status.
      for (final e in RecruitmentContract.transitions.entries) {
        expect(RecruitmentContract.statuses, contains(e.key));
        for (final t in e.value) {
          expect(RecruitmentContract.statuses, contains(t));
        }
      }
    });

    test('the public contract file contains no phone numbers, emails or URLs', () {
      final raw = File('contract/news_recruitment_v1.json').readAsStringSync();
      expect(RegExp(r'0[35789][0-9]{8}').hasMatch(raw), isFalse);
      expect(RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+').hasMatch(raw), isFalse);
      expect(RegExp(r'https?://').hasMatch(raw), isFalse);
    });
  });

  group('ContentBlocks v1', () {
    test('round-trips every block type through JSON', () {
      const blocks = <ContentBlock>[
        HeadingBlock(level: 2, text: 'Vì sao pin chai?'),
        HeadingBlock(level: 3, text: 'Dấu hiệu'),
        ParagraphBlock(spans: [
          TextSpanData('Xem '),
          TextSpanData('bảng giá', bold: true, href: '/dich-vu/apple'),
          TextSpanData(' ngay.', italic: true),
        ]),
        ListBlock(ordered: false, items: [[TextSpanData('Một')], [TextSpanData('Hai')]]),
        ListBlock(ordered: true, items: [[TextSpanData('Bước 1')]]),
        QuoteBlock(spans: [TextSpanData('Kiểm tra trước khi sửa.')], cite: 'FixShop'),
        ImageBlock(path: 'content/news/a1/1.webp', url: 'https://x/y', alt: 'Ảnh', caption: 'Chú thích', width: 1600, height: 900),
        TableBlock(head: ['Dịch vụ', 'Thời gian'], rows: [['Thay pin', '30 phút']]),
        VideoBlock(provider: 'youtube', id: 'dQw4w9WgXcQ', title: 'Video'),
        LevelsBlock(),
        CtaBlock(kind: 'apply'),
      ];
      final json = jsonDecode(jsonEncode(ContentBlock.listToJson(blocks)));
      expect(ContentBlock.listFromJson(json), blocks);
    });

    test('malformed input never throws; unknown types are preserved but flagged', () {
      final parsed = ContentBlock.listFromJson([
        'not a map',
        {'t': 'p', 'spans': 'nope'},
        {'t': 'script', 'src': 'x'},
        {'t': 'img'},
      ]);
      expect(parsed.length, 3);
      expect(parsed[0], const ParagraphBlock(spans: []));
      expect(parsed[1], isA<UnknownBlock>());
      expect(ContentBlock.listFromJson(null), isEmpty);
    });
  });

  group('NewsText', () {
    test('slugify Vietnamese titles', () {
      expect(NewsText.slugify('Tuyển Cộng Tác Viên Kỹ Thuật Sửa Chữa Điện Thoại'),
          'tuyen-cong-tac-vien-ky-thuat-sua-chua-dien-thoai');
      expect(NewsText.slugify('  Ép kính Samsung — giá bao nhiêu?  '), 'ep-kinh-samsung-gia-bao-nhieu');
      expect(NewsText.slugify('ĐỔI PIN iPhone 15 Pro Max'), 'doi-pin-iphone-15-pro-max');
      // decomposed (NFD) input: "e" + combining acute
      expect(NewsText.slugify('Méo hay'), 'meo-hay');
      expect(NewsText.slugify('a' * 200).length, lessThanOrEqualTo(NewsContract.slugMax));
      expect(NewsContract.slugPattern.hasMatch(NewsText.slugify('Hello, World! 2026')), isTrue);
    });

    test('search key + reading time', () {
      expect(NewsText.searchKey('  Mẹo   Giữ Pin '), 'meo giu pin');
      final words = List.filled(450, 'chữ').join(' ');
      expect(NewsText.readingMinutes('', '', [ParagraphBlock(spans: [TextSpanData(words)])]), 3);
      expect(NewsText.readingMinutes('', '', const []), 1);
    });

    test('link allowlist', () {
      for (final ok in ['/dich-vu/apple', '/tin-tuc/abc?x=1#y', 'https://fixshop.vn', 'http://example.com/a', 'tel:0905555538', 'mailto:a@b.vn']) {
        expect(NewsText.isAllowedHref(ok), isTrue, reason: ok);
      }
      for (final bad in ['javascript:alert(1)', 'JAVASCRIPT:alert(1)', 'data:text/html,x', '//evil.com', 'ftp://x', 'https://', ' https://x.com', 'vbscript:x', '', 'tel:']) {
        expect(NewsText.isAllowedHref(bad), isFalse, reason: bad);
      }
    });

    test('youtube id extraction', () {
      const id = 'dQw4w9WgXcQ';
      for (final s in [id, 'https://www.youtube.com/watch?v=$id', 'https://youtu.be/$id', 'https://youtube.com/shorts/$id', 'https://www.youtube-nocookie.com/embed/$id', 'https://m.youtube.com/watch?v=$id&t=3']) {
        expect(NewsText.youtubeId(s), id, reason: s);
      }
      for (final s in ['https://vimeo.com/123', 'https://evil.com/watch?v=$id', 'abc', 'https://youtu.be/short']) {
        expect(NewsText.youtubeId(s), isNull, reason: s);
      }
    });
  });

  group('NewsValidator', () {
    test('a valid draft has no issues', () {
      expect(NewsValidator.validateArticle(_article(cover: _img('a1'))), isEmpty);
    });

    test('slug rules: pattern, reserved, required', () {
      expect(_codes(NewsValidator.validateArticle(_article(slug: 'Bad Slug'))), contains(NewsIssueCode.invalidPattern));
      expect(_codes(NewsValidator.validateArticle(_article(slug: 'tuyen-dung'))), contains(NewsIssueCode.reservedSlug));
      expect(_codes(NewsValidator.validateArticle(_article(slug: 'danh-muc'))), contains(NewsIssueCode.reservedSlug));
      expect(_codes(NewsValidator.validateArticle(_article(slug: ''))), contains(NewsIssueCode.required));
    });

    test('publishing requires publishAt, summary and body', () {
      final i = NewsValidator.validateArticle(_article(status: NewsStatus.published, body: const [], summary: ''));
      expect(_codes(i), containsAll([NewsIssueCode.publishAtRequired, NewsIssueCode.required]));
      expect(i.map((e) => e.field), containsAll(['publishAt', 'summary', 'body']));
      final now = DateTime(2026, 12, 5);
      expect(NewsValidator.validateArticle(_article(status: NewsStatus.published, publishAt: DateTime(2026, 12, 4)), now: now), isEmpty);
    });

    test('publishing with a future publishAt is rejected (Rules R-1: no scheduling in phase 1)', () {
      final now = DateTime(2026, 12, 3, 12);
      final i = NewsValidator.validateArticle(_article(status: NewsStatus.published, publishAt: DateTime(2026, 12, 4)), now: now);
      expect(i, contains(const NewsIssue('publishAt', NewsIssueCode.publishAtInFuture)));
      // a draft may carry a future date (planning), it just cannot be published yet
      expect(NewsValidator.validateArticle(_article(publishAt: DateTime(2026, 12, 4)), now: now), isEmpty);
    });

    test('images: alt required, path must be under content/news/{articleId}/', () {
      expect(_codes(NewsValidator.validateArticle(_article(cover: _img('a1', alt: ' ')))), contains(NewsIssueCode.altRequired));
      expect(_codes(NewsValidator.validateArticle(_article(cover: _img('OTHER')))), contains(NewsIssueCode.invalidImage));
      expect(_codes(NewsValidator.validateArticle(_article(cover: _img('a1', name: 'x.svg')))), contains(NewsIssueCode.invalidImage));
      final body = [const ImageBlock(path: 'content/news/a1/2.png', url: 'u', alt: '', width: 10, height: 10)];
      final issues = NewsValidator.validateArticle(_article(body: body));
      expect(issues.single, const NewsIssue('body', NewsIssueCode.altRequired, index: 0));
    });

    test('body: disallowed link, empty block, unknown block, video, table shape, levels only in recruitment', () {
      final body = <ContentBlock>[
        const ParagraphBlock(spans: [TextSpanData('x', href: 'javascript:alert(1)')]),
        const HeadingBlock(level: 2, text: ' '),
        const UnknownBlock({'t': 'html'}),
        const VideoBlock(provider: 'vimeo', id: 'dQw4w9WgXcQ', title: 'v'),
        const TableBlock(head: ['a', 'b'], rows: [['1']]),
        const LevelsBlock(),
        const CtaBlock(kind: 'pay'),
      ];
      final i = NewsValidator.validateArticle(_article(body: body));
      expect(i, containsAll(const [
        NewsIssue('body', NewsIssueCode.linkNotAllowed, index: 0),
        NewsIssue('body', NewsIssueCode.emptyBlock, index: 1),
        NewsIssue('body', NewsIssueCode.unknownBlock, index: 2),
        NewsIssue('body', NewsIssueCode.invalidVideo, index: 3),
        NewsIssue('body', NewsIssueCode.invalidPattern, index: 4),
        NewsIssue('body', NewsIssueCode.levelsOnlyInRecruitment, index: 5),
        NewsIssue('body', NewsIssueCode.invalidCta, index: 6),
      ]));
      expect(NewsValidator.validateArticle(_article(kind: NewsKind.recruitment, body: const [LevelsBlock(), CtaBlock(kind: 'apply')])), isEmpty);
    });

    test('placement window and priority', () {
      final i = NewsValidator.validateArticle(_article(
          placement: NewsPlacement(featured: true, priority: 101, startAt: DateTime(2026, 12, 10), endAt: DateTime(2026, 12, 1))));
      expect(_codes(i), containsAll([NewsIssueCode.priorityOutOfRange, NewsIssueCode.placementWindowInvalid]));
      final p = NewsPlacement(featured: true, home: true, startAt: DateTime(2026, 12, 1), endAt: DateTime(2026, 12, 31));
      expect(p.isActiveAt(DateTime(2026, 12, 15)), isTrue);
      expect(p.isActiveAt(DateTime(2026, 12, 31)), isFalse);
      expect(p.isActiveAt(DateTime(2026, 11, 30)), isFalse);
    });

    test('display state: scheduled = published with future publishAt', () {
      final now = DateTime(2026, 12, 3, 12);
      expect(_article(status: NewsStatus.published, publishAt: DateTime(2026, 12, 4)).displayStateAt(now), NewsDisplayState.scheduled);
      expect(_article(status: NewsStatus.published, publishAt: DateTime(2026, 12, 1)).displayStateAt(now), NewsDisplayState.published);
      expect(_article(status: NewsStatus.hidden).displayStateAt(now), NewsDisplayState.hidden);
    });

    test('category validation', () {
      expect(NewsValidator.validateCategory(const NewsCategory(code: 'tuyen-dung', name: {'vi': 'Tuyển dụng', 'en': 'Careers'})), isEmpty);
      final i = NewsValidator.validateCategory(const NewsCategory(code: 'Tuyển Dụng', name: {'en': 'Careers', 'fr': 'x'}));
      expect(i.map((e) => '${e.field}:${e.code.name}'), containsAll(['code:invalidPattern', 'name.vi:required', 'name.fr:invalidLang']));
    });
  });

  group('Firestore mapping', () {
    test('article toMap derives titleSearch/readingMinutes and stamps server time', () {
      final a = _article(cover: _img('a1'), publishAt: DateTime.utc(2026, 12, 4), status: NewsStatus.published);
      final m = NewsArticleMapper.toMap(a, actorUid: 'u1', isCreate: true);
      expect(m['schemaVersion'], 1);
      expect(m['titleSearch'], 'meo giu pin iphone');
      expect(m['readingMinutes'], 1);
      expect(m['updatedAt'], isA<FieldValue>());
      expect(m['createdAt'], isA<FieldValue>());
      expect(m['createdBy'], 'u1');
      expect(m['publishAt'], Timestamp.fromDate(DateTime.utc(2026, 12, 4)));
      final update = NewsArticleMapper.toMap(a, actorUid: 'u2', isCreate: false);
      expect(update.containsKey('createdAt'), isFalse);
      expect(update.containsKey('createdBy'), isFalse);
      // read back (server timestamps resolved to Timestamps)
      final stored = {...m, 'createdAt': Timestamp.now(), 'updatedAt': Timestamp.now()};
      final back = NewsArticleMapper.fromMap('a1', stored);
      expect(back.body, a.body);
      expect(back.cover, a.cover);
      expect(back.publishAt, DateTime.utc(2026, 12, 4).toLocal());
      expect(back.status, NewsStatus.published);
    });

    test('category toMap drops empty translations', () {
      final m = NewsCategoryMapper.toMap(const NewsCategory(code: 'meo-hay', name: {'vi': 'Mẹo hay', 'en': ' '}), actorUid: 'u', isCreate: false);
      expect(m['name'], {'vi': 'Mẹo hay'});
      expect(m.containsKey('createdAt'), isFalse);
    });
  });

  group('Recruitment', () {
    const app = TechnicianApplication(
      id: 'uid1', applicantType: 'shop', fullName: 'Nguyễn Văn A', phone: '0905555538', province: 'hcm', area: 'q10',
      levelsClaimed: ['LV1', 'LV2', 'LV3'], specialties: ['screen'], brands: ['apple'], experienceYears: 5, locale: 'vi',
      status: 'NEW',
    );

    test('phone normalization + masking', () {
      for (final s in ['0905555538', '+84 905 555 538', '84905555538', '090.555.5538', '(090) 555-5538']) {
        expect(RecruitmentContract.normalizePhone(s), '0905555538', reason: s);
      }
      for (final s in ['0105555538', '12345', '09055555389', '']) {
        expect(RecruitmentContract.normalizePhone(s), isNull, reason: s);
      }
      expect(app.maskedPhone, '090 xxx x538');
    });

    test('claimed levels never imply verified levels (LV3 never auto-verified)', () {
      expect(app.verifiedLevelCodes, isEmpty);
      for (final l in RecruitmentContract.levels) {
        expect(app.verificationOf(l), 'unassessed');
      }
    });

    test('status transitions follow the contract', () {
      expect(RecruitmentContract.canTransition('NEW', 'CONTACTING'), isTrue);
      expect(RecruitmentContract.canTransition('NEW', 'APPROVED'), isFalse);
      expect(RecruitmentContract.canTransition('APPROVED', 'INACTIVE'), isTrue);
      expect(RecruitmentContract.canTransition('NOPE', 'NEW'), isFalse);
    });

    test('change builder: update + audit event in one unit, per-level verification', () {
      final r = ApplicationChangeBuilder.build(
          current: app, change: const LevelVerificationChange('LV1', 'verified'), eventId: 'e1', actorUid: 'm1', actorRole: 'manager');
      expect(r.update['verifiedLevels.LV1'], 'verified');
      expect(r.update.keys.toSet(), {'verifiedLevels.LV1', 'lastEventId', 'updatedAt', 'updatedBy'});
      expect(r.update['lastEventId'], 'e1');
      expect(r.update['updatedBy'], 'm1');
      expect(r.event, containsPair('type', 'level'));
      expect(r.event, containsPair('level', 'LV1'));
      expect(r.event, containsPair('from', 'unassessed'));
      expect(r.event, containsPair('to', 'verified'));
      expect(r.event, containsPair('actorUid', 'm1'));
      expect(r.event['at'], isA<FieldValue>());

      final s = ApplicationChangeBuilder.build(current: app, change: const StatusChange('CONTACTING'), eventId: 'e2', actorUid: 'm1', actorRole: 'manager');
      expect(s.update['status'], 'CONTACTING');
      expect(s.event['from'], 'NEW');

      final n = ApplicationChangeBuilder.build(current: app, change: const NoteChange('  Gọi lại thứ 2 '), eventId: 'e3', actorUid: 'm1', actorRole: 'admin');
      expect(n.update['staffNote'], 'Gọi lại thứ 2');

      final a = ApplicationChangeBuilder.build(current: app, change: const AssigneeChange('m2'), eventId: 'e4', actorUid: 'm1', actorRole: 'admin');
      expect(a.update['assigneeUid'], 'm2');
      expect(a.event['from'], isNull);
    });

    test('change builder rejects invalid changes', () {
      void bad(ApplicationChange c, String reason) => expect(
          () => ApplicationChangeBuilder.build(current: app, change: c, eventId: 'e', actorUid: 'm', actorRole: 'manager'),
          throwsA(isA<InvalidApplicationChange>().having((e) => e.reason, 'reason', reason)));
      bad(const StatusChange('APPROVED'), 'transition_not_allowed');
      bad(const StatusChange('DONE'), 'unknown_status');
      bad(const LevelVerificationChange('LV4', 'verified'), 'unknown_level');
      bad(const LevelVerificationChange('LV1', 'maybe'), 'unknown_state');
      bad(const LevelVerificationChange('LV1', 'unassessed'), 'no_change');
      bad(const AssigneeChange(null), 'no_change');
      bad(NoteChange('x' * 2001), 'note_too_long');
    });

    test('mapper reads verifiedLevels defensively', () {
      final a = TechnicianApplicationMapper.fromMap('u', {
        'phone': '0905555538', 'status': 'VERIFYING', 'levelsClaimed': ['LV3'],
        'verifiedLevels': {'LV1': 'verified', 'LV3': 'pending', 'bad': 3},
      });
      expect(a.verifiedLevels, {'LV1': 'verified', 'LV3': 'pending'});
      expect(a.verifiedLevelCodes, ['LV1']);
    });
  });

  group('permissions', () {
    test('news + recruitment: admin and manager only; draft delete admin only', () {
      const p = [Permission.manageNews, Permission.publishNews, Permission.manageRecruitment];
      for (final x in p) {
        expect(RolePermissions.of(UserRole.admin), contains(x));
        expect(RolePermissions.of(UserRole.manager), contains(x));
        expect(RolePermissions.of(UserRole.reception), isNot(contains(x)));
        expect(RolePermissions.of(UserRole.technician), isNot(contains(x)));
        expect(RolePermissions.of(UserRole.customer), isNot(contains(x)));
      }
      expect(RolePermissions.of(UserRole.admin), contains(Permission.deleteNewsDraft));
      expect(RolePermissions.of(UserRole.manager), isNot(contains(Permission.deleteNewsDraft)));
    });
  });
}
