import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fixshop_shared/fixshop_shared.dart';
import 'package:fixshop_shared/src/features/manufacturer/data/models/manufacturer_model.dart';
import 'package:fixshop_shared/src/features/model/data/models/model_model.dart';
import 'package:fixshop_shared/src/features/product_family/data/models/product_family_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

/// `catalog_public/model_index` + `catalog_public/category_summary`: display
/// caches for the customer apps, refreshed after every catalog write.

final _now = DateTime(2026, 12, 5);

RepairServiceVariantEntity _v(String code, int price, {bool enabled = true}) =>
    RepairServiceVariantEntity(
        code: code, name: code, price: price, enabled: enabled);

RepairServiceModel _service(
  String categoryId,
  String modelId, {
  List<RepairServiceVariantEntity>? variants,
  bool enabled = true,
  String id = '',
}) =>
    RepairServiceModel(
      id: id,
      categoryId: categoryId,
      modelId: modelId,
      name: '$categoryId — $modelId',
      enabled: enabled,
      variants: variants ?? [_v('std', 500000)],
      createdAt: _now,
      updatedAt: _now,
      createdBy: 'admin',
    );

class _ThrowingSync extends CatalogPublicSync {
  _ThrowingSync(FakeFirebaseFirestore f) : super(firestore: f);
  @override
  Future<void> syncCategories(Set<String> categoryIds) async =>
      throw StateError('offline');
  @override
  Future<void> upsertModel({
    required String id,
    required String code,
    required String name,
    required String familyId,
    required CatalogStatus status,
  }) async =>
      throw StateError('offline');
}

void main() {
  group('pure', () {
    final services = <String, Map<String, dynamic>>{
      's1': {
        'categoryId': 'screen',
        'modelId': 'ip15',
        'status': 'active',
        'enabled': true,
        'variants': [
          {'code': 'a', 'price': 1200000},
          {'code': 'b', 'price': 900000},
          {'code': 'z', 'price': 0},
        ],
      },
      's2': {
        'categoryId': 'screen',
        'modelId': 'ipad10',
        'status': 'active',
        'enabled': true,
        'variants': [
          {'code': 'a', 'price': 1500000},
        ],
      },
      // Not bookable: every price 0.
      's3': {
        'categoryId': 'screen',
        'modelId': 'ip14',
        'status': 'active',
        'enabled': true,
        'variants': [
          {'code': 'a', 'price': 0},
        ],
      },
      // Bookable, but its model is archived (absent from the index).
      's4': {
        'categoryId': 'screen',
        'modelId': 'ipx',
        'status': 'active',
        'enabled': true,
        'variants': [
          {'code': 'a', 'price': 100},
        ],
      },
      // Archived service.
      's5': {
        'categoryId': 'battery',
        'modelId': 'ip15',
        'status': 'archived',
        'enabled': true,
        'variants': [
          {'code': 'a', 'price': 400000},
        ],
      },
    };
    const active = {'ip15': 'iphone', 'ip14': 'iphone', 'ipad10': 'ipad'};

    test('bookable offers of active models only: min price, models, lines', () {
      final out = computeCategorySummaries(
          services: services, activeModelFamily: active);
      expect(out.keys, ['screen'],
          reason: 'battery has only an archived service');
      expect(
          out['screen'],
          const CategorySummaryEntry(
              fromPrice: 900000, modelCount: 2, familyIds: ['ipad', 'iphone']));
    });

    test('categoryIds limits the result; nothing bookable ⇒ absent', () {
      final out = computeCategorySummaries(
          services: services,
          activeModelFamily: active,
          categoryIds: {'battery'});
      expect(out, isEmpty);
    });

    test('activeModelFamilyFromIndex reads model_index.models', () {
      expect(
          activeModelFamilyFromIndex({
            'models': {
              'm1': {'familyId': 'f1'},
              'm2': {'code': 'x'},
            },
          }),
          {'m1': 'f1', 'm2': ''});
      expect(activeModelFamilyFromIndex(null), isEmpty);
    });
  });

  group('datasources keep catalog_public in step', () {
    late FakeFirebaseFirestore firestore;
    late FirebaseManufacturerRemoteDataSource brands;
    late FirebaseProductFamilyRemoteDataSource families;
    late FirebaseModelRemoteDataSource models;
    late FirebaseRepairServiceRemoteDataSource services;

    Future<Map<String, dynamic>> doc(String id) async =>
        (await firestore.collection(kCatalogPublicCollection).doc(id).get())
            .data() ??
        {};

    Future<Map<String, dynamic>> index() => doc(kModelIndexDoc);
    Future<Map<String, dynamic>> summary() async => Map<String, dynamic>.from(
        (await doc(kCategorySummaryDoc))['categories'] as Map? ?? {});

    Future<void> seedCatalog() async {
      await brands.createManufacturer(ManufacturerModel(
          id: 'apple',
          code: 'apple',
          name: 'Apple',
          createdAt: _now,
          updatedAt: _now));
      await families.createProductFamily(ProductFamilyModel(
          id: 'iphone',
          code: 'iphone',
          name: 'iPhone',
          manufacturerId: 'apple',
          createdAt: _now,
          updatedAt: _now));
      await families.createProductFamily(ProductFamilyModel(
          id: 'ipad',
          code: 'ipad',
          name: 'iPad',
          manufacturerId: 'apple',
          createdAt: _now,
          updatedAt: _now));
      for (final (id, family) in [('ip15', 'iphone'), ('ipad10', 'ipad')]) {
        await models.createModel(ModelModel(
            id: id,
            code: id,
            name: id.toUpperCase(),
            productFamilyId: family,
            createdAt: _now,
            updatedAt: _now));
      }
    }

    setUp(() {
      firestore = FakeFirebaseFirestore();
      brands = FirebaseManufacturerRemoteDataSource(firestore: firestore);
      families = FirebaseProductFamilyRemoteDataSource(firestore: firestore);
      models = FirebaseModelRemoteDataSource(firestore: firestore);
      services = FirebaseRepairServiceRemoteDataSource(firestore: firestore);
    });

    test('model_index: create, archive (removed), restore (back)', () async {
      await seedCatalog();
      var i = await index();
      expect(i['manufacturers'], {
        'apple': {'code': 'apple', 'name': 'Apple'},
      });
      expect((i['families'] as Map).keys, unorderedEquals(['iphone', 'ipad']));
      expect(i['models']['ip15'],
          {'code': 'ip15', 'name': 'IP15', 'familyId': 'iphone'});
      expect(i['version'], kCatalogPublicVersion);

      await models.archiveModel('ip15');
      i = await index();
      expect((i['models'] as Map).containsKey('ip15'), isFalse);

      await models.restoreModel('ip15');
      i = await index();
      expect(i['models']['ip15']['familyId'], 'iphone');
    });

    test('model_index: a rename is reflected', () async {
      await seedCatalog();
      final stored = await models.getModel('ip15');
      await models.updateModel(
          ModelModel.fromEntity(stored.copyWith(name: 'iPhone 15')));
      expect((await index())['models']['ip15']['name'], 'iPhone 15');
    });

    test('category_summary follows create, price change, disable, move',
        () async {
      await seedCatalog();
      final a = await services.createRepairService(
          _service('screen', 'ip15', variants: [_v('a', 1200000)]));
      await services.createRepairService(
          _service('screen', 'ipad10', variants: [_v('a', 1500000)]));
      expect(await summary(), {
        'screen': {
          'fromPrice': 1200000,
          'modelCount': 2,
          'familyIds': ['ipad', 'iphone'],
        },
      });

      // Cheaper option on ip15.
      await services.updateRepairService(RepairServiceModel.fromEntity(
          a.copyWith(variants: [_v('a', 1200000), _v('b', 800000)])));
      expect((await summary())['screen']['fromPrice'], 800000);

      // Disabled ⇒ no longer bookable ⇒ ip15 drops out.
      await services.updateRepairService(RepairServiceModel.fromEntity(
          a.copyWith(enabled: false, variants: [_v('a', 1200000)])));
      expect((await summary())['screen'], {
        'fromPrice': 1500000,
        'modelCount': 1,
        'familyIds': ['ipad']
      });

      // Archive the last one ⇒ category entry removed.
      final b =
          (await services.getActiveRepairServices(parentId: 'ipad10')).single;
      await services.archiveRepairService(b.id);
      expect((await summary()).containsKey('screen'), isFalse);
    });

    test('a service moved to another category updates both', () async {
      await seedCatalog();
      final s = await services.createRepairService(_service('glass', 'ip15'));
      expect((await summary()).keys, ['glass']);
      await services.updateRepairService(
          RepairServiceModel.fromEntity(s.copyWith(categoryId: 'screen')));
      expect((await summary()).keys, ['screen']);
    });

    test('deferred context: no summary write, touched ids reported', () async {
      await seedCatalog();
      final touched = <String>{};
      await services.createRepairService(
        _service('screen', 'ip15'),
        context: RepairServiceWriteContext(
          deferCatalogPublicSync: true,
          onCatalogCategoriesTouched: touched.addAll,
        ),
      );
      expect(touched, {'screen'});
      expect(await summary(), isEmpty);
    });

    test('rebuildAll gives the same documents as incremental sync', () async {
      await seedCatalog();
      await services.createRepairService(
          _service('screen', 'ip15', variants: [_v('a', 1200000)]));
      await services.createRepairService(_service('battery', 'ipad10'));
      final incrementalSummary = await summary();
      final incrementalIndex = Map.of(await index())
        ..remove('syncedAt')
        ..remove('source');

      await CatalogPublicSync(firestore: firestore, source: 'migration')
          .rebuildAll();
      final rebuiltIndex = Map.of(await index())
        ..remove('syncedAt')
        ..remove('source');
      expect(await summary(), incrementalSummary);
      expect(rebuiltIndex, incrementalIndex);
    });

    test('a failing sync never fails the catalog write', () async {
      final sync = _ThrowingSync(firestore);
      final ds = FirebaseRepairServiceRemoteDataSource(
          firestore: firestore, catalogPublic: sync);
      final m = FirebaseModelRemoteDataSource(
          firestore: firestore, catalogPublic: sync);
      final created = await m.createModel(ModelModel(
          id: 'm1',
          code: 'm1',
          name: 'M1',
          productFamilyId: 'f',
          createdAt: _now,
          updatedAt: _now));
      expect(created.id, 'm1');
      final s = await ds.createRepairService(_service('screen', 'm1'));
      expect(s.id, isNotEmpty);
    });
  });

  test('import: one summary refresh at the end, for every touched category',
      () async {
    final firestore = FakeFirebaseFirestore();
    final calls = <Set<String>>[];
    final sync = CatalogPublicSync(firestore: firestore, source: 'import');
    final service = CatalogImportService(
      manufacturerRepository: _MockManufacturerRepository(),
      productFamilyRepository: _MockProductFamilyRepository(),
      modelRepository: _MockModelRepository(),
      serviceCategoryRepository: _MockServiceCategoryRepository(),
      repairServiceRepository: RepairServiceRepositoryImpl(
          FirebaseRepairServiceRemoteDataSource(
              firestore: firestore, catalogPublic: sync)),
      syncCatalogCategories: (ids) async {
        calls.add(Set.of(ids));
        await sync.syncCategories(ids);
      },
    );
    await FirebaseModelRemoteDataSource(
            firestore: firestore, catalogPublic: sync)
        .createModel(ModelModel(
            id: 'ip15',
            code: 'ip15',
            name: 'iPhone 15',
            productFamilyId: 'iphone',
            createdAt: _now,
            updatedAt: _now));

    const rows = [
      ServiceImportRow(categoryCode: 'screen', modelShorthand: '15', variants: [
        VariantImportRow(code: 'oled', name: 'OLED', price: 2000000),
      ]),
      ServiceImportRow(
          categoryCode: 'battery',
          modelShorthand: '15',
          variants: [
            VariantImportRow(code: 'std', name: 'Pin', price: 700000),
          ]),
    ];
    final result = await service.importServices(
      rows: rows,
      categoryIdByCode: const {'screen': 'c-screen', 'battery': 'c-battery'},
      categoryNameByCode: const {'screen': 'Màn hình', 'battery': 'Pin'},
      modelIdByShorthand: const {'15': 'ip15'},
      modelNameByShorthand: const {'15': 'iPhone 15'},
      createdBy: 'admin',
    );
    expect(result.isRight(), isTrue);
    expect(
        calls,
        [
          {'c-screen', 'c-battery'}
        ],
        reason: 'deferred during the import, flushed once');
    final summary = (await firestore
            .collection(kCatalogPublicCollection)
            .doc(kCategorySummaryDoc)
            .get())
        .data()!['categories'] as Map;
    expect(summary['c-screen']['fromPrice'], 2000000);
    expect(summary['c-battery']['fromPrice'], 700000);
  });
}

class _MockManufacturerRepository extends Mock
    implements ManufacturerRepository {}

class _MockProductFamilyRepository extends Mock
    implements ProductFamilyRepository {}

class _MockModelRepository extends Mock implements ModelRepository {}

class _MockServiceCategoryRepository extends Mock
    implements ServiceCategoryRepository {}
