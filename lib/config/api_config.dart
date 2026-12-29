/// Dirección de la API HTTP de Perfuvia (Cloud Function `api`).
///
/// No va escrita en el código: llega al compilar desde
/// `config/dart_defines.json` (ver config/dart_defines.example.json):
///   `flutter run --dart-define-from-file=config/dart_defines.json`
/// Para probar contra otra (p. ej. el emulador) basta con cambiar
/// API_BASE_URL en ese fichero.
/// Vacía = votar y donar muestran "Falta la dirección de la API"; el resto
/// de la app funciona igual (ver ApiClient).
abstract final class ApiConfig {
  static const baseUrl = String.fromEnvironment('API_BASE_URL');

  /// Tiempo máximo de espera de cada petición.
  static const timeout = Duration(seconds: 8);
}
