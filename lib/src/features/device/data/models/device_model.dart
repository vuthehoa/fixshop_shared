import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/device_entity.dart';

class DeviceModel extends DeviceEntity {
  const DeviceModel({
    required super.id,
    required super.deviceCode,
    required super.customerId,
    required super.customerName,
    required super.customerPhone,
    required super.manufacturerId,
    required super.manufacturerName,
    required super.productFamilyId,
    required super.productFamilyName,
    required super.modelId,
    required super.modelName,
    super.variantId,
    super.variantName,
    required super.deviceName,
    required super.serialNumber,
    super.imei,
    super.purchaseDate,
    super.purchaseLocation,
    super.invoiceNumber,
    super.warrantyActivatedAt,
    super.warrantyExpiredAt,
    super.warrantyPeriodMonths,
    super.warrantyVoidedAt,
    super.photoUrls,
    super.note,
    super.status,
    super.createdBy,
    required super.createdAt,
    required super.updatedAt,
    super.deletedAt,
  });

  /// First non-empty string among [keys] ('' when none).
  static String _firstText(Map<String, dynamic> data, List<String> keys) =>
      _optionalText(data, keys) ?? '';

  /// First non-empty string among [keys], or null.
  static String? _optionalText(Map<String, dynamic> data, List<String> keys) {
    for (final k in keys) {
      final v = data[k];
      if (v is String && v.trim().isNotEmpty) return v;
    }
    return null;
  }

  factory DeviceModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return DeviceModel(
      id: doc.id,
      deviceCode: data['deviceCode'] as String? ?? '',
      customerId: data['customerId'] as String? ?? '',
      // The mobile app writes its own field names (`customerName_snapshot`,
      // `brand`, `model`, `name`, `purchasePlace`, `notes`): read them as
      // fallbacks so devices customers register in the app are complete here.
      customerName: _firstText(data, const [
        'customerName',
        'customerName_snapshot',
        'customerNameSnapshot'
      ]),
      customerPhone: data['customerPhone'] as String? ?? '',
      manufacturerId: data['manufacturerId'] as String? ?? '',
      manufacturerName: _firstText(data, const ['manufacturerName', 'brand']),
      productFamilyId: data['productFamilyId'] as String? ?? '',
      productFamilyName: data['productFamilyName'] as String? ?? '',
      modelId: data['modelId'] as String? ?? '',
      modelName: _firstText(data, const ['modelName', 'model']),
      variantId: data['variantId'] as String?,
      variantName: data['variantName'] as String?,
      deviceName: _firstText(data, const ['deviceName', 'name']),
      serialNumber: data['serialNumber'] as String? ?? '',
      imei: data['imei'] as String?,
      purchaseDate: (data['purchaseDate'] as Timestamp?)?.toDate(),
      purchaseLocation:
          _optionalText(data, const ['purchaseLocation', 'purchasePlace']),
      invoiceNumber: data['invoiceNumber'] as String?,
      warrantyActivatedAt:
          (data['warrantyActivatedAt'] as Timestamp?)?.toDate(),
      warrantyExpiredAt: (data['warrantyExpiredAt'] as Timestamp?)?.toDate(),
      warrantyPeriodMonths: data['warrantyPeriodMonths'] as int?,
      warrantyVoidedAt: (data['warrantyVoidedAt'] as Timestamp?)?.toDate(),
      photoUrls:
          (data['photoUrls'] as List<dynamic>?)?.cast<String>() ?? const [],
      note: _optionalText(data, const ['note', 'notes']),
      status: DeviceStatus.fromName(data['status'] as String?),
      createdBy: data['createdBy'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      deletedAt: (data['deletedAt'] as Timestamp?)?.toDate(),
    );
  }

  factory DeviceModel.fromEntity(DeviceEntity entity) {
    return DeviceModel(
      id: entity.id,
      deviceCode: entity.deviceCode,
      customerId: entity.customerId,
      customerName: entity.customerName,
      customerPhone: entity.customerPhone,
      manufacturerId: entity.manufacturerId,
      manufacturerName: entity.manufacturerName,
      productFamilyId: entity.productFamilyId,
      productFamilyName: entity.productFamilyName,
      modelId: entity.modelId,
      modelName: entity.modelName,
      variantId: entity.variantId,
      variantName: entity.variantName,
      deviceName: entity.deviceName,
      serialNumber: entity.serialNumber,
      imei: entity.imei,
      purchaseDate: entity.purchaseDate,
      purchaseLocation: entity.purchaseLocation,
      invoiceNumber: entity.invoiceNumber,
      warrantyActivatedAt: entity.warrantyActivatedAt,
      warrantyExpiredAt: entity.warrantyExpiredAt,
      warrantyPeriodMonths: entity.warrantyPeriodMonths,
      warrantyVoidedAt: entity.warrantyVoidedAt,
      photoUrls: entity.photoUrls,
      note: entity.note,
      status: entity.status,
      createdBy: entity.createdBy,
      createdAt: entity.createdAt,
      updatedAt: entity.updatedAt,
      deletedAt: entity.deletedAt,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'deviceCode': deviceCode,
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'manufacturerId': manufacturerId,
      'manufacturerName': manufacturerName,
      'productFamilyId': productFamilyId,
      'productFamilyName': productFamilyName,
      'modelId': modelId,
      'modelName': modelName,
      'variantId': variantId,
      'variantName': variantName,
      'deviceName': deviceName,
      'serialNumber': serialNumber,
      'imei': imei,
      'purchaseDate':
          purchaseDate == null ? null : Timestamp.fromDate(purchaseDate!),
      'purchaseLocation': purchaseLocation,
      'invoiceNumber': invoiceNumber,
      'warrantyActivatedAt': warrantyActivatedAt == null
          ? null
          : Timestamp.fromDate(warrantyActivatedAt!),
      'warrantyExpiredAt': warrantyExpiredAt == null
          ? null
          : Timestamp.fromDate(warrantyExpiredAt!),
      'warrantyPeriodMonths': warrantyPeriodMonths,
      'warrantyVoidedAt': warrantyVoidedAt == null
          ? null
          : Timestamp.fromDate(warrantyVoidedAt!),
      'photoUrls': photoUrls,
      'note': note,
      'status': status.name,
      'createdBy': createdBy,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'deletedAt': deletedAt == null ? null : Timestamp.fromDate(deletedAt!),
    };
  }

  /// Update payload — never touches createdAt/createdBy/status/deletedAt.
  /// Status and deletedAt are only ever changed via archive/restore.
  Map<String, dynamic> toUpdateMap() {
    return {
      'deviceCode': deviceCode,
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'manufacturerId': manufacturerId,
      'manufacturerName': manufacturerName,
      'productFamilyId': productFamilyId,
      'productFamilyName': productFamilyName,
      'modelId': modelId,
      'modelName': modelName,
      'variantId': variantId,
      'variantName': variantName,
      'deviceName': deviceName,
      'serialNumber': serialNumber,
      'imei': imei,
      'purchaseDate':
          purchaseDate == null ? null : Timestamp.fromDate(purchaseDate!),
      'purchaseLocation': purchaseLocation,
      'invoiceNumber': invoiceNumber,
      'photoUrls': photoUrls,
      'note': note,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }
}
