import '../utils/note_labels.dart';
import '../utils/search_normalizer.dart';
import 'perfume.dart';

/// Resumen de un perfume dentro del índice catalog/searchIndex.
/// Solo lleva lo que necesitan la tarjeta del catálogo y el buscador;
/// el perfume completo se lee de perfumes/{id} al abrir el detalle.
class CatalogEntry {
  final String id;
  final String brand;
  final String name;
  final String imageUrl;
  final String genre;
  final List<String> notes; // en inglés, como en Firestore

  // Las notas en español, para pintarlas en la tarjeta
  List<String> get noteLabels => notes.map(noteLabel).toList();

  // Precio más bajo en stock (bestOffer). Solo lo traen las entradas de las
  // páginas del catálogo, que salen de perfumes/{id} completos; el índice
  // de búsqueda no lo trae, así que ahí es null.
  final double? fromPrice;

  // Texto ya preparado para buscar. Se calcula una sola vez al crear la
  // entrada, no en cada pulsación del teclado.
  final String searchName; // "le male"
  final String searchTitle; // "jean paul gaultier le male"
  final List<String> searchWords; // ["jean", "paul", "gaultier", "le", "male"]
  final Set<String> searchNoteWords; // {"lavender", "mint", "tonka", "bean", ...}

  const CatalogEntry._({
    required this.id,
    required this.brand,
    required this.name,
    required this.imageUrl,
    required this.genre,
    required this.notes,
    this.fromPrice,
    required this.searchName,
    required this.searchTitle,
    required this.searchWords,
    required this.searchNoteWords,
  });

  // La lista paginada lee perfumes/{id} completos. Los pasamos a entrada
  // del índice para pintarlos con la misma tarjeta que la búsqueda
  factory CatalogEntry.fromPerfume(Perfume perfume) {
    return CatalogEntry._fromMap({
      'id': perfume.id,
      'brand': perfume.brand,
      'name': perfume.name,
      'imageUrl': perfume.imageUrl,
      'genre': perfume.genre,
      'notes': [...perfume.notes.values.expand((notes) => notes)],
    }, fromPrice: perfume.bestOffer?.price);
  }

  // Item del índice de búsqueda: sin precio
  factory CatalogEntry.fromMap(Map<String, dynamic> map) =>
      CatalogEntry._fromMap(map);

  factory CatalogEntry._fromMap(Map<String, dynamic> map, {double? fromPrice}) {
    final String brand = map['brand'] as String? ?? '';
    final String name = map['name'] as String? ?? '';
    final List<String> notes = map['notes'] is List
        ? (map['notes'] as List).whereType<String>().toList()
        : const [];
    final String searchTitle = normalizeForSearch('$brand $name');

    return CatalogEntry._(
      id: map['id'] as String? ?? '',
      brand: brand,
      name: name,
      imageUrl: map['imageUrl'] as String? ?? '',
      genre: map['genre'] as String? ?? '',
      notes: notes,
      fromPrice: fromPrice,
      searchName: normalizeForSearch(name),
      searchTitle: searchTitle,
      searchWords: searchTitle.split(' '),
      // En inglés y en español: "vainilla" también encuentra "vanilla"
      searchNoteWords: normalizeForSearch(
        [...notes, ...notes.map(noteLabel)].join(' '),
      )
          .split(' ')
          .where((word) => word.isNotEmpty)
          .toSet(),
    );
  }
}
