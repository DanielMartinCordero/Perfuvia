/// Dirección de la API REST de Wikipedia, para la tarjeta "Marca del día".
///
/// No va escrita en el código: llega al compilar desde
/// `config/dart_defines.json` (ver config/dart_defines.example.json):
///   `flutter run --dart-define-from-file=config/dart_defines.json`
/// `{lang}` se cambia por el idioma (es, en).
/// Vacía = la tarjeta sale sin resumen; el resto de la app funciona igual.
abstract final class WikipediaConfig {
  static const baseUrl = String.fromEnvironment('WIKIPEDIA_BASE_URL');

  static bool get isEnabled => baseUrl.isNotEmpty;

  /// Tiempo máximo de espera de cada petición.
  static const timeout = Duration(seconds: 6);

  /// Espera antes del único reintento.
  static const retryDelay = Duration(seconds: 1);
}
