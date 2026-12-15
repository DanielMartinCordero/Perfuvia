import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/brand_highlight.dart';
import '../models/perfume.dart';

/// Destacados del catálogo: la marca del día y sus perfumes.
class HighlightsService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Perfumes de la marca que se piden para la fila de la tarjeta, máximo 12.
  static const int brandRowLimit = 12;

  /// La marca del día, o null si aún no hay (la función no se ha ejecutado
  /// nunca). Un get() y no un stream: cambia una vez al día, así que basta
  /// con leerla al abrir el catálogo (1 lectura).
  Future<BrandHighlight?> getBrandOfDay() async {
    final snapshot = await _db.collection('highlights').doc('today').get();
    return BrandHighlight.fromFirestore(snapshot.data());
  }

  /// Hasta [brandRowLimit] perfumes de la marca.
  ///
  /// Solo un filtro de igualdad, sin orderBy: Firestore lo resuelve con el
  /// índice simple que crea solo, sin índice compuesto. El orden se pone
  /// después en la app. limit es obligatorio: las reglas no dejan listar
  /// perfumes sin él (smallList(50)).
  Future<List<Perfume>> getPerfumesOfBrand(String brand) async {
    final snapshot = await _db
        .collection('perfumes')
        .where('brand', isEqualTo: brand)
        .limit(brandRowLimit) //Máximo recibe 12
        .withConverter<Perfume>(
          fromFirestore: Perfume.fromFirestore,
          toFirestore: (Perfume perfume, _) => perfume.toFirestore(),
        )
        .get();
    return snapshot.docs.map((doc) => doc.data()).toList();
  }
}
