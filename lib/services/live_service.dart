import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/live_config.dart';

/// Conexión en directo con el servidor WebSocket (server/).
///
/// Una sola conexión para toda la app, y solo mientras hay un detalle de
/// perfume abierto: al entrar se une a la sala de ese perfume ("join") y al
/// salir la deja ("leave") y cierra la conexión.
///
/// - En segundo plano (app minimizada) la cierra para no gastar batería; al
///   volver reconecta y vuelve a la sala.
/// - Si se cae, reconecta esperando 1, 2, 4, 8... hasta 30 segundos.
/// - Cada 25 s manda un "ping" para que nadie la cierre por inactividad.
class LiveService with WidgetsBindingObserver {
  LiveService._();
  static final LiveService instance = LiveService._();

  static const Duration _pingEvery = Duration(seconds: 25);
  static const Duration _maxRetryDelay = Duration(seconds: 30);

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _channelSub;
  Timer? _pingTimer;
  Timer? _retryTimer;
  int _attempt = 0; // reintentos seguidos, para la espera exponencial

  String? _perfumeId; // sala actual (el detalle abierto)
  bool _paused = false; // app en segundo plano
  bool _observing = false;

  // Todos los mensajes del servidor; cada detalle filtra los de su perfume
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Eventos en directo de un perfume: {type: viewers, count} o
  /// {type: price_drop, price, storeName}. Escuchar une a la sala; dejar de
  /// escuchar la abandona. Sin servidor configurado, no emite nada.
  Stream<Map<String, dynamic>> watchPerfume(String perfumeId) {
    if (!LiveConfig.isEnabled) return const Stream.empty();

    late final StreamController<Map<String, dynamic>> controller;
    StreamSubscription<Map<String, dynamic>>? sub;

    controller = StreamController<Map<String, dynamic>>(
      onListen: () {
        sub = _events.stream
            .where((event) => event['perfumeId'] == perfumeId)
            .listen(controller.add);
        _enter(perfumeId);
      },
      onCancel: () async {
        await sub?.cancel();
        _exit(perfumeId);
      },
    );
    return controller.stream;
  }

  void _enter(String perfumeId) {
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _perfumeId = perfumeId;
    if (_channel == null) {
      _connect();
    } else {
      _send({'type': 'join', 'perfumeId': perfumeId});
    }
  }

  void _exit(String perfumeId) {
    // Si ya se abrió otro perfume, la sala es otra: no se toca
    if (_perfumeId != perfumeId) return;
    _perfumeId = null;
    _send({'type': 'leave'});
    _disconnect(); // no queda nadie escuchando
  }

  bool get _shouldBeConnected => _perfumeId != null && !_paused;

  Future<void> _connect() async {
    if (!_shouldBeConnected || _channel != null) return;
    _retryTimer?.cancel();

    final channel = WebSocketChannel.connect(Uri.parse(LiveConfig.wsUrl));
    _channel = channel;
    _channelSub = channel.stream.listen(
      _onMessage,
      onDone: () => _onClosed(channel),
      onError: (Object _) => _onClosed(channel),
      cancelOnError: true,
    );

    try {
      await channel.ready;
    } catch (e) {
      debugPrint('LiveService: no se pudo conectar ($e)');
      return; // onError/onDone programan el reintento
    }
    if (_channel != channel) return; // se cerró mientras conectaba

    _attempt = 0;
    final String? room = _perfumeId;
    if (room != null) _send({'type': 'join', 'perfumeId': room});
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(_pingEvery, (_) => _send({'type': 'ping'}));
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final Object? data = jsonDecode(raw);
      if (data is Map<String, dynamic> && data['perfumeId'] is String) {
        _events.add(data);
      }
    } on FormatException {
      // Mensaje raro: se ignora
    }
  }

  void _onClosed(WebSocketChannel channel) {
    if (_channel != channel) return; // ya se había cerrado a propósito
    _clearChannel();
    if (!_shouldBeConnected) return;

    // Espera exponencial: 1, 2, 4, 8, 16, 30, 30... segundos
    final int seconds = min(_maxRetryDelay.inSeconds, 1 << _attempt);
    _attempt = min(_attempt + 1, 5);
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: seconds), _connect);
  }

  void _disconnect() {
    _retryTimer?.cancel();
    final channel = _channel;
    _clearChannel();
    channel?.sink.close();
  }

  void _clearChannel() {
    _pingTimer?.cancel();
    _channelSub?.cancel();
    _channelSub = null;
    _channel = null;
  }

  void _send(Map<String, Object?> message) {
    _channel?.sink.add(jsonEncode(message));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _paused = true;
      _disconnect();
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      _attempt = 0;
      _connect(); // vuelve a la sala del detalle que siga abierto
    }
  }
}
