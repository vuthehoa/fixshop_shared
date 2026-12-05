import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fixshop_shared/src/features/device/data/models/device_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Devices registered in the MOBILE app use their own field names
/// (fixshop-mobile-app DeviceModel.registrationFirestorePayload). The CMS must
/// show them complete: name, brand, model, customer, purchase place, notes.
void main() {
  test('mobile-registered device: fallbacks fill every CMS field', () async {
    final db = FakeFirebaseFirestore();
    await db.collection('devices').doc('d1').set({
      'customerId': 'cust-1',
      'customerName_snapshot': 'Nguyễn Văn A',
      'brand': 'Apple',
      'model': 'iPhone 15 Pro',
      'name': 'Máy của tôi',
      'modelId': 'm-ip15p',
      'serialNumber': 'F2L0001',
      'purchasePlace': 'FixShop Q1',
      'notes': 'Trầy nhẹ',
      'status': 'idle',
      'deviceCode': 'TB-001',
    });
    final d = DeviceModel.fromFirestore(
        await db.collection('devices').doc('d1').get());
    expect(d.customerName, 'Nguyễn Văn A');
    expect(d.manufacturerName, 'Apple');
    expect(d.modelName, 'iPhone 15 Pro');
    expect(d.deviceName, 'Máy của tôi');
    expect(d.purchaseLocation, 'FixShop Q1');
    expect(d.note, 'Trầy nhẹ');
  });

  test('CMS-shaped device: its own fields win over the mobile aliases',
      () async {
    final db = FakeFirebaseFirestore();
    await db.collection('devices').doc('d2').set({
      'customerName': 'CMS name',
      'customerName_snapshot': 'old',
      'manufacturerName': 'Samsung',
      'brand': 'x',
      'modelName': 'Galaxy S24',
      'model': 'y',
      'deviceName': 'Máy CMS',
      'name': 'z',
      'note': 'n1',
      'notes': 'n2',
    });
    final d = DeviceModel.fromFirestore(
        await db.collection('devices').doc('d2').get());
    expect(d.customerName, 'CMS name');
    expect(d.manufacturerName, 'Samsung');
    expect(d.modelName, 'Galaxy S24');
    expect(d.deviceName, 'Máy CMS');
    expect(d.note, 'n1');
  });
}
