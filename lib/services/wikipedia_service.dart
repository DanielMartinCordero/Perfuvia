import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/wiki_summary.dart';

/// Resumen de Wikipedia de una marca, para la tarjeta "Marca del día".
///
/// Usa la API REST pública de Wikipedia (sin clave):
///   GET https://es.wikipedia.org/api/rest_v1/page/summary/{título}
/// Primero en español; si no hay artículo (404) o el título es ambiguo
/// (página de desambiguación), prueba en inglés.
///
/// En web funciona porque Wikipedia responde con
/// Access-Control-Allow-Origin: *. No se añaden cabeceras propias: una
/// cabecera no estándar haría que el navegador mandase antes una petición
/// OPTIONS (preflight) y, si no estuviera permitida, la bloquearía.
class WikipediaService {
  WikipediaService._();

  /// Una sola instancia para toda la app: así la caché se comparte.
  static final WikipediaService instance = WikipediaService._();

  static const Duration _timeout = Duration(seconds: 6);
  static const List<String> _languages = ['es', 'en'];

  final http.Client _client = http.Client();

  // Caché en memoria por marca. Guarda también los null (marca sin
  // artículo) para no volver a preguntar; los fallos de red no se guardan.
  final Map<String, WikiSummary?> _cache = {};

  /// Resumen de la marca o null si no hay artículo o falla la red. Nunca
  /// lanza: la tarjeta simplemente sale sin texto.
  Future<WikiSummary?> summaryFor(String brand) async {
    if (_cache.containsKey(brand)) return _cache[brand];
    try {
      for (final String lang in _languages) {
        final WikiSummary? summary = await _fetch(lang, brand);
        if (summary != null) {
          _cache[brand] = summary;
          return summary;
        }
      }
      _cache[brand] = null; // no hay artículo en ningún idioma
      return null;
    } catch (e) {
      debugPrint('Wikipedia no disponible para "$brand": $e');
      return null;
    }
  }

  /// Un idioma. null si no hay artículo útil (404, desambiguación o sin
  /// texto). Los errores de red y de servidor se lanzan.
  Future<WikiSummary?> _fetch(String lang, String title) async {
    // Los títulos de Wikipedia usan _ en vez de espacios; el resto se
    // codifica (acentos, &, /...)
    final String encoded = Uri.encodeComponent(title.replaceAll(' ', '_'));
    final Uri url = Uri.parse(
      'https://$lang.wikipedia.org/api/rest_v1/page/summary/$encoded',
    );
    final http.Response response = await _client.get(url).timeout(_timeout);

    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', url);
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! Map<String, dynamic>) return null;
    if (json['type'] == 'disambiguation') return null;

    final WikiSummary summary = WikiSummary.fromJson(json);
    return summary.extract.isEmpty ? null : summary;
  }
}
