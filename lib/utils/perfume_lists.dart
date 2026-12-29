import '../models/perfume.dart';

/// Ayudas para preparar listas de perfumes (la fila de la marca del día).

/// Devuelve un comparador que ordena por la clave que devuelve [key].
///
/// Es un closure: la función que se devuelve "recuerda" el [key] que se le
/// pasó, aunque compareBy ya haya terminado. Así, con una sola función se
/// crean comparadores por nombre, por precio, etc.:
///   perfumes.sort(compareBy((p) => p.name.toLowerCase()));
Comparator<Perfume> compareBy(Comparable<Object> Function(Perfume p) key) {
  return (Perfume a, Perfume b) {
    final Comparable<Object> valueA = key(a);
    final Comparable<Object> valueB = key(b);
    return valueA.compareTo(valueB);
  };
}

/// Perfumes que se enseñan en la fila: solo los que tienen foto, por orden
/// alfabético. Firestore los da sin orden (la consulta no lleva orderBy
/// para no necesitar un índice compuesto), así que se ordenan aquí.
List<Perfume> prepareBrandRow(Iterable<Perfume> perfumes) {
  final List<Perfume> withImage = [];
  for (final Perfume p in perfumes) {
    if (p.imageUrl.isNotEmpty) {
      withImage.add(p);
    }
  }

  withImage.sort(compareBy((p) => p.name.toLowerCase()));
  return withImage;
}

/// El precio más barato en stock de todos los perfumes ("desde X €"), o
/// null si ninguno tiene ofertas.
double? lowestPrice(Iterable<Perfume> perfumes) {
  // fold recorre la lista llevando un acumulador: aquí, el más barato
  // visto hasta ahora (null mientras no haya ninguno con precio).
  return perfumes.fold<double?>(null, (double? lowest, Perfume p) {
    final double? price = p.bestOffer?.price;
    if (price == null) return lowest;
    if (lowest == null || price < lowest) return price;
    return lowest;
  });
}
