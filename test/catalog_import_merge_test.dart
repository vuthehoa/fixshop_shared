// Regression: the catalog import used to REPLACE `variants`, so importing a file (e.g. the built-in 2026-08 dataset)
// deleted the live `_bh6` / `_bh12` warranty tiers added on 2026-11-13. Imports now MERGE by variant code.
import 'package:dartz/dartz.dart';
import 'package:fixshop_shared/fixshop_shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockManufacturerRepository extends Mock implements ManufacturerRepository {}

class _MockProductFamilyRepository extends Mock implements ProductFamilyRepository {}

class _MockModelRepository extends Mock implements ModelRepository {}

class _MockServiceCategoryRepository extends Mock implements ServiceCategoryRepository {}

class _MockRepairServiceRepository extends Mock implements RepairServiceRepository {}

const _addon = RepairServiceAddonEntity(code: 'tem', name: 'Tem', price: 20000, order: 0);
List<RepairServiceVariantEntity> _liveTiers() => const [
      RepairServiceVariantEntity(code: 'glass_replacement', name: 'Ép kính - BH 3 tháng', price: 1600000, order: 0, addons: [_addon]),
      RepairServiceVariantEntity(code: 'glass_replacement_bh6', name: 'Ép kính - BH 6 tháng', price: 2000000, order: 10),
      RepairServiceVariantEntity(code: 'glass_replacement_bh12', name: 'Ép kính - BH 12 tháng', price: 2400000, order: 20, enabled: false),
    ];

RepairServiceEntity _live({DateTime? updatedAt, List<RepairServiceVariantEntity>? variants}) => RepairServiceEntity(
      id: 'svc-16pro',
      categoryId: 'cat-glass',
      modelId: 'model-16pro',
      name: 'Ép kính iPhone — iPhone 16 Pro',
      variants: variants ?? _liveTiers(),
      createdAt: DateTime(2026, 9, 10),
      updatedAt: updatedAt ?? DateTime(2026, 11, 13),
    );

// A 2026-08-style row: only the base variant, at an OLD price.
const _oldRow = ServiceImportRow(categoryCode: 'iphone_glass_replacement', modelShorthand: '16 Pro', variants: [
  VariantImportRow(code: 'glass_replacement', name: 'Ép kính', price: 1300000),
]);

void main() {
  group('mergeImportedVariants', () {
    test('keeps live variants missing from the file (BH 6/12 tháng are NOT deleted)', () {
      final out = mergeImportedVariants(_liveTiers(), _oldRow.variants);
      expect(out.map((v) => v.code), ['glass_replacement', 'glass_replacement_bh6', 'glass_replacement_bh12']);
      expect(out[1], _liveTiers()[1]); // untouched
      expect(out[2], _liveTiers()[2]); // untouched, still disabled
    });

    test('changes only the fields the file defines; enabled/order/currency/add-ons kept', () {
      final out = mergeImportedVariants(_liveTiers(), _oldRow.variants).first;
      expect(out.price, 1300000);
      expect(out.name, 'Ép kính');
      expect(out.order, 0);
      expect(out.enabled, true);
      expect(out.currency, 'VND');
      expect(out.addons, [_addon]); // add-on absent from the file is kept
    });

    test('appends codes that only exist in the file, after the live order', () {
      final out = mergeImportedVariants(_liveTiers(), const [VariantImportRow(code: 'glass_new', name: 'Mới', price: 900000)]);
      expect(out.length, 4);
      expect(out.last.code, 'glass_new');
      expect(out.last.order, greaterThan(20));
    });

    test('removes live variants only with the explicit removeMissing flag', () {
      final out = mergeImportedVariants(_liveTiers(), _oldRow.variants, removeMissing: true);
      expect(out.map((v) => v.code), ['glass_replacement']);
    });
  });

  group('diffServiceImport', () {
    test('flags an older file (as-of before the live update) as a stale price change', () {
      final d = diffServiceImport(row: _oldRow, live: _live(), sourceAsOf: DateTime(2026, 8, 31));
      expect(d.liveIsNewerThanSource, true);
      expect(d.stalePriceChanges.single.code, 'glass_replacement');
      expect(d.stalePriceChanges.single.oldPrice, 1600000);
      expect(d.stalePriceChanges.single.newPrice, 1300000);
      expect(d.variants.where((v) => v.kind == VariantChangeKind.keptNotInSource).map((v) => v.code),
          ['glass_replacement_bh6', 'glass_replacement_bh12']);
    });

    test('a file newer than the live service is not stale; no as-of date counts as stale', () {
      expect(diffServiceImport(row: _oldRow, live: _live(), sourceAsOf: DateTime(2026, 12, 1)).stalePriceChanges, isEmpty);
      expect(diffServiceImport(row: _oldRow, live: _live(), sourceAsOf: null).stalePriceChanges, hasLength(1));
    });

    test('summary counts: nothing is ever removed', () {
      final diff = CatalogImportDiff(sourceAsOf: DateTime(2026, 8, 31), services: [
        diffServiceImport(row: _oldRow, live: _live(), sourceAsOf: DateTime(2026, 8, 31)),
        diffServiceImport(row: _oldRow, live: null, sourceAsOf: DateTime(2026, 8, 31)),
      ]);
      expect(diff.servicesToCreate, 1);
      expect(diff.servicesToUpdate, 1);
      expect(diff.priceChanges, 1);
      expect(diff.priceDecreases, 1);
      expect(diff.keptNotInSource, 2);
      expect(diff.variantsRemoved, 0);
      expect(diff.hasStalePriceChanges, true);
    });
  });

  group('CatalogImportService', () {
    late _MockRepairServiceRepository repo;
    late CatalogImportService service;
    setUpAll(() {
      registerFallbackValue(_live());
      registerFallbackValue(const RepairServiceWriteContext());
      registerFallbackValue(const RepairServiceFilter());
    });
    setUp(() {
      repo = _MockRepairServiceRepository();
      service = CatalogImportService(
        manufacturerRepository: _MockManufacturerRepository(),
        productFamilyRepository: _MockProductFamilyRepository(),
        modelRepository: _MockModelRepository(),
        serviceCategoryRepository: _MockServiceCategoryRepository(),
        repairServiceRepository: repo,
      );
      when(() => repo.updateRepairService(any(), context: any(named: 'context')))
          .thenAnswer((i) async => Right(i.positionalArguments.first as RepairServiceEntity));
    });

    Future<ServiceImportOutcome> runImport() async => (await service.importServices(
          rows: [_oldRow],
          categoryIdByCode: {'iphone_glass_replacement': 'cat-glass'},
          categoryNameByCode: {'iphone_glass_replacement': 'Ép kính iPhone'},
          modelIdByShorthand: {'16 Pro': 'model-16pro'},
          modelNameByShorthand: {'16 Pro': 'iPhone 16 Pro'},
          createdBy: 'admin',
        ))
            .getOrElse(() => throw StateError('expected Right'));

    test('importServices keeps the BH 6/12 tháng variants and returns a backup of the previous state', () async {
      when(() => repo.getRepairServices(any())).thenAnswer((_) async => Right(PaginatedResult(items: [_live()], hasMore: false)));
      final outcome = await runImport();
      final written = verify(() => repo.updateRepairService(captureAny(), context: any(named: 'context'))).captured.single as RepairServiceEntity;
      expect(written.variants.map((v) => v.code), ['glass_replacement', 'glass_replacement_bh6', 'glass_replacement_bh12']);
      expect(written.variants[1].price, 2000000);
      expect(written.variants[2].price, 2400000);
      expect(outcome.backup.single.variants, _liveTiers());
    });

    test('buildImportDiff is read-only', () async {
      when(() => repo.getRepairServices(any())).thenAnswer((_) async => Right(PaginatedResult(items: [_live()], hasMore: false)));
      final diff = (await service.buildImportDiff(
        rows: [_oldRow],
        categoryIdByCode: {'iphone_glass_replacement': 'cat-glass'},
        modelIdByShorthand: {'16 Pro': 'model-16pro'},
        sourceAsOf: DateTime(2026, 8, 31),
      ))
          .getOrElse(() => throw StateError('expected Right'));
      expect(diff.stalePriceChangeCount, 1);
      verifyNever(() => repo.updateRepairService(any(), context: any(named: 'context')));
      verifyNever(() => repo.createRepairService(any(), context: any(named: 'context')));
    });

    test('restoreServices writes the backed-up variants back and disables services the run created', () async {
      final afterImport = _live(variants: [_liveTiers()[0].copyWith(price: 1300000), _liveTiers()[1], _liveTiers()[2]]);
      final created = _live().copyWith(id: 'svc-new', variants: const [RepairServiceVariantEntity(code: 'x', name: 'x', price: 1)]);
      when(() => repo.getRepairService('svc-16pro')).thenAnswer((_) async => Right(afterImport));
      when(() => repo.getRepairService('svc-new')).thenAnswer((_) async => Right(created));
      final n = (await service.restoreServices(backup: [_live()], createdServiceIds: ['svc-new'], actorId: 'admin'))
          .getOrElse(() => throw StateError('expected Right'));
      expect(n, 2);
      final writes = verify(() => repo.updateRepairService(captureAny(), context: any(named: 'context'))).captured.cast<RepairServiceEntity>();
      expect(writes[0].variants, _liveTiers());
      expect(writes[1].id, 'svc-new');
      expect(writes[1].enabled, false);
    });
  });
}
