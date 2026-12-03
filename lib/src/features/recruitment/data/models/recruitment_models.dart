import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/technician_application.dart';
import '../../domain/recruitment_contract.dart';

DateTime? _date(Object? v) => v is Timestamp ? v.toDate() : (v is DateTime ? v : null);
List<String> _strList(Object? v) => (v as List?)?.whereType<String>().toList(growable: false) ?? const [];

abstract final class TechnicianApplicationMapper {
  static TechnicianApplication fromMap(String id, Map<String, dynamic> d) => TechnicianApplication(
        id: id,
        applicantType: d['applicantType'] as String? ?? 'individual',
        fullName: d['fullName'] as String? ?? '',
        phone: d['phone'] as String? ?? '',
        email: (d['email'] as String?)?.isNotEmpty == true ? d['email'] as String : null,
        province: d['province'] as String? ?? 'hcm',
        area: d['area'] as String? ?? '',
        areaNote: d['areaNote'] as String? ?? '',
        levelsClaimed: _strList(d['levelsClaimed']),
        specialties: _strList(d['specialties']),
        brands: _strList(d['brands']),
        families: _strList(d['families']),
        modelsNote: d['modelsNote'] as String? ?? '',
        experienceYears: (d['experienceYears'] as num?)?.toInt() ?? 0,
        capabilityNote: d['capabilityNote'] as String? ?? '',
        equipmentNote: d['equipmentNote'] as String? ?? '',
        evidenceLinks: _strList(d['evidenceLinks']),
        locale: d['locale'] as String? ?? 'vi',
        sourceArticleId: d['sourceArticleId'] as String?,
        status: d['status'] as String? ?? 'NEW',
        verifiedLevels: d['verifiedLevels'] is Map
            ? {
                for (final e in (d['verifiedLevels'] as Map).entries)
                  if (e.key is String && e.value is String) e.key as String: e.value as String,
              }
            : const {},
        assigneeUid: d['assigneeUid'] as String?,
        staffNote: d['staffNote'] as String? ?? '',
        createdAt: _date(d['createdAt']),
        updatedAt: _date(d['updatedAt']),
        updatedBy: d['updatedBy'] as String?,
      );

  static TechnicianApplication fromSnapshot(DocumentSnapshot<Map<String, dynamic>> s) =>
      fromMap(s.id, s.data() ?? const {});
}

abstract final class ApplicationEventMapper {
  static ApplicationEvent fromMap(String id, Map<String, dynamic> d) => ApplicationEvent(
        id: id,
        type: d['type'] as String? ?? '',
        from: d['from'] as String?,
        to: d['to'] as String?,
        level: d['level'] as String?,
        actorUid: d['actorUid'] as String? ?? '',
        actorRole: d['actorRole'] as String? ?? '',
        at: _date(d['at']),
      );
}

/// A single staff action on an application.
sealed class ApplicationChange {
  const ApplicationChange();
}

class StatusChange extends ApplicationChange {
  const StatusChange(this.to);
  final String to;
}

class LevelVerificationChange extends ApplicationChange {
  const LevelVerificationChange(this.level, this.state);
  final String level;
  final String state;
}

class AssigneeChange extends ApplicationChange {
  const AssigneeChange(this.assigneeUid);
  final String? assigneeUid;
}

class NoteChange extends ApplicationChange {
  const NoteChange(this.note);
  final String note;
}

class InvalidApplicationChange implements Exception {
  const InvalidApplicationChange(this.reason);
  final String reason;
  @override
  String toString() => 'InvalidApplicationChange($reason)';
}

/// Builds the two writes that MUST go in one batch: the application update and
/// its audit event. Rules (R-1) accept a staff update only when it touches the
/// allowed staff fields, stamps `updatedAt == request.time`,
/// `updatedBy == auth.uid`, sets `lastEventId`, and `events/{lastEventId}`
/// exists after the batch with `actorUid == auth.uid` and `at == request.time`.
abstract final class ApplicationChangeBuilder {
  static ({Map<String, dynamic> update, Map<String, dynamic> event}) build({
    required TechnicianApplication current,
    required ApplicationChange change,
    required String eventId,
    required String actorUid,
    required String actorRole,
  }) {
    final Map<String, dynamic> update;
    final Map<String, dynamic> event;
    switch (change) {
      case StatusChange(:final to):
        if (!RecruitmentContract.statuses.contains(to)) throw const InvalidApplicationChange('unknown_status');
        if (!RecruitmentContract.canTransition(current.status, to)) throw const InvalidApplicationChange('transition_not_allowed');
        update = {'status': to};
        event = {'type': 'status', 'from': current.status, 'to': to};
      case LevelVerificationChange(:final level, :final state):
        if (!RecruitmentContract.levels.contains(level)) throw const InvalidApplicationChange('unknown_level');
        if (!RecruitmentContract.verificationStates.contains(state)) throw const InvalidApplicationChange('unknown_state');
        final from = current.verificationOf(level);
        if (from == state) throw const InvalidApplicationChange('no_change');
        update = {'verifiedLevels.$level': state};
        event = {'type': 'level', 'level': level, 'from': from, 'to': state};
      case AssigneeChange(:final assigneeUid):
        if (assigneeUid == current.assigneeUid) throw const InvalidApplicationChange('no_change');
        update = {'assigneeUid': assigneeUid};
        event = {'type': 'assign', 'from': current.assigneeUid, 'to': assigneeUid};
      case NoteChange(:final note):
        final n = note.trim();
        if (n.length > RecruitmentContract.staffNoteMax) throw const InvalidApplicationChange('note_too_long');
        if (n == current.staffNote) throw const InvalidApplicationChange('no_change');
        update = {'staffNote': n};
        event = {'type': 'note', 'from': null, 'to': n};
    }
    return (
      update: {
        ...update,
        'lastEventId': eventId,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': actorUid,
      },
      event: {
        'type': event['type'],
        'from': event['from'],
        'to': event['to'],
        'level': event['level'],
        'actorUid': actorUid,
        'actorRole': actorRole,
        'at': FieldValue.serverTimestamp(),
      },
    );
  }
}
