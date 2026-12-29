import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:perfuvia_ws/protocol.dart';
import 'package:perfuvia_ws/rooms.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Servidor WebSocket de Perfuvia: avisos en directo por perfume.
///
///   GET  /health   estado: {status, connections, rooms}
///   GET  /ws       WebSocket (ver lib/protocol.dart)
///   POST /publish  la Cloud Function de bajadas de precio manda aquí el
///                  evento y se reenvía a la sala de ese perfume
///
/// Los que escuchan por /ws no se identifican: solo reciben datos públicos
/// (precios y cuántas personas miran un perfume), igual que cualquiera puede
/// leer el catálogo o las valoraciones. Publicar sí exige un secreto
/// (cabecera X-Publish-Secret), para que nadie pueda inventarse avisos.

// Límite de conexiones a la vez: protege la memoria de la única instancia.
const int maxConnections = 500;
// Tamaño máximo del cuerpo de /publish.
const int maxPublishBody = 2048;

final Rooms<WebSocketChannel> rooms = Rooms<WebSocketChannel>();
int connections = 0;

Future<void> main() async {
  // Cloud Run indica el puerto en PORT; en local, 8080.
  final int port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;

  final router = Router()
    ..get('/health', _health)
    ..get('/ws', webSocketHandler(_onConnection))
    ..post('/publish', _publish);

  final handler = const Pipeline().addMiddleware(logRequests()).addHandler(router.call);
  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  print('Perfuvia WS escuchando en el puerto ${server.port}');
}

Response _json(int status, Map<String, Object?> body) => Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json'},
    );

Response _health(Request request) => _json(200, {
      'status': 'ok',
      'connections': connections,
      'rooms': rooms.roomCount,
    });

void _onConnection(WebSocketChannel socket, String? protocol) {
  if (connections >= maxConnections) {
    // 1013 = "inténtalo más tarde": la app reconectará sola con espera
    socket.sink.close(1013, 'Servidor lleno');
    return;
  }
  connections++;

  socket.stream.listen(
    (raw) {
      final ClientMessage? message = parseClientMessage(raw);
      if (message == null) return; // mensaje raro: se ignora

      switch (message.type) {
        case 'join':
          for (final String room in rooms.join(socket, message.perfumeId!)) {
            _sendViewers(room);
          }
        case 'leave':
          final String? left = rooms.leave(socket);
          if (left != null) _sendViewers(left);
        case 'ping':
          socket.sink.add(pongMessage());
      }
    },
    // Al cerrarse (o fallar) la conexión, sale de su sala y se avisa al resto
    onDone: () => _disconnect(socket),
    onError: (Object _) => _disconnect(socket),
    cancelOnError: true,
  );
}

void _disconnect(WebSocketChannel socket) {
  connections--;
  final String? left = rooms.leave(socket);
  if (left != null) _sendViewers(left);
}

/// Cuenta a todos los de la sala cuántos son ahora.
void _sendViewers(String perfumeId) {
  _broadcast(perfumeId, viewersMessage(perfumeId, rooms.count(perfumeId)));
}

int _broadcast(String perfumeId, String message) {
  // toList(): copia, por si alguien entra o sale mientras se envía
  final members = rooms.membersOf(perfumeId).toList();
  for (final socket in members) {
    socket.sink.add(message);
  }
  return members.length;
}

/// POST /publish {perfumeId, event: {type, ...}} con X-Publish-Secret.
Future<Response> _publish(Request request) async {
  final String? secret = Platform.environment['PUBLISH_SECRET'];
  // Sin secreto configurado no se acepta nada (mejor cerrado que abierto)
  if (secret == null || secret.isEmpty) {
    return _json(503, {'error': 'publish desactivado'});
  }
  if (request.headers['x-publish-secret'] != secret) {
    return _json(403, {'error': 'secreto incorrecto'});
  }

  final String body = await request.readAsString();
  if (body.length > maxPublishBody) {
    return _json(413, {'error': 'cuerpo demasiado grande'});
  }

  final Object? data;
  try {
    data = jsonDecode(body);
  } on FormatException {
    return _json(400, {'error': 'JSON no válido'});
  }
  if (data is! Map<String, dynamic>) {
    return _json(400, {'error': 'se esperaba un objeto'});
  }

  final Object? perfumeId = data['perfumeId'];
  final Object? event = data['event'];
  if (!isValidPerfumeId(perfumeId) || event is! Map<String, dynamic> || event['type'] is! String) {
    return _json(400, {'error': 'se esperaba {perfumeId, event: {type, ...}}'});
  }

  // El perfumeId del evento es siempre el de la sala
  final message = jsonEncode({...event, 'perfumeId': perfumeId});
  final int delivered = _broadcast(perfumeId as String, message);
  return _json(200, {'delivered': delivered});
}
