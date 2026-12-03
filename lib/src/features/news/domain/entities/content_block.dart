import 'package:equatable/equatable.dart';

/// ContentBlocks v1 — the article body. Structured data, never HTML: the web
/// renders each block with its own React component, so there is nothing to
/// sanitize and no way to inject markup. Wire format: a JSON array of maps
/// keyed by `t` (see contract/news_recruitment_v1.json → news.blockTypes).
///
/// Unknown block types are preserved as [UnknownBlock] on read (forward
/// compatibility) but rejected by the validator on save.
sealed class ContentBlock extends Equatable {
  const ContentBlock();

  String get type;
  Map<String, dynamic> toJson();

  static ContentBlock fromJson(Map<String, dynamic> j) {
    final t = j['t'];
    switch (t) {
      case 'h2':
      case 'h3':
        return HeadingBlock(level: t == 'h2' ? 2 : 3, text: _str(j['text']));
      case 'p':
        return ParagraphBlock(spans: TextSpanData.listFrom(j['spans']));
      case 'ul':
      case 'ol':
        final items = (j['items'] is List ? j['items'] as List : const [])
            .map((e) => TextSpanData.listFrom(e))
            .toList(growable: false);
        return ListBlock(ordered: t == 'ol', items: items);
      case 'quote':
        return QuoteBlock(spans: TextSpanData.listFrom(j['spans']), cite: _optStr(j['cite']));
      case 'img':
        return ImageBlock(
          path: _str(j['path']),
          url: _str(j['url']),
          alt: _str(j['alt']),
          caption: _optStr(j['caption']),
          width: _int(j['w']),
          height: _int(j['h']),
        );
      case 'table':
        final head = (j['head'] is List ? j['head'] as List : const []).map(_str).toList(growable: false);
        final rows = (j['rows'] is List ? j['rows'] as List : const [])
            .map((r) => (r is List ? r : const []).map(_str).toList(growable: false))
            .toList(growable: false);
        return TableBlock(head: head, rows: rows);
      case 'video':
        return VideoBlock(provider: _str(j['provider']), id: _str(j['id']), title: _str(j['title']));
      case 'levels':
        return const LevelsBlock();
      case 'cta':
        return CtaBlock(kind: _str(j['kind']));
      default:
        return UnknownBlock(Map<String, dynamic>.unmodifiable(j));
    }
  }

  static List<ContentBlock> listFromJson(Object? raw) => raw is List
      ? raw.whereType<Map>().map((m) => fromJson(Map<String, dynamic>.from(m))).toList(growable: false)
      : const [];

  static List<Map<String, dynamic>> listToJson(List<ContentBlock> blocks) =>
      blocks.map((b) => b.toJson()).toList(growable: false);

  /// Plain text of the block (reading time, search, previews).
  String get plainText;
}

/// Inline text run. `href` is validated against the link allowlist on save.
class TextSpanData extends Equatable {
  const TextSpanData(this.text, {this.bold = false, this.italic = false, this.href});

  final String text;
  final bool bold;
  final bool italic;
  final String? href;

  factory TextSpanData.fromJson(Map<String, dynamic> j) => TextSpanData(
        _str(j['text']),
        bold: j['b'] == true,
        italic: j['i'] == true,
        href: _optStr(j['href']),
      );

  static List<TextSpanData> listFrom(Object? raw) => raw is List
      ? raw.whereType<Map>().map((m) => TextSpanData.fromJson(Map<String, dynamic>.from(m))).toList(growable: false)
      : const [];

  Map<String, dynamic> toJson() => {
        'text': text,
        if (bold) 'b': true,
        if (italic) 'i': true,
        if (href != null && href!.isNotEmpty) 'href': href,
      };

  @override
  List<Object?> get props => [text, bold, italic, href];
}

String _spansText(List<TextSpanData> s) => s.map((e) => e.text).join();

class HeadingBlock extends ContentBlock {
  const HeadingBlock({required this.level, required this.text}) : assert(level == 2 || level == 3);
  final int level;
  final String text;
  @override
  String get type => 'h$level';
  @override
  Map<String, dynamic> toJson() => {'t': type, 'text': text};
  @override
  String get plainText => text;
  @override
  List<Object?> get props => [level, text];
}

class ParagraphBlock extends ContentBlock {
  const ParagraphBlock({required this.spans});
  final List<TextSpanData> spans;
  @override
  String get type => 'p';
  @override
  Map<String, dynamic> toJson() => {'t': 'p', 'spans': spans.map((s) => s.toJson()).toList()};
  @override
  String get plainText => _spansText(spans);
  @override
  List<Object?> get props => [spans];
}

class ListBlock extends ContentBlock {
  const ListBlock({required this.ordered, required this.items});
  final bool ordered;
  final List<List<TextSpanData>> items;
  @override
  String get type => ordered ? 'ol' : 'ul';
  @override
  Map<String, dynamic> toJson() => {
        't': type,
        'items': items.map((i) => i.map((s) => s.toJson()).toList()).toList(),
      };
  @override
  String get plainText => items.map(_spansText).join('\n');
  @override
  List<Object?> get props => [ordered, items];
}

class QuoteBlock extends ContentBlock {
  const QuoteBlock({required this.spans, this.cite});
  final List<TextSpanData> spans;
  final String? cite;
  @override
  String get type => 'quote';
  @override
  Map<String, dynamic> toJson() => {
        't': 'quote',
        'spans': spans.map((s) => s.toJson()).toList(),
        if (cite != null && cite!.isNotEmpty) 'cite': cite,
      };
  @override
  String get plainText => _spansText(spans);
  @override
  List<Object?> get props => [spans, cite];
}

class ImageBlock extends ContentBlock {
  const ImageBlock({
    required this.path,
    required this.url,
    required this.alt,
    this.caption,
    required this.width,
    required this.height,
  });
  final String path;
  final String url;
  final String alt;
  final String? caption;
  final int width;
  final int height;
  @override
  String get type => 'img';
  @override
  Map<String, dynamic> toJson() => {
        't': 'img',
        'path': path,
        'url': url,
        'alt': alt,
        if (caption != null && caption!.isNotEmpty) 'caption': caption,
        'w': width,
        'h': height,
      };
  @override
  String get plainText => caption ?? '';
  @override
  List<Object?> get props => [path, url, alt, caption, width, height];
}

class TableBlock extends ContentBlock {
  const TableBlock({required this.head, required this.rows});
  final List<String> head;
  final List<List<String>> rows;
  @override
  String get type => 'table';
  @override
  Map<String, dynamic> toJson() => {'t': 'table', 'head': head, 'rows': rows};
  @override
  String get plainText => [head.join(' '), ...rows.map((r) => r.join(' '))].join('\n');
  @override
  List<Object?> get props => [head, rows];
}

class VideoBlock extends ContentBlock {
  const VideoBlock({required this.provider, required this.id, required this.title});
  final String provider;
  final String id;
  final String title;
  @override
  String get type => 'video';
  @override
  Map<String, dynamic> toJson() => {'t': 'video', 'provider': provider, 'id': id, 'title': title};
  @override
  String get plainText => title;
  @override
  List<Object?> get props => [provider, id, title];
}

/// Recruitment only: the web renders LV1–LV3 from its i18n dictionary (the
/// approved wording), so the levels are never re-typed per article.
class LevelsBlock extends ContentBlock {
  const LevelsBlock();
  @override
  String get type => 'levels';
  @override
  Map<String, dynamic> toJson() => const {'t': 'levels'};
  @override
  String get plainText => '';
  @override
  List<Object?> get props => const [];
}

/// Call-to-action rendered by the web from official config (never a typed
/// phone number or URL in content).
class CtaBlock extends ContentBlock {
  const CtaBlock({required this.kind});
  final String kind;
  @override
  String get type => 'cta';
  @override
  Map<String, dynamic> toJson() => {'t': 'cta', 'kind': kind};
  @override
  String get plainText => '';
  @override
  List<Object?> get props => [kind];
}

class UnknownBlock extends ContentBlock {
  const UnknownBlock(this.raw);
  final Map<String, dynamic> raw;
  @override
  String get type => raw['t']?.toString() ?? '';
  @override
  Map<String, dynamic> toJson() => raw;
  @override
  String get plainText => '';
  @override
  List<Object?> get props => [raw];
}

String _str(Object? v) => v is String ? v : '';
String? _optStr(Object? v) => v is String && v.isNotEmpty ? v : null;
int _int(Object? v) => v is int ? v : (v is num ? v.toInt() : 0);
