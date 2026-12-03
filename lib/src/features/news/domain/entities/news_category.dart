import 'package:equatable/equatable.dart';

enum NewsCategoryStatus {
  active,
  hidden;

  static NewsCategoryStatus fromName(String? v) =>
      NewsCategoryStatus.values.firstWhere((e) => e.name == v, orElse: () => NewsCategoryStatus.hidden);
}

/// `news_categories/{code}` — the doc id IS the code (URL segment
/// `/tin-tuc/danh-muc/{code}`), so codes are unique by construction.
/// Names/descriptions are per language; a missing EN name means the category
/// is not shown on /en.
class NewsCategory extends Equatable {
  const NewsCategory({
    required this.code,
    required this.name,
    this.description = const {},
    this.sortOrder = 0,
    this.status = NewsCategoryStatus.active,
    this.createdAt,
    this.updatedAt,
    this.updatedBy,
  });

  final String code;

  /// `{vi: …, en?: …}`
  final Map<String, String> name;
  final Map<String, String> description;
  final int sortOrder;
  final NewsCategoryStatus status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? updatedBy;

  String? nameIn(String lang) {
    final v = name[lang];
    return v == null || v.trim().isEmpty ? null : v;
  }

  NewsCategory copyWith({Map<String, String>? name, Map<String, String>? description, int? sortOrder, NewsCategoryStatus? status}) =>
      NewsCategory(
        code: code,
        name: name ?? this.name,
        description: description ?? this.description,
        sortOrder: sortOrder ?? this.sortOrder,
        status: status ?? this.status,
        createdAt: createdAt,
        updatedAt: updatedAt,
        updatedBy: updatedBy,
      );

  @override
  List<Object?> get props => [code, name, description, sortOrder, status, createdAt, updatedAt, updatedBy];
}
