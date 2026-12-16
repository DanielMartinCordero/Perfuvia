/// Dirección del servidor WebSocket (carpeta server/, desplegado en Cloud Run).
///
/// Vacía = sin directo: la app no se conecta y todo funciona igual, solo que
/// sin "N personas viendo" ni avisos al momento. Se pone al compilar:
///   `flutter run -d chrome --dart-define=LIVE_WS_URL=ws://localhost:8080/ws`
///   `flutter build web --dart-define=LIVE_WS_URL=wss://perfuvia-ws-xxxx.run.app/ws`
abstract final class LiveConfig {
  static const wsUrl = String.fromEnvironment('LIVE_WS_URL');

  static bool get isEnabled => wsUrl.isNotEmpty;
}
