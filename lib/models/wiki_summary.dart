/// Resumen de una página de Wikipedia (API REST page/summary).
class WikiSummary {
  final String title;

  /// Primer párrafo del artículo, en texto plano.
  final String extract;

  /// Miniatura del artículo, si la tiene.
  final String? thumbnailUrl;

  /// Página del artículo, para el enlace "Fuente: Wikipedia".
  final String? pageUrl;

  const WikiSummary({
    required this.title,
    required this.extract,
    this.thumbnailUrl,
    this.pageUrl,
  });

  /// Respuesta JSON de /page/summary/{título}. Los campos que interesan:
  /// {title, extract, thumbnail: {source}, content_urls: {desktop: {page}}}
  factory WikiSummary.fromJson(Map<String, dynamic> json) {
    final thumbnail = json['thumbnail'];
    final urls = json['content_urls'];
    final desktop = urls is Map ? urls['desktop'] : null;
    return WikiSummary(
      title: json['title'] as String? ?? '',
      extract: json['extract'] as String? ?? '',
      thumbnailUrl: thumbnail is Map ? thumbnail['source'] as String? : null,
      pageUrl: desktop is Map ? desktop['page'] as String? : null,
    );
  }
}
