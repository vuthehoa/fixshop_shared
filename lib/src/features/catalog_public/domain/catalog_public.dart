import '../../repair_service/domain/services/catalog_eligibility.dart';

/// Pure, Firestore-free logic for the PUBLIC catalog read models in
/// `catalog_public/{doc}` — display caches for the customer apps (mobile,
/// web), maintained by the CMS. They are NOT security inputs: bookings are
/// still verified against `catalog_eligibility` / `catalog_model_offers`.
///
/// ```
/// catalog_public/model_index      — every ACTIVE brand / line / model
///   { version, manufacturers: {id: {code, name}},
///     families: {id: {code, name, manufacturerId}},
///     models: {id: {code, name, familyId}}, syncedAt, source }
///
/// catalog_public/category_summary — per service type, bookable offers only
///   { version, categories: {categoryId: {fromPrice, modelCount, familyIds}},
///     syncedAt, source }
/// ```
///
/// One document each, so a customer app pays ONE read for global model search
/// and ONE read for "từ X đ · N model" on every service type (instead of
/// reading all ~1,200 services). Both stay well below Firestore's 1 MiB limit
/// (≈ 110 bytes per model).

const String kCatalogPublicCollection = 'catalog_public';
const String kModelIndexDoc = 'model_index';
const String kCategorySummaryDoc = 'category_summary';

/// Schema version written in both documents (bump on a breaking change).
const int kCatalogPublicVersion = 1;

/// One `category_summary.categories.<categoryId>` entry.
class CategorySummaryEntry {
  /// Lowest bookable option price (whole VND > 0) across all ACTIVE models.
  final int fromPrice;

  /// Number of ACTIVE models with at least one bookable option.
  final int modelCount;

  /// Product lines of those models (sorted, distinct).
  final List<String> familyIds;

  const CategorySummaryEntry({
    required this.fromPrice,
    required this.modelCount,
    required this.familyIds,
  });

  Map<String, dynamic> toMap() => {
        'fromPrice': fromPrice,
        'modelCount': modelCount,
        'familyIds': familyIds,
      };

  @override
  bool operator ==(Object other) =>
      other is CategorySummaryEntry &&
      other.fromPrice == fromPrice &&
      other.modelCount == modelCount &&
      other.familyIds.join('|') == familyIds.join('|');

  @override
  int get hashCode => Object.hash(fromPrice, modelCount, familyIds.join('|'));

  @override
  String toString() =>
      'CategorySummaryEntry(from=$fromPrice, models=$modelCount, families=$familyIds)';
}

/// Summaries per category from RAW stored `repair_services` documents
/// (`serviceId → data`).
///
/// - A service counts only when it is bookable — the SAME predicate as
///   `catalog_eligibility` ([computeEligibilityOffersFromDocument]: active,
///   enabled, ≥ 1 enabled variant with a whole VND price > 0).
/// - Its model must be ACTIVE ([activeModelFamily]: `modelId → familyId`,
///   e.g. from `model_index.models`); services of archived/unknown models are
///   ignored, like the customer apps' model lists.
/// - When [categoryIds] is given, only those categories are returned; a listed
///   category with nothing bookable is ABSENT from the result (the caller
///   deletes its entry).
Map<String, CategorySummaryEntry> computeCategorySummaries({
  required Map<String, Map<String, dynamic>> services,
  required Map<String, String> activeModelFamily,
  Set<String>? categoryIds,
}) {
  final minPrice = <String, int>{};
  final models = <String, Set<String>>{};
  final families = <String, Set<String>>{};

  services.forEach((_, data) {
    final categoryId = (data['categoryId'] as String?)?.trim() ?? '';
    if (categoryId.isEmpty) return;
    if (categoryIds != null && !categoryIds.contains(categoryId)) return;
    final modelId = (data['modelId'] as String?)?.trim() ?? '';
    final familyId = activeModelFamily[modelId];
    if (familyId == null) return;
    final offers = computeEligibilityOffersFromDocument(data);
    if (offers.isEmpty) return;
    final lowest = offers.values.reduce((a, b) => a < b ? a : b);
    final current = minPrice[categoryId];
    if (current == null || lowest < current) minPrice[categoryId] = lowest;
    models.putIfAbsent(categoryId, () => {}).add(modelId);
    if (familyId.isNotEmpty) {
      families.putIfAbsent(categoryId, () => {}).add(familyId);
    }
  });

  return {
    for (final id in minPrice.keys)
      id: CategorySummaryEntry(
        fromPrice: minPrice[id]!,
        modelCount: models[id]!.length,
        familyIds: (families[id]?.toList() ?? <String>[])..sort(),
      ),
  };
}

/// `model_index.models.<id>` entry.
Map<String, dynamic> modelIndexEntry({
  required String code,
  required String name,
  required String familyId,
}) =>
    {'code': code, 'name': name, 'familyId': familyId};

/// `model_index.families.<id>` entry.
Map<String, dynamic> familyIndexEntry({
  required String code,
  required String name,
  required String manufacturerId,
}) =>
    {'code': code, 'name': name, 'manufacturerId': manufacturerId};

/// `model_index.manufacturers.<id>` entry.
Map<String, dynamic> manufacturerIndexEntry({
  required String code,
  required String name,
}) =>
    {'code': code, 'name': name};

/// `modelId → familyId` of the models listed in a `model_index` document
/// (empty when the document or its `models` map is missing).
Map<String, String> activeModelFamilyFromIndex(Map<String, dynamic>? index) {
  final models = index?['models'];
  if (models is! Map) return const {};
  final out = <String, String>{};
  models.forEach((id, value) {
    if (id is String && value is Map) {
      final familyId = value['familyId'];
      out[id] = familyId is String ? familyId : '';
    }
  });
  return out;
}
