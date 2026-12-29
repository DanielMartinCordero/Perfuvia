import 'package:perfuvia_ws/protocol.dart';
import 'package:test/test.dart';

void main() {
  test('join válido', () {
    final msg = parseClientMessage('{"type":"join","perfumeId":"4HK2t_a-9"}');
    expect(msg?.type, 'join');
    expect(msg?.perfumeId, '4HK2t_a-9');
  });

  test('leave y ping', () {
    expect(parseClientMessage('{"type":"leave"}')?.type, 'leave');
    expect(parseClientMessage('{"type":"ping"}')?.type, 'ping');
  });

  test('descarta lo que no es válido', () {
    expect(parseClientMessage('no es json'), isNull);
    expect(parseClientMessage('[1,2]'), isNull);
    expect(parseClientMessage('{"type":"hack"}'), isNull);
    expect(parseClientMessage('{"type":"join"}'), isNull);
    expect(parseClientMessage('{"type":"join","perfumeId":"../users"}'), isNull);
    expect(parseClientMessage('{"type":"join","perfumeId":""}'), isNull);
    expect(parseClientMessage(List.filled(600, 'a').join()), isNull);
    expect(parseClientMessage([1, 2, 3]), isNull); // binario
  });

  test('isValidPerfumeId', () {
    expect(isValidPerfumeId('4573'), isTrue);
    expect(isValidPerfumeId('a' * 100), isTrue);
    expect(isValidPerfumeId('a' * 101), isFalse);
    expect(isValidPerfumeId('a b'), isFalse);
    expect(isValidPerfumeId(42), isFalse);
  });
}
