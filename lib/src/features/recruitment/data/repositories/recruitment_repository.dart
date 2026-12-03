import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/utils/paginated_result.dart';
import '../../domain/entities/technician_application.dart';
import '../../domain/recruitment_contract.dart';
import '../models/recruitment_models.dart';

/// CMS list filter. Filtering is SERVER-SIDE (never "load all, filter in the
/// app"): status plus at most ONE of applicantType / area / level, ordered by
/// `createdAt desc` — exactly the composite indexes shipped with R-1.
/// When more than one secondary filter is set, [effective] keeps the first in
/// the order applicantType → area → level and drops the rest.
class ApplicationFilter extends Equatable {
  const ApplicationFilter({this.status, this.applicantType, this.area, this.level, this.pageSize = 20});
  final String? status;
  final String? applicantType;
  final String? area;
  final String? level;
  final int pageSize;

  ApplicationFilter get effective {
    if (applicantType != null) return ApplicationFilter(status: status, applicantType: applicantType, pageSize: pageSize);
    if (area != null) return ApplicationFilter(status: status, area: area, pageSize: pageSize);
    return this;
  }

  @override
  List<Object?> get props => [status, applicantType, area, level, pageSize];
}

class InvalidApplicationChangeFailure extends Failure {
  const InvalidApplicationChangeFailure(super.message);
}

/// Technician applications for admin/manager (Rules R-1). Personal data:
/// callers must already hold `Permission.manageRecruitment`.
class RecruitmentRepository {
  RecruitmentRepository({required FirebaseFirestore firestore}) : _db = firestore;
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _apps => _db.collection(RecruitmentContract.applicationsCollection);
  CollectionReference<Map<String, dynamic>> _events(String id) =>
      _apps.doc(id).collection(RecruitmentContract.eventsSubcollection);

  /// Filter + order only; the caller applies the cursor, then `limit`.
  Query<Map<String, dynamic>> buildListQuery(ApplicationFilter filter) {
    final f = filter.effective;
    Query<Map<String, dynamic>> q = _apps;
    if (f.status != null) q = q.where('status', isEqualTo: f.status);
    if (f.applicantType != null) q = q.where('applicantType', isEqualTo: f.applicantType);
    if (f.area != null) q = q.where('area', isEqualTo: f.area);
    if (f.level != null) q = q.where('levelsClaimed', arrayContains: f.level);
    return q.orderBy('createdAt', descending: true);
  }

  Future<Either<Failure, PaginatedResult<TechnicianApplication>>> list(ApplicationFilter f, {DocumentSnapshot? startAfter}) =>
      _guard(() async {
        var q = buildListQuery(f);
        if (startAfter != null) q = q.startAfterDocument(startAfter);
        final s = await q.limit(f.effective.pageSize).get();
        return PaginatedResult(
          items: s.docs.map(TechnicianApplicationMapper.fromSnapshot).toList(growable: false),
          lastDocument: s.docs.isEmpty ? null : s.docs.last,
          hasMore: s.docs.length == f.effective.pageSize,
        );
      });

  Future<Either<Failure, TechnicianApplication>> get(String id) => _guard(() async {
        final s = await _apps.doc(id).get();
        if (!s.exists) throw const _NotFound();
        return TechnicianApplicationMapper.fromSnapshot(s);
      });

  /// Audit history, newest first.
  Future<Either<Failure, List<ApplicationEvent>>> history(String id) => _guard(() async {
        final s = await _events(id).orderBy('at', descending: true).limit(200).get();
        return s.docs.map((d) => ApplicationEventMapper.fromMap(d.id, d.data())).toList(growable: false);
      });

  /// Applies one staff change: application update + its immutable event in
  /// ONE batch (Rules reject either alone). Returns the refreshed application.
  Future<Either<Failure, TechnicianApplication>> apply(
    TechnicianApplication current,
    ApplicationChange change, {
    required String actorUid,
    required String actorRole,
  }) =>
      _guard(() async {
        final eventRef = _events(current.id).doc();
        final w = ApplicationChangeBuilder.build(
            current: current, change: change, eventId: eventRef.id, actorUid: actorUid, actorRole: actorRole);
        final b = _db.batch();
        b.update(_apps.doc(current.id), w.update);
        b.set(eventRef, w.event);
        await b.commit();
        return TechnicianApplicationMapper.fromSnapshot(await _apps.doc(current.id).get());
      });

  Future<Either<Failure, T>> _guard<T>(Future<T> Function() body) async {
    try {
      return Right(await body());
    } on InvalidApplicationChange catch (e) {
      return Left(InvalidApplicationChangeFailure(e.reason));
    } on _NotFound {
      return const Left(NotFoundFailure('application_not_found'));
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return const Left(OperationNotAllowedFailure('permission-denied'));
      if (e.code == 'unavailable' || e.code == 'resource-exhausted') return Left(NetworkFailure(e.code));
      return Left(ServerFailure(e.code));
    }
  }
}

class _NotFound implements Exception {
  const _NotFound();
}
