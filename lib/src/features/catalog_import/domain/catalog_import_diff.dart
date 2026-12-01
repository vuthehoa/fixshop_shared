import 'package:equatable/equatable.dart';

import '../../repair_service/domain/entities/repair_service_addon_entity.dart';
import '../../repair_service/domain/entities/repair_service_entity.dart';
import '../../repair_service/domain/entities/repair_service_variant_entity.dart';
import 'service_import_row.dart';

/// Merges the variants of ONE imported row into the variants already live on
/// the service. This replaced the old behaviour (replace the whole array),
/// which silently deleted every live variant missing from the file. Example:
/// importing the built-in 2026-08 dataset removed the `_bh6` / `_bh12` warranty
/// tiers added on 2026-11-13.
///
/// Rules:
/// * live variant whose code IS in the file → only the fields the file defines
///   change: `name`, `price`, `customerDisplayName` (only when the file sets it)
///   and add-ons merged by code. `enabled`, `order`, `currency` and add-ons
///   absent from the file are kept.
/// * live variant whose code is NOT in the file → kept untouched, unless
///   [removeMissing] is explicitly true.
/// * code only in the file → appended after the live variants, in file order.
List<RepairServiceVariantEntity> mergeImportedVariants(
  List<RepairServiceVariantEntity> existing,
  List<VariantImportRow> imported, {
  bool removeMissing = false,
}) {
  final importedByCode = {for (final v in imported) v.code: v};
  final out = <RepairServiceVariantEntity>[];
  var maxOrder = 0;
  for (final live in existing) {
    if (live.order > maxOrder) maxOrder = live.order;
    final src = importedByCode[live.code];
    if (src == null) {
      if (!removeMissing) out.add(live);
      continue;
    }
    out.add(live.copyWith(
      name: src.name,
      price: src.price,
      customerDisplayName: src.customerDisplayName ?? live.customerDisplayName,
      addons: _mergeAddons(live.addons, src.addons),
    ));
  }
  final liveCodes = {for (final v in existing) v.code};
  var next = maxOrder;
  for (final src in imported) {
    if (liveCodes.contains(src.code)) continue;
    next += 10;
    out.add(RepairServiceVariantEntity(
      code: src.code,
      name: src.name,
      customerDisplayName: src.customerDisplayName,
      price: src.price,
      order: next,
      addons: [
        for (var i = 0; i < src.addons.length; i++)
          RepairServiceAddonEntity(code: src.addons[i].code, name: src.addons[i].name, price: src.addons[i].price, order: i * 10),
      ],
    ));
  }
  return out;
}

List<RepairServiceAddonEntity> _mergeAddons(List<RepairServiceAddonEntity> live, List<AddonImportRow> imported) {
  final byCode = {for (final a in imported) a.code: a};
  final out = <RepairServiceAddonEntity>[
    for (final a in live) byCode[a.code] == null ? a : a.copyWith(name: byCode[a.code]!.name, price: byCode[a.code]!.price),
  ];
  final liveCodes = {for (final a in live) a.code};
  var order = live.fold<int>(0, (m, a) => a.order > m ? a.order : m);
  for (final a in imported) {
    if (liveCodes.contains(a.code)) continue;
    order += 10;
    out.add(RepairServiceAddonEntity(code: a.code, name: a.name, price: a.price, order: order));
  }
  return out;
}

enum VariantChangeKind { added, priceChanged, renamed, priceAndNameChanged, unchanged, keptNotInSource }

class VariantChange extends Equatable {
  final String code;
  final VariantChangeKind kind;
  final int? oldPrice;
  final int? newPrice;
  final String? oldName;
  final String? newName;

  const VariantChange({required this.code, required this.kind, this.oldPrice, this.newPrice, this.oldName, this.newName});

  bool get changesPrice => kind == VariantChangeKind.priceChanged || kind == VariantChangeKind.priceAndNameChanged;

  @override
  List<Object?> get props => [code, kind, oldPrice, newPrice, oldName, newName];
}

/// What importing one row would do to one (category, model) service.
class ServiceImportDiff extends Equatable {
  final String categoryCode;
  final String modelShorthand;
  final String? serviceId; // null => the import would CREATE the service
  final DateTime? liveUpdatedAt;

  /// The live service was saved AFTER the file's as-of date, or the file has no
  /// as-of date. A price change here may overwrite a newer live price.
  final bool liveIsNewerThanSource;
  final List<VariantChange> variants;

  const ServiceImportDiff({
    required this.categoryCode,
    required this.modelShorthand,
    required this.serviceId,
    required this.liveUpdatedAt,
    required this.liveIsNewerThanSource,
    required this.variants,
  });

  bool get isNewService => serviceId == null;
  bool get hasChanges => isNewService || variants.any((v) => v.kind != VariantChangeKind.unchanged && v.kind != VariantChangeKind.keptNotInSource);
  List<VariantChange> get stalePriceChanges => liveIsNewerThanSource && !isNewService ? variants.where((v) => v.changesPrice).toList() : const [];

  @override
  List<Object?> get props => [categoryCode, modelShorthand, serviceId, liveUpdatedAt, liveIsNewerThanSource, variants];
}

/// Read-only preview shown (and acknowledged) BEFORE any import write.
class CatalogImportDiff extends Equatable {
  final DateTime? sourceAsOf;
  final List<ServiceImportDiff> services;

  const CatalogImportDiff({required this.sourceAsOf, required this.services});

  Iterable<VariantChange> get _all => services.expand((s) => s.variants);
  int get servicesToCreate => services.where((s) => s.isNewService).length;
  int get servicesToUpdate => services.where((s) => !s.isNewService && s.hasChanges).length;
  int get servicesUnchanged => services.where((s) => !s.hasChanges).length;
  int get priceChanges => _all.where((v) => v.changesPrice && v.kind != VariantChangeKind.added).length;
  int get priceIncreases => _all.where((v) => v.changesPrice && (v.newPrice ?? 0) > (v.oldPrice ?? 0)).length;
  int get priceDecreases => _all.where((v) => v.changesPrice && (v.newPrice ?? 0) < (v.oldPrice ?? 0)).length;
  int get variantsAdded => _all.where((v) => v.kind == VariantChangeKind.added).length;
  int get renames => _all.where((v) => v.kind == VariantChangeKind.renamed || v.kind == VariantChangeKind.priceAndNameChanged).length;

  /// Live variants missing from the file. They are KEPT; this count is only for display.
  int get keptNotInSource => _all.where((v) => v.kind == VariantChangeKind.keptNotInSource).length;

  /// Variants that would be deleted. Always 0 with the default merge (no removal).
  int get variantsRemoved => 0;
  int get stalePriceChangeCount => services.fold(0, (n, s) => n + s.stalePriceChanges.length);
  bool get hasStalePriceChanges => stalePriceChangeCount > 0;

  @override
  List<Object?> get props => [sourceAsOf, services];
}

/// Pure diff of one row against the live service (null = no live service).
ServiceImportDiff diffServiceImport({
  required ServiceImportRow row,
  required RepairServiceEntity? live,
  required DateTime? sourceAsOf,
}) {
  if (live == null) {
    return ServiceImportDiff(
      categoryCode: row.categoryCode,
      modelShorthand: row.modelShorthand,
      serviceId: null,
      liveUpdatedAt: null,
      liveIsNewerThanSource: false,
      variants: [for (final v in row.variants) VariantChange(code: v.code, kind: VariantChangeKind.added, newPrice: v.price, newName: v.name)],
    );
  }
  final liveByCode = {for (final v in live.variants) v.code: v};
  final fileCodes = {for (final v in row.variants) v.code};
  final changes = <VariantChange>[];
  for (final v in row.variants) {
    final l = liveByCode[v.code];
    if (l == null) {
      changes.add(VariantChange(code: v.code, kind: VariantChangeKind.added, newPrice: v.price, newName: v.name));
      continue;
    }
    final p = l.price != v.price, n = l.name != v.name;
    changes.add(VariantChange(
      code: v.code,
      kind: p && n ? VariantChangeKind.priceAndNameChanged : p ? VariantChangeKind.priceChanged : n ? VariantChangeKind.renamed : VariantChangeKind.unchanged,
      oldPrice: l.price, newPrice: v.price, oldName: l.name, newName: v.name,
    ));
  }
  for (final l in live.variants) {
    if (!fileCodes.contains(l.code)) changes.add(VariantChange(code: l.code, kind: VariantChangeKind.keptNotInSource, oldPrice: l.price, newPrice: l.price, oldName: l.name, newName: l.name));
  }
  return ServiceImportDiff(
    categoryCode: row.categoryCode,
    modelShorthand: row.modelShorthand,
    serviceId: live.id,
    liveUpdatedAt: live.updatedAt,
    liveIsNewerThanSource: sourceAsOf == null || live.updatedAt.isAfter(sourceAsOf),
    variants: changes,
  );
}
