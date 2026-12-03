enum Permission {
  // Employee management
  createEmployee,
  readEmployee,
  updateEmployee,
  disableEmployee,
  deleteEmployee,
  resetEmployeePassword,
  updateEmployeeRole,

  // Activity logs
  viewActivityLogs,

  // Future modules (declared now so PermissionResolver is extensible)
  viewCustomer,
  manageCustomer,
  viewCatalog,
  manageCatalog,
  viewDevice,
  manageDevice,
  viewRepairOrder,
  createRepairOrder,
  updateRepairOrder,
  assignRepairOrder,
  completeRepairOrder,
  viewReports,
  manageSystemSettings,
  // Existing CMS references; declaration alone grants no non-admin rights.
  manageWarranty,
  cancelRepairOrder,
  viewNotifications,
  sendNotifications,

  // 2026-11-14 — CMS core pages (mirror of firestore.rules)
  /// support_requests inbox (rules: isSupportStaff = admin/manager/reception).
  manageSupportRequests,
  /// system_health/latest (rules: admin/manager read).
  viewSystemHealth,

  // 2026-12-03 — News platform + technician recruitment (rules: R-1, admin/manager).
  /// Create/edit/hide news articles and categories, upload news images.
  manageNews,
  /// Publish / schedule / feature articles (placement on the homepage).
  publishNews,
  /// Hard-delete a DRAFT article (admin only — published content is hidden, never deleted).
  deleteNewsDraft,
  /// Read technician applications (personal data) and change status / verified levels / assignee.
  manageRecruitment,
}
