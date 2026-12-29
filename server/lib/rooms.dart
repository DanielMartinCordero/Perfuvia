/// Salas en memoria: una por perfume, con las conexiones que lo están viendo.
///
/// Es genérica (T es la conexión) para poder probarla sin sockets de verdad:
/// en el servidor T es un WebSocketChannel y en los tests un String.
///
/// Cada conexión está como mucho en una sala: al entrar en otra, sale de la
/// anterior. Todo vive en la memoria de este proceso; por eso el servidor se
/// despliega con una sola instancia (ver README).
class Rooms<T> {
  // perfumeId -> conexiones que lo están viendo
  final Map<String, Set<T>> _members = {};
  // conexión -> su sala, para saber de dónde sacarla
  final Map<T, String> _roomOf = {};

  /// Mete [conn] en la sala [perfumeId]. Devuelve las salas cuyo número ha
  /// cambiado (la nueva y, si estaba en otra, la anterior), para avisarlas.
  List<String> join(T conn, String perfumeId) {
    final String? previous = _roomOf[conn];
    if (previous == perfumeId) return const [];

    final List<String> changed = [perfumeId];
    if (previous != null) {
      _remove(conn, previous);
      changed.add(previous);
    }
    _members.putIfAbsent(perfumeId, () => <T>{}).add(conn);
    _roomOf[conn] = perfumeId;
    return changed;
  }

  /// Saca [conn] de su sala. Devuelve la sala que deja, o null si no estaba
  /// en ninguna.
  String? leave(T conn) {
    final String? room = _roomOf.remove(conn);
    if (room != null) _remove(conn, room);
    return room;
  }

  /// Conexiones de una sala (vacío si no existe).
  Iterable<T> membersOf(String perfumeId) => _members[perfumeId] ?? const [];

  /// Cuántas conexiones hay en una sala.
  int count(String perfumeId) => _members[perfumeId]?.length ?? 0;

  /// Número de salas con alguien dentro.
  int get roomCount => _members.length;

  /// {perfumeId: nº de conexiones} de todas las salas.
  Map<String, int> get counts =>
      _members.map((room, conns) => MapEntry(room, conns.length));

  void _remove(T conn, String room) {
    final Set<T>? conns = _members[room];
    if (conns == null) return;
    conns.remove(conn);
    // Una sala vacía se borra: si no, la memoria crecería con cada perfume
    if (conns.isEmpty) _members.remove(room);
  }
}
