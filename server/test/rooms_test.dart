import 'package:perfuvia_ws/rooms.dart';
import 'package:test/test.dart';

void main() {
  late Rooms<String> rooms;

  setUp(() => rooms = Rooms<String>());

  test('join añade a la sala y cuenta', () {
    expect(rooms.join('a', 'p1'), ['p1']);
    rooms.join('b', 'p1');
    expect(rooms.count('p1'), 2);
    expect(rooms.membersOf('p1'), containsAll(['a', 'b']));
  });

  test('una conexión solo está en una sala', () {
    rooms.join('a', 'p1');
    // Cambian las dos salas: la nueva y la que deja
    expect(rooms.join('a', 'p2'), ['p2', 'p1']);
    expect(rooms.count('p1'), 0);
    expect(rooms.count('p2'), 1);
  });

  test('volver a entrar en la misma sala no cambia nada', () {
    rooms.join('a', 'p1');
    expect(rooms.join('a', 'p1'), isEmpty);
    expect(rooms.count('p1'), 1);
  });

  test('leave saca de la sala y borra las salas vacías', () {
    rooms.join('a', 'p1');
    expect(rooms.leave('a'), 'p1');
    expect(rooms.leave('a'), isNull);
    expect(rooms.roomCount, 0);
    expect(rooms.counts, isEmpty);
  });

  test('counts da el número de cada sala', () {
    rooms.join('a', 'p1');
    rooms.join('b', 'p1');
    rooms.join('c', 'p2');
    expect(rooms.counts, {'p1': 2, 'p2': 1});
  });
}
