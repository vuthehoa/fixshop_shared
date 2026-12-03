abstract final class FirestoreConstants {
  // ── Core collections ──────────────────────────────────────────────────────
  static const String users = 'users';
  static const String customers = 'customers';

  // ── Product catalog ───────────────────────────────────────────────────────
  static const String brands = 'brands';
  static const String productFamilies = 'product_families';
  static const String models = 'models';
  static const String variants = 'variants';
  static const String repairServices = 'repair_services';

  /// Booking summary of `repair_services/{id}` (same doc ID), written in the
  /// SAME batch as every service write — see catalog_eligibility.dart.
  static const String catalogEligibility = 'catalog_eligibility';

  /// Per-MODEL booking summary `{modelId, offers: {serviceId: {variantCode:
  /// price}}}`, recomputed in the SAME transaction as every service write —
  /// see catalog_model_offers.dart.
  static const String catalogModelOffers = 'catalog_model_offers';

  // ── Devices ───────────────────────────────────────────────────────────────
  static const String devices = 'devices';

  // ── Repair lifecycle ──────────────────────────────────────────────────────
  static const String repairOrders = 'repair_orders';
  static const String repairHistories = 'repair_histories';

  // ── Warranties ────────────────────────────────────────────────────────────
  static const String warranties = 'warranties';

  // ── Documents (PDF metadata) ──────────────────────────────────────────────
  static const String documents = 'documents';

  // ── Notifications ─────────────────────────────────────────────────────────
  static const String notifications = 'notifications';

  // ── Audit trail (written by Cloud Functions only) ─────────────────────────
  static const String activityLogs = 'activity_logs';
  static const String manufacturers = 'manufacturers';
  static const String products = 'products';
  static const String serviceCategories = 'service_categories';

  // ── News + technician recruitment (contract/news_recruitment_v1.json) ─────
  static const String newsCategories = 'news_categories';
  static const String newsArticles = 'news_articles';
  static const String newsSlugs = 'news_slugs';
  static const String technicianApplications = 'technician_applications';
  static const String technicianApplicationKeys = 'technician_application_keys';
}
