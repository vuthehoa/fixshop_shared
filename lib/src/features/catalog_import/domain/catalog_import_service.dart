import 'package:dartz/dartz.dart';

import '../../../core/error/failures.dart';
import '../../catalog_common/domain/enums/catalog_status.dart';
import '../../manufacturer/domain/entities/manufacturer_entity.dart';
import '../../manufacturer/domain/repositories/manufacturer_repository.dart';
import '../../manufacturer/domain/value_objects/manufacturer_filter.dart';
import '../../model/domain/entities/model_entity.dart';
import '../../model/domain/repositories/model_repository.dart';
import '../../model/domain/value_objects/model_filter.dart';
import '../../product_family/domain/entities/product_family_entity.dart';
import '../../product_family/domain/repositories/product_family_repository.dart';
import '../../product_family/domain/value_objects/product_family_filter.dart';
import '../../repair_service/domain/entities/repair_service_entity.dart';
import '../../repair_service/domain/entities/repair_service_addon_entity.dart';
import '../../repair_service/domain/entities/repair_service_variant_entity.dart';
import '../../repair_service/domain/repositories/repair_service_repository.dart';
import '../../repair_service/domain/services/catalog_eligibility.dart';
import '../../repair_service/domain/services/catalog_model_offers.dart';
import '../../repair_service/domain/value_objects/repair_service_filter.dart';
import '../../repair_service/domain/value_objects/repair_service_write_context.dart';
import '../../auth/domain/entities/user_entity.dart';
import '../../service_category/domain/entities/service_category_entity.dart';
import '../../service_category/domain/repositories/service_category_repository.dart';
import '../../service_category/domain/value_objects/service_category_filter.dart';
import 'canonical_model_catalog.dart';
import 'catalog_import_diff.dart';
import 'catalog_import_types.dart';
import 'service_category_defs.dart';
import 'service_import_row.dart';

/// A live snapshot of the catalog hierarchy, fetched once and reused across
/// resolution/dry-run/import so every step sees a consistent view.
class CatalogAuditSnapshot {
  final List<ManufacturerEntity> manufacturers;
  final List<ProductFamilyEntity> productFamilies;
  final List<ModelEntity> models;
  final List<ServiceCategoryEntity> serviceCategories;

  const CatalogAuditSnapshot({
    required this.manufacturers,
    required this.productFamilies,
    required this.models,
    required this.serviceCategories,
  });
}

/// Internal control-flow signal — lets every repository call in a multi-step
/// method short-circuit to a single `Left(failure)` via `fold`, without
/// depending on any `Either` API beyond the `fold` method every other file
/// in this codebase already uses.
class _FailureSignal implements Exception {
  final Failure failure;
  const _FailureSignal(this.failure);
}

T _unwrap<T>(Either<Failure, T> either) {
  return either.fold((f) => throw _FailureSignal(f), (r) => r);
}

/// Orchestrates the Phase 3 production catalog import: audit the live
/// catalog, resolve/create canonical models, validate the dataset, dry-run,
/// write (idempotently — safe to rerun), and verify. Reuses the existing
/// Manufacturer/ProductFamily/Model/ServiceCategory/RepairService
/// repositories exclusively — never touches Firestore directly, per Phase 1
/// architecture and Phase 3 spec section 37.
class CatalogImportService {
  final ManufacturerRepository manufacturerRepository;
  final ProductFamilyRepository productFamilyRepository;
  final ModelRepository modelRepository;
  final ServiceCategoryRepository serviceCategoryRepository;
  final RepairServiceRepository repairServiceRepository;

  /// Refreshes `catalog_public/category_summary` for the given category ids
  /// (CMS wires `CatalogPublicSync.syncCategories`). When set, bulk writes
  /// below defer the per-write refresh and call this ONCE at the end with
  /// every touched category — one query per category instead of one per
  /// written service. Must not throw (a display cache).
  final Future<void> Function(Set<String> categoryIds)? syncCatalogCategories;

  const CatalogImportService({
    required this.manufacturerRepository,
    required this.productFamilyRepository,
    required this.modelRepository,
    required this.serviceCategoryRepository,
    required this.repairServiceRepository,
    this.syncCatalogCategories,
  });

  RepairServiceWriteContext _bulkContext(
    RepairServiceWriteContext base,
    Set<String> touched,
  ) =>
      RepairServiceWriteContext(
        source: base.source,
        actorId: base.actorId,
        actorRole: base.actorRole,
        onModelOffersSynced: base.onModelOffersSynced,
        deferCatalogPublicSync: syncCatalogCategories != null,
        onCatalogCategoriesTouched: touched.addAll,
      );

  /// One summary refresh after a bulk write (also after a partial failure:
  /// the writes that did commit must be reflected).
  Future<void> _flushCatalogCategories(Set<String> touched) async {
    final sync = syncCatalogCategories;
    if (sync == null || touched.isEmpty) return;
    try {
      await sync(touched);
    } catch (_) {
      // Display cache only — never fail the import because of it.
    }
  }

  /// Reads every manufacturer/product family/model/service category —
  /// active AND archived, so nothing already live is missed. Dataset sizes
  /// here are small (a few dozen at most per Phase 1 audit), so a single
  /// large page is sufficient; no cursor pagination needed.
  Future<Either<Failure, CatalogAuditSnapshot>> auditCatalog() async {
    try {
      final manufacturers = _unwrap(
        await manufacturerRepository
            .getManufacturers(const ManufacturerFilter(pageSize: 1000)),
      ).items;
      final families = _unwrap(
        await productFamilyRepository
            .getProductFamilies(const ProductFamilyFilter(pageSize: 1000)),
      ).items;
      final models = _unwrap(await modelRepository
              .getModels(const ModelFilter(pageSize: 1000)))
          .items;
      final categories = _unwrap(
        await serviceCategoryRepository
            .getServiceCategories(const ServiceCategoryFilter(pageSize: 1000)),
      ).items;

      return Right(CatalogAuditSnapshot(
        manufacturers: manufacturers,
        productFamilies: families,
        models: models,
        serviceCategories: categories,
      ));
    } on _FailureSignal catch (e) {
      return Left(e.failure);
    }
  }

  /// Creates whatever Manufacturer/ProductFamily/Model records are missing
  /// for [missingModels], reusing an existing manufacturer/family by code
  /// wherever one already exists rather than creating a duplicate. Returns
  /// the updated model list (existing + newly created) for re-resolution.
  Future<Either<Failure, List<ModelEntity>>> createMissingModels({
    required List<CanonicalModel> missingModels,
    required CatalogAuditSnapshot snapshot,
    required String createdBy,
  }) async {
    final manufacturers = [...snapshot.manufacturers];
    final families = [...snapshot.productFamilies];
    final models = [...snapshot.models];

    try {
      for (final canonical in missingModels) {
        final ManufacturerEntity manufacturer;
        final existingManufacturer = _findFirst(
            manufacturers, (m) => m.code == canonical.manufacturerCode);
        if (existingManufacturer != null) {
          manufacturer = existingManufacturer;
        } else {
          final now = DateTime.now();
          manufacturer =
              _unwrap(await manufacturerRepository.createManufacturer(
            ManufacturerEntity(
              id: '',
              code: canonical.manufacturerCode,
              name: canonical.manufacturerName,
              createdAt: now,
              updatedAt: now,
              createdBy: createdBy,
            ),
          ));
          manufacturers.add(manufacturer);
        }

        final ProductFamilyEntity family;
        final existingFamily = _findFirst(
          families,
          (f) =>
              f.code == canonical.familyCode &&
              f.manufacturerId == manufacturer.id,
        );
        if (existingFamily != null) {
          family = existingFamily;
        } else {
          final now = DateTime.now();
          family = _unwrap(await productFamilyRepository.createProductFamily(
            ProductFamilyEntity(
              id: '',
              code: canonical.familyCode,
              name: canonical.familyName,
              manufacturerId: manufacturer.id,
              createdAt: now,
              updatedAt: now,
              createdBy: createdBy,
            ),
          ));
          families.add(family);
        }

        final now = DateTime.now();
        final model = _unwrap(await modelRepository.createModel(
          ModelEntity(
            id: '',
            code: canonical.modelCode,
            name: canonical.modelName,
            productFamilyId: family.id,
            createdAt: now,
            updatedAt: now,
            createdBy: createdBy,
          ),
        ));
        models.add(model);
      }

      return Right(models);
    } on _FailureSignal catch (e) {
      return Left(e.failure);
    }
  }

  /// Creates or updates the 14 service categories. Idempotent: a category
  /// already present (matched by `code`) is updated in place — `createdAt`/
  /// `createdBy` are preserved (Phase 3 spec section 32).
  Future<Either<Failure, CategoryImportOutcome>> importCategories({
    required List<ServiceCategoryDef> categories,
    required List<ServiceCategoryEntity> existing,
    required String createdBy,
  }) async {
    final existingByCode = {for (final c in existing) c.code: c};
    final idByCode = <String, String>{};
    var created = 0;
    var updated = 0;

    try {
      for (final def in categories) {
        final current = existingByCode[def.code];
        if (current == null) {
          final now = DateTime.now();
          final saved =
              _unwrap(await serviceCategoryRepository.createServiceCategory(
            ServiceCategoryEntity(
              id: '',
              code: def.code,
              name: def.name,
              enabled: true,
              order: def.order,
              status: CatalogStatus.active,
              createdAt: now,
              updatedAt: now,
              createdBy: createdBy,
            ),
          ));
          idByCode[def.code] = saved.id;
          created++;
        } else {
          _unwrap(await serviceCategoryRepository.updateServiceCategory(
            current.copyWith(
                name: def.name, order: def.order, updatedAt: DateTime.now()),
          ));
          idByCode[def.code] = current.id;
          updated++;
        }
      }

      return Right(CategoryImportOutcome(
          idByCode: idByCode, created: created, updated: updated));
    } on _FailureSignal catch (e) {
      return Left(e.failure);
    }
  }

  /// READ-ONLY preview of what [importServices] would do. Nothing is written.
  /// Rows whose category is not live yet (the import would create it) diff as
  /// "new service". [sourceAsOf] is the file's as-of date; when it is null, every
  /// price change on an existing service is treated as possibly stale.
  Future<Either<Failure, CatalogImportDiff>> buildImportDiff({
    required List<ServiceImportRow> rows,
    required Map<String, String> categoryIdByCode,
    required Map<String, String> modelIdByShorthand,
    required DateTime? sourceAsOf,
  }) async {
    try {
      final out = <ServiceImportDiff>[];
      for (final row in rows) {
        final categoryId = categoryIdByCode[row.categoryCode];
        final modelId = modelIdByShorthand[row.modelShorthand];
        RepairServiceEntity? live;
        if (categoryId != null && modelId != null) {
          final matches = _unwrap(await repairServiceRepository.getRepairServices(
            RepairServiceFilter(categoryId: categoryId, parentId: modelId, pageSize: 5),
          )).items;
          live = matches.isEmpty ? null : matches.first;
        }
        out.add(diffServiceImport(row: row, live: live, sourceAsOf: sourceAsOf));
      }
      return Right(CatalogImportDiff(sourceAsOf: sourceAsOf, services: out));
    } on _FailureSignal catch (e) {
      return Left(e.failure);
    }
  }

  /// Undo for one [importServices] run: puts back the backed-up state of every
  /// service the run UPDATED (name, variants, enabled). Services the run CREATED
  /// cannot be deleted (Rules forbid delete), so they are disabled instead and no
  /// longer bookable. Writes go through the same repository, so
  /// `catalog_eligibility` stays in sync.
  Future<Either<Failure, int>> restoreServices({
    required List<RepairServiceEntity> backup,
    required List<String> createdServiceIds,
    required String actorId,
    UserRole? actorRole,
  }) async {
    final touched = <String>{};
    final ctx = _bulkContext(
        RepairServiceWriteContext(source: CatalogEligibilitySource.importer, actorId: actorId, actorRole: actorRole),
        touched);
    var restored = 0;
    try {
      for (final before in backup) {
        final current = _unwrap(await repairServiceRepository.getRepairService(before.id));
        _unwrap(await repairServiceRepository.updateRepairService(
          current.copyWith(name: before.name, variants: before.variants, enabled: before.enabled, updatedAt: DateTime.now()),
          context: ctx,
        ));
        restored++;
      }
      for (final id in createdServiceIds) {
        final current = _unwrap(await repairServiceRepository.getRepairService(id));
        _unwrap(await repairServiceRepository.updateRepairService(current.copyWith(enabled: false, updatedAt: DateTime.now()), context: ctx));
        restored++;
      }
      return Right(restored);
    } on _FailureSignal catch (e) {
      return Left(e.failure);
    } finally {
      await _flushCatalogCategories(touched);
    }
  }

  /// Creates or updates each production service row. Idempotent — matched
  /// by the (categoryId, modelId) business key (never auto-generated
  /// deterministic doc IDs, since the existing datasource already enforces
  /// that uniqueness; see Phase 3 spec section 27's documented fallback).
  ///
  /// Existing services: variants are MERGED (see [mergeImportedVariants]). Live
  /// variants missing from the file are kept unless [removeVariantsNotInSource]
  /// is explicitly true; the CMS never sets it. The state of every updated
  /// service before the write is returned in [ServiceImportOutcome.backup], for
  /// [restoreServices].
  Future<Either<Failure, ServiceImportOutcome>> importServices({
    required List<ServiceImportRow> rows,
    required Map<String, String> categoryIdByCode,
    required Map<String, String> categoryNameByCode,
    required Map<String, String> modelIdByShorthand,
    required Map<String, String> modelNameByShorthand,
    required String createdBy,
    UserRole? actorRole,
    bool removeVariantsNotInSource = false,
  }) async {
    var created = 0;
    var updated = 0;
    final backup = <RepairServiceEntity>[];
    final createdIds = <String>[];
    // Every service write syncs catalog_eligibility in the same batch
    // (source = 'import'); with a known actor role, price changes on rerun
    // are also audited in the same transaction.
    // Latest model-summary size per model (catalog_model_offers sync).
    final bookableByModel = <String, int>{};
    final touched = <String>{};
    final writeContext = _bulkContext(
      RepairServiceWriteContext(
        source: CatalogEligibilitySource.importer,
        actorId: createdBy,
        actorRole: actorRole,
        onModelOffersSynced: (r) =>
            bookableByModel[r.modelId] = r.bookableServices,
      ),
      touched,
    );

    try {
      for (final row in rows) {
        final categoryId = categoryIdByCode[row.categoryCode]!;
        final modelId = modelIdByShorthand[row.modelShorthand]!;
        final serviceName =
            '${categoryNameByCode[row.categoryCode]} — ${modelNameByShorthand[row.modelShorthand]}';

        // `order` mirrors each variant/addon's position in the source
        // dataset row — the price table's own listing order (e.g. "Cell
        // zin 1:1" before "Pin Pisen") is meaningful and must survive the
        // import, not collapse to alphabetical-by-name because every
        // record got the same order=0 default (Phase 3.2 preflight audit).
        final variants = <RepairServiceVariantEntity>[];
        for (var vi = 0; vi < row.variants.length; vi++) {
          final v = row.variants[vi];
          final addons = <RepairServiceAddonEntity>[];
          for (var ai = 0; ai < v.addons.length; ai++) {
            final a = v.addons[ai];
            addons.add(RepairServiceAddonEntity(
              code: a.code,
              name: a.name,
              price: a.price,
              order: ai * 10,
            ));
          }
          variants.add(RepairServiceVariantEntity(
            code: v.code,
            name: v.name,
            customerDisplayName: v.customerDisplayName,
            price: v.price,
            order: vi * 10,
            addons: addons,
          ));
        }

        final matches = _unwrap(await repairServiceRepository.getRepairServices(
          RepairServiceFilter(
              categoryId: categoryId, parentId: modelId, pageSize: 5),
        ))
            .items;

        if (matches.isEmpty) {
          final now = DateTime.now();
          final createdEntity = _unwrap(await repairServiceRepository.createRepairService(
            RepairServiceEntity(
              id: '',
              categoryId: categoryId,
              modelId: modelId,
              name: serviceName,
              enabled: true,
              order: 0,
              variants: variants,
              status: CatalogStatus.active,
              createdAt: now,
              updatedAt: now,
              createdBy: createdBy,
            ),
            context: writeContext,
          ));
          createdIds.add(createdEntity.id);
          created++;
        } else {
          // Rerun-safe: preserves createdAt/createdBy/enabled/order/status.
          // Variants are MERGED, never replaced: a live variant absent from the
          // file (e.g. a `_bh6` / `_bh12` warranty tier) is kept.
          final existing = matches.first;
          backup.add(existing);
          _unwrap(await repairServiceRepository.updateRepairService(
            existing.copyWith(
                name: serviceName,
                variants: mergeImportedVariants(existing.variants, row.variants, removeMissing: removeVariantsNotInSource),
                updatedAt: DateTime.now()),
            context: writeContext,
          ));
          updated++;
        }
      }

      return Right(ServiceImportOutcome(
        created: created,
        updated: updated,
        modelsOverTechnicalMax: {
          for (final e in bookableByModel.entries)
            if (e.value > kServiceItemsTechnicalMax) e.key: e.value,
        },
        backup: backup,
        createdServiceIds: createdIds,
      ));
    } on _FailureSignal catch (e) {
      return Left(e.failure);
    } finally {
      await _flushCatalogCategories(touched);
    }
  }

  /// Re-reads every imported (category, model) pair and compares prices
  /// against the source dataset. See Phase 3 spec sections 42-46.
  Future<VerifyReport> verify({
    required List<ServiceImportRow> rows,
    required Map<String, String> categoryIdByCode,
    required Map<String, String> modelIdByShorthand,
  }) async {
    final mismatches = <PriceMismatch>[];
    final orphans = <String>[];
    final notBookingReady = <String>[];
    final seenMappings = <String>{};
    final duplicateMappings = <String>[];
    var checked = 0;

    for (final row in rows) {
      final categoryId = categoryIdByCode[row.categoryCode];
      final modelId = modelIdByShorthand[row.modelShorthand];
      if (categoryId == null || modelId == null) {
        orphans.add(
            '${row.categoryCode}/${row.modelShorthand}: unresolved category or model id');
        continue;
      }

      final mappingKey = '$categoryId::$modelId';
      if (!seenMappings.add(mappingKey)) {
        duplicateMappings.add(mappingKey);
      }

      final result = await repairServiceRepository.getRepairServices(
        RepairServiceFilter(
            categoryId: categoryId, parentId: modelId, pageSize: 5),
      );
      final matches = result.fold(
          (_) => const <RepairServiceEntity>[], (page) => page.items);
      checked++;

      if (matches.isEmpty) {
        for (final v in row.variants) {
          mismatches.add(PriceMismatch(
            categoryCode: row.categoryCode,
            modelShorthand: row.modelShorthand,
            variantCode: v.code,
            expectedPrice: v.price,
          ));
        }
        continue;
      }

      final live = matches.first;
      if (!live.isBookingReady) {
        notBookingReady.add('${row.categoryCode}/${row.modelShorthand}');
      }

      final liveVariantsByCode = {for (final v in live.variants) v.code: v};
      for (final expectedVariant in row.variants) {
        final liveVariant = liveVariantsByCode[expectedVariant.code];
        if (liveVariant == null || liveVariant.price != expectedVariant.price) {
          mismatches.add(PriceMismatch(
            categoryCode: row.categoryCode,
            modelShorthand: row.modelShorthand,
            variantCode: expectedVariant.code,
            expectedPrice: expectedVariant.price,
            actualPrice: liveVariant?.price,
          ));
        }
        if (liveVariant == null) continue;

        final liveAddonsByCode = {
          for (final a in liveVariant.addons) a.code: a
        };
        for (final expectedAddon in expectedVariant.addons) {
          final liveAddon = liveAddonsByCode[expectedAddon.code];
          if (liveAddon == null || liveAddon.price != expectedAddon.price) {
            mismatches.add(PriceMismatch(
              categoryCode: row.categoryCode,
              modelShorthand: row.modelShorthand,
              variantCode: expectedVariant.code,
              addonCode: expectedAddon.code,
              expectedPrice: expectedAddon.price,
              actualPrice: liveAddon?.price,
            ));
          }
        }
      }
    }

    return VerifyReport(
      recordsChecked: checked,
      priceMismatches: mismatches,
      duplicateCategoryCodes: const [], // checked separately, at category-import time
      duplicateMappings: duplicateMappings,
      orphanServices: orphans,
      notBookingReady: notBookingReady,
    );
  }
}

class CategoryImportOutcome {
  final Map<String, String> idByCode;
  final int created;
  final int updated;
  const CategoryImportOutcome(
      {required this.idByCode, required this.created, required this.updated});
}

class ServiceImportOutcome {
  final int created;
  final int updated;

  /// Models whose bookable services exceed the rules' technical bound
  /// ([kServiceItemsTechnicalMax]) after the import: modelId → count. The
  /// import still succeeds; the CMS shows this as a warning to the admin.
  final Map<String, int> modelsOverTechnicalMax;

  /// State of every updated service BEFORE this run wrote it. Used by [CatalogImportService.restoreServices].
  final List<RepairServiceEntity> backup;

  /// Services this run created. On undo they are disabled, never deleted.
  final List<String> createdServiceIds;
  const ServiceImportOutcome({
    required this.created,
    required this.updated,
    this.modelsOverTechnicalMax = const {},
    this.backup = const [],
    this.createdServiceIds = const [],
  });
}

T? _findFirst<T>(List<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}
