import 'package:equatable/equatable.dart';

import '../../../auth/domain/entities/user_entity.dart';
import '../services/catalog_eligibility.dart';
import '../services/catalog_model_offers.dart';

/// Who is writing a `repair_services` document and from where.
///
/// - [source] is stamped on the same-batch `catalog_eligibility` doc.
/// - When [actorId] AND [actorRole] are both known, an update that changes
///   any variant price/enabled flag (or the service-level `enabled` flag)
///   also writes an `UPDATE_REPAIR_SERVICE_PRICING` activity log in the SAME
///   transaction, so a price change can never land without its audit row.
///
/// [onModelOffersSynced] is called AFTER the write committed, once per
/// `catalog_model_offers/{modelId}` document it recomputed (two when a service
/// moved to another model) — the CMS shows [ModelOffersSyncResult.warning] to
/// the admin when a model exceeds the rules' technical bound.
class RepairServiceWriteContext extends Equatable {
  final CatalogEligibilitySource source;
  final String? actorId;
  final UserRole? actorRole;
  final void Function(ModelOffersSyncResult result)? onModelOffersSynced;

  /// Bulk writers (catalog import) set this: the datasource then does NOT
  /// recompute `catalog_public/category_summary` after each write — it only
  /// reports the touched category ids through [onCatalogCategoriesTouched], and
  /// the caller syncs them ONCE at the end (one query per category instead of
  /// one per written service).
  final bool deferCatalogPublicSync;
  final void Function(Set<String> categoryIds)? onCatalogCategoriesTouched;

  const RepairServiceWriteContext({
    this.source = CatalogEligibilitySource.cms,
    this.actorId,
    this.actorRole,
    this.onModelOffersSynced,
    this.deferCatalogPublicSync = false,
    this.onCatalogCategoriesTouched,
  });

  bool get canAudit =>
      actorId != null && actorId!.isNotEmpty && actorRole != null;

  @override
  List<Object?> get props =>
      [source, actorId, actorRole, deferCatalogPublicSync];
}
