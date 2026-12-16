import 'dart:convert';

/// Mensajes JSON entre la app y el servidor.
///
/// Del cliente al servidor:
///   {"type":"join","perfumeId":"X"}   entra en la sala del perfume X
///   {"type":"leave"}                  sale de su sala
///   {"type":"ping"}                   mantiene viva la conexión
///
/// Del servidor al cliente:
///   {"type":"viewers","perfumeId":"X","count":N}
///   {"type":"price_drop","perfumeId":"X","price":49.95,"storeName":"Druni"}
///   {"type":"pong"}

/// Tamaño máximo de un mensaje del cliente. Los que de verdad se usan no
/// llegan a 150 caracteres: lo que pase de aquí se descarta sin leerlo.
const int maxClientMessageLength = 512;

// IDs de Firestore: letras, números, guion y guion bajo, hasta 100.
final RegExp _perfumeIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,100}$');

bool isValidPerfumeId(Object? value) =>
    value is String && _perfumeIdPattern.hasMatch(value);

/// Un mensaje del cliente ya validado.
class ClientMessage {
  final String type; // join, leave o ping
  final String? perfumeId; // solo en join

  const ClientMessage(this.type, [this.perfumeId]);
}

/// Lee un mensaje del cliente. Devuelve null si no es válido o si el tipo no
/// se conoce: el servidor simplemente lo ignora.
ClientMessage? parseClientMessage(Object? raw) {
  if (raw is! String || raw.length > maxClientMessageLength) return null;

  final Object? data;
  try {
    data = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (data is! Map<String, dynamic>) return null;

  switch (data['type']) {
    case 'join':
      final Object? id = data['perfumeId'];
      return isValidPerfumeId(id) ? ClientMessage('join', id as String) : null;
    case 'leave':
      return const ClientMessage('leave');
    case 'ping':
      return const ClientMessage('ping');
    default:
      return null;
  }
}

String viewersMessage(String perfumeId, int count) =>
    jsonEncode({'type': 'viewers', 'perfumeId': perfumeId, 'count': count});

String pongMessage() => jsonEncode({'type': 'pong'});
