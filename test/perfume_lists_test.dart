import 'package:flutter_test/flutter_test.dart';
import 'package:perfuvia/models/perfume.dart';
import 'package:perfuvia/models/retail_offer.dart';
import 'package:perfuvia/utils/perfume_lists.dart';

Perfume _perfume(String name, {String imageUrl = 'x.jpg', List<RetailOffer> prices = const []}) {
  return Perfume(
    id: name,
    brand: 'Marca',
    name: name,
    nominalMl: 100,
    concentration: null,
    imageUrl: imageUrl,
    genre: 'unisex',
    season: const [],
    notes: const {},
    prices: prices,
  );
}

RetailOffer _offer(double price, {bool inStock = true}) =>
    RetailOffer(storeName: 'Tienda', price: price, productUrl: '', inStock: inStock);

void main() {
  test('compareBy ordena por la clave que se le pasa', () {
    final list = [_perfume('b'), _perfume('C'), _perfume('a')];
    list.sort(compareBy((p) => p.name.toLowerCase()));
    expect(list.map((p) => p.name), ['a', 'b', 'C']);
  });

  test('prepareBrandRow quita los que no tienen foto y ordena por nombre', () {
    final row = prepareBrandRow([
      _perfume('Zeta'),
      _perfume('Sin foto', imageUrl: ''),
      _perfume('alfa'),
    ]);
    expect(row.map((p) => p.name), ['alfa', 'Zeta']);
  });

  test('lowestPrice da el precio más bajo en stock, o null', () {
    final perfumes = [
      _perfume('a', prices: [_offer(80), _offer(60)]),
      _perfume('b', prices: [_offer(45, inStock: false), _offer(70)]),
      _perfume('c'),
    ];
    expect(lowestPrice(perfumes), 60);
    expect(lowestPrice([_perfume('c')]), isNull);
    expect(lowestPrice([]), isNull);
  });
}
