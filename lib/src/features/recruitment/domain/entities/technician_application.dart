import 'package:equatable/equatable.dart';

import '../recruitment_contract.dart';

/// `technician_applications/{uid}` — PRIVATE (personal data). Only
/// admin/manager can read it. The applicant creates it once (web) and can
/// never write `status`, `verifiedLevels`, `assigneeUid` or `staffNote`.
class TechnicianApplication extends Equatable {
  const TechnicianApplication({
    required this.id,
    required this.applicantType,
    required this.fullName,
    required this.phone,
    this.email,
    required this.province,
    required this.area,
    this.areaNote = '',
    required this.levelsClaimed,
    required this.specialties,
    required this.brands,
    this.families = const [],
    this.modelsNote = '',
    required this.experienceYears,
    this.capabilityNote = '',
    this.equipmentNote = '',
    this.evidenceLinks = const [],
    required this.locale,
    this.sourceArticleId,
    required this.status,
    this.verifiedLevels = const {},
    this.assigneeUid,
    this.staffNote = '',
    this.createdAt,
    this.updatedAt,
    this.updatedBy,
  });

  /// = applicant uid (one application per account).
  final String id;
  final String applicantType;
  final String fullName;
  final String phone;
  final String? email;
  final String province;
  final String area;
  final String areaNote;

  /// Self-declared by the applicant.
  final List<String> levelsClaimed;
  final List<String> specialties;
  final List<String> brands;
  final List<String> families;
  final String modelsNote;
  final int experienceYears;
  final String capabilityNote;
  final String equipmentNote;
  final List<String> evidenceLinks;
  final String locale;
  final String? sourceArticleId;
  final String status;

  /// Set ONLY by FixShop staff, per level, independent of [levelsClaimed].
  final Map<String, String> verifiedLevels;
  final String? assigneeUid;
  final String staffNote;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? updatedBy;

  /// Verification state of [level] ("unassessed" when never touched).
  String verificationOf(String level) => verifiedLevels[level] ?? 'unassessed';

  List<String> get verifiedLevelCodes =>
      RecruitmentContract.levels.where((l) => verifiedLevels[l] == 'verified').toList(growable: false);

  String get maskedPhone => RecruitmentContract.maskPhone(phone);

  @override
  List<Object?> get props => [
        id, applicantType, fullName, phone, email, province, area, areaNote, levelsClaimed, specialties, brands,
        families, modelsNote, experienceYears, capabilityNote, equipmentNote, evidenceLinks, locale, sourceArticleId,
        status, verifiedLevels, assigneeUid, staffNote, createdAt, updatedAt, updatedBy,
      ];
}

/// `technician_applications/{id}/events/{eventId}` — immutable audit entry.
class ApplicationEvent extends Equatable {
  const ApplicationEvent({
    required this.id,
    required this.type,
    this.from,
    this.to,
    this.level,
    required this.actorUid,
    required this.actorRole,
    this.at,
  });

  final String id;

  /// status | level | assign | note
  final String type;
  final String? from;
  final String? to;
  final String? level;
  final String actorUid;
  final String actorRole;
  final DateTime? at;

  @override
  List<Object?> get props => [id, type, from, to, level, actorUid, actorRole, at];
}
