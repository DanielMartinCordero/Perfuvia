/// Dirección del servidor WebSocket (carpeta server/, desplegado en Cloud Run).
///
/// No va escrita en el código: llega al compilar desde
/// `config/dart_defines.json` (ver config/dart_defines.example.json).
/// Para el servidor en local, pon `ws://localhost:8080/ws` en LIVE_WS_URL.
/// Vacía = sin directo: la app no se conecta y todo funciona igual, solo que
/// sin "N personas viendo" ni avisos al momento.
abstract final class LiveConfig {
  static const wsUrl = String.fromEnvironment('LIVE_WS_URL');

  static bool get isEnabled => wsUrl.isNotEmpty;
}
