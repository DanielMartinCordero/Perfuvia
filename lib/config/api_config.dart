/// Dirección de la API HTTP de Perfuvia (Cloud Function `api`).
///
/// Es pública (como la de cualquier web), así que puede ir en el código: la
/// API se protege con el token de sesión y App Check, no ocultando la URL.
/// Para probar contra otra (p. ej. el emulador) se puede cambiar al ejecutar:
///   `flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:5001/parfumdex/europe-southwest1/api`
abstract final class ApiConfig {
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://europe-southwest1-parfumdex.cloudfunctions.net/api',
  );

  /// Tiempo máximo de espera de cada petición.
  static const timeout = Duration(seconds: 8);
}
