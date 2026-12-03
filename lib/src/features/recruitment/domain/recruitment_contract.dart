/// Technician recruitment contract v1 — Dart mirror of
/// `contract/news_recruitment_v1.json` → `recruitment` (parity test:
/// `test/news_recruitment_contract_test.dart`).
///
/// Business decisions (owner, 2026-12-03): individuals AND repair shops;
/// phase 1 = TP.HCM only; LV1 Thay thế linh kiện / LV2 Sửa chữa linh kiện /
/// LV3 Sửa chữa bo mạch, bắt pan/bệnh; claimed levels and verified levels are
/// separate; LV3 is never verified automatically.
abstract final class RecruitmentContract {
  static const String applicationsCollection = 'technician_applications';

  /// `technician_application_keys/{sha256hex(phone)}` — one application per
  /// phone number (created by the web in the same batch as the application).
  static const String applicationKeysCollection = 'technician_application_keys';

  /// Subcollection `technician_applications/{id}/events/{eventId}` — audit log.
  static const String eventsSubcollection = 'events';

  static const List<String> applicantTypes = ['individual', 'shop', 'center'];
  static const List<String> levels = ['LV1', 'LV2', 'LV3'];
  static const List<String> verificationStates = ['unassessed', 'pending', 'verified', 'not_verified'];
  static const List<String> statuses = ['NEW', 'CONTACTING', 'VERIFYING', 'APPROVED', 'REJECTED', 'INACTIVE'];
  static const Map<String, List<String>> transitions = {
    'NEW': ['CONTACTING', 'REJECTED'],
    'CONTACTING': ['VERIFYING', 'REJECTED', 'NEW'],
    'VERIFYING': ['APPROVED', 'REJECTED', 'CONTACTING'],
    'APPROVED': ['INACTIVE'],
    'REJECTED': ['CONTACTING'],
    'INACTIVE': ['CONTACTING'],
  };
  static const List<String> eventTypes = ['status', 'level', 'assign', 'note'];
  static const List<String> provinces = ['hcm'];

  /// Former Ho Chi Minh City units (see JSON `$areasComment`: districts were
  /// abolished on 2025-07-01; scope of the merged provinces = owner decision).
  static const List<String> areas = [
    'thu-duc', 'q1', 'q3', 'q4', 'q5', 'q6', 'q7', 'q8', 'q10', 'q11', 'q12', 'binh-tan', 'binh-thanh', 'go-vap',
    'phu-nhuan', 'tan-binh', 'tan-phu', 'binh-chanh', 'can-gio', 'cu-chi', 'hoc-mon', 'nha-be',
  ];
  static const List<String> specialties = [
    'screen', 'battery', 'glass', 'camera', 'speaker-mic', 'charging-port', 'socket-cable', 'component-repair',
    'mainboard', 'power-short', 'ic', 'diagnosis', 'other',
  ];
  static const List<String> brands = [
    'apple', 'samsung', 'xiaomi', 'oppo', 'realme', 'oneplus', 'huawei', 'vivo', 'nokia', 'motorola', 'other',
  ];
  static const Map<String, List<String>> families = {
    'apple': ['iphone', 'ipad', 'airpods'],
    'samsung': ['galaxy-s', 'galaxy-z', 'galaxy-a', 'galaxy-note'],
    'xiaomi': ['xiaomi', 'redmi', 'poco'],
  };
  static final RegExp phonePattern = RegExp(r'^0(3|5|7|8|9)[0-9]{8}$');

  static const int fullNameMax = 80;
  static const int emailMax = 120;
  static const int areaNoteMax = 200;
  static const int modelsNoteMax = 300;
  static const int capabilityNoteMax = 1500;
  static const int equipmentNoteMax = 500;
  static const int evidenceLinksMax = 3;
  static const int urlMax = 500;
  static const int experienceYearsMax = 50;
  static const int staffNoteMax = 2000;
  static const int consentVersionMax = 20;

  static bool canTransition(String from, String to) => transitions[from]?.contains(to) ?? false;

  /// "+84 90 555 5538" / "84905555538" / "090.555.5538" → "0905555538"; null if invalid.
  static String? normalizePhone(String input) {
    var d = input.replaceAll(RegExp(r'[\s.\-()]'), '');
    if (d.startsWith('+84')) {
      d = '0${d.substring(3)}';
    } else if (d.startsWith('84') && d.length == 11) {
      d = '0${d.substring(2)}';
    }
    return phonePattern.hasMatch(d) ? d : null;
  }

  /// List view masking: "0905555538" → "090 xxx x538".
  static String maskPhone(String phone) =>
      phone.length == 10 ? '${phone.substring(0, 3)} xxx x${phone.substring(7)}' : 'xxx';
}
