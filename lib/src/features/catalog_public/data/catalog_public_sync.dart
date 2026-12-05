import 'dart:developer' as developer;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/constants/firestore_constants.dart';
import '../../catalog_common/domain/enums/catalog_status.dart';
import '../../repair_service/domain/services/catalog_eligibility.dart';
import '../domain/catalog_public.dart';

/// Keeps `catalog_public/model_index` and `catalog_public/category_summary`
/// in step with the catalog (see catalog_public.dart for the schema).
///
/// These are DISPLAY caches: the datasources call this AFTER their own write
/// committed and never fail the catalog write because of it ([safely]). A
/// missed update is repaired by the next write of the same entity or by
/// [rebuildAll] (CMS import, `tools/backfill_catalog_public.mjs`).
///
/// Costs:
/// - model / line / brand upsert or removal: 1 write, no read (merge);
/// - [syncCategories]: 1 read of `model_index` + 1 query per category
///   (≤ ~300 services) + 1 write;
/// - [rebuildAll]: every manufacturer, line, model and service once + 2 writes.
class CatalogPublicSync {
  CatalogPublicSync({
    required FirebaseFirestore firestore,
    this.source = 'cms',
  }) : _firestore = firestore;

  final FirebaseFirestore _firestore;

  /// Stamped as `source` (`cms`, `import`, `migration`).
  final String source;

  DocumentReference<Map<String, dynamic>> get _index =>
      _firestore.collection(kCatalogPublicCollection).doc(kModelIndexDoc);

  DocumentReference<Map<String, dynamic>> get _summary =>
      _firestore.collection(kCatalogPublicCollection).doc(kCategorySummaryDoc);

  Map<String, dynamic> get _stamp => {
        'version': kCatalogPublicVersion,
        'syncedAt': FieldValue.serverTimestamp(),
        'source': source,
      };

  // ── model_index ──────────────────────────────────────────────────────────

  Future<void> upsertModel({
    required String id,
    required String code,
    required String name,
    required String familyId,
    required CatalogStatus status,
  }) =>
      _setIndexEntry(
        'models',
        id,
        status == CatalogStatus.active
            ? modelIndexEntry(code: code, name: name, familyId: familyId)
            : null,
      );

  Future<void> upsertFamily({
    required String id,
    required String code,
    required String name,
    required String manufacturerId,
    required CatalogStatus status,
  }) =>
      _setIndexEntry(
        'families',
        id,
        status == CatalogStatus.active
            ? familyIndexEntry(
                code: code, name: name, manufacturerId: manufacturerId)
            : null,
      );

  Future<void> upsertManufacturer({
    required String id,
    required String code,
    required String name,
    required CatalogStatus status,
  }) =>
      _setIndexEntry(
        'manufacturers',
        id,
        status == CatalogStatus.active
            ? manufacturerIndexEntry(code: code, name: name)
            : null,
      );

  Future<void> removeModel(String id) => _setIndexEntry('models', id, null);
  Future<void> removeFamily(String id) => _setIndexEntry('families', id, null);
  Future<void> removeManufacturer(String id) =>
      _setIndexEntry('manufacturers', id, null);

  /// Writes (or, with `null`, deletes) one entry of a `model_index` map.
  Future<void> _setIndexEntry(
      String map, String id, Map<String, dynamic>? entry) {
    if (id.trim().isEmpty) return Future.value();
    return _index.set({
      map: {id: entry ?? FieldValue.delete()},
      ..._stamp,
    }, SetOptions(merge: true));
  }

  // ── category_summary ─────────────────────────────────────────────────────

  /// Recomputes the entries of [categoryIds] from the stored services. When
  /// `model_index` does not exist yet, the whole public catalog is rebuilt
  /// (bootstrap) — the summary needs the active-model list.
  Future<void> syncCategories(Set<String> categoryIds) async {
    final ids = categoryIds.where((id) => id.trim().isNotEmpty).toSet();
    if (ids.isEmpty) return;
    final index = await _index.get();
    if (!index.exists) {
      await rebuildAll();
      return;
    }
    final activeModels = activeModelFamilyFromIndex(index.data());
    final services = <String, Map<String, dynamic>>{};
    for (final id in ids) {
      final snap = await _firestore
          .collection(FirestoreConstants.repairServices)
          .where('categoryId', isEqualTo: id)
          .get();
      for (final d in snap.docs) {
        services[d.id] = d.data();
      }
    }
    final entries = computeCategorySummaries(
      services: services,
      activeModelFamily: activeModels,
      categoryIds: ids,
    );
    await _summary.set({
      'categories': {
        for (final id in ids) id: entries[id]?.toMap() ?? FieldValue.delete(),
      },
      ..._stamp,
    }, SetOptions(merge: true));
  }

  /// Rebuilds BOTH documents from the whole catalog (replaces them).
  Future<void> rebuildAll() async {
    Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> active(
            String collection) async =>
        (await _firestore
                .collection(collection)
                .where('status', isEqualTo: CatalogStatus.active.name)
                .get())
            .docs;

    final manufacturers = await active(FirestoreConstants.manufacturers);
    final families = await active(FirestoreConstants.productFamilies);
    final models = await active(FirestoreConstants.models);
    final services =
        (await _firestore.collection(FirestoreConstants.repairServices).get())
            .docs;

    String str(Map<String, dynamic> d, String k) =>
        (d[k] as String?)?.trim() ?? '';

    final modelEntries = {
      for (final m in models)
        m.id: modelIndexEntry(
          code: str(m.data(), 'code'),
          name: str(m.data(), 'name'),
          familyId: str(m.data(), 'productFamilyId'),
        ),
    };
    final batch = _firestore.batch()
      ..set(_index, {
        'manufacturers': {
          for (final m in manufacturers)
            m.id: manufacturerIndexEntry(
                code: str(m.data(), 'code'), name: str(m.data(), 'name')),
        },
        'families': {
          for (final f in families)
            f.id: familyIndexEntry(
              code: str(f.data(), 'code'),
              name: str(f.data(), 'name'),
              manufacturerId: str(f.data(), 'manufacturerId'),
            ),
        },
        'models': modelEntries,
        ..._stamp,
      })
      ..set(_summary, {
        'categories': {
          for (final e in computeCategorySummaries(
            services: {for (final s in services) s.id: s.data()},
            activeModelFamily: {
              for (final e in modelEntries.entries)
                e.key: e.value['familyId'] as String,
            },
          ).entries)
            e.key: e.value.toMap(),
        },
        ..._stamp,
      });
    await batch.commit();
  }

  /// Runs [action] and swallows (logs) any failure: the public catalog is a
  /// cache and must never fail the catalog write that triggered it.
  static Future<bool> safely(Future<void> Function() action,
      {String what = 'catalog_public sync'}) async {
    try {
      await action();
      return true;
    } catch (error, stack) {
      developer.log('$what failed: $error',
          name: 'CatalogPublicSync', error: error, stackTrace: stack);
      return false;
    }
  }
}

/// Source value for [CatalogPublicSync] matching a service write source.
String catalogPublicSourceOf(CatalogEligibilitySource source) => source.value;
