/// Marca del día: documento highlights/today, que escribe cada mañana la
/// función programada brandOfDay (functions/brand_of_day.py).
class BrandHighlight {
  final String brand;

  /// Día en que se eligió, "YYYY-MM-DD" (hora de Madrid).
  final String date;

  /// Perfumes de la marca en el catálogo cuando se eligió.
  final int perfumeCount;

  const BrandHighlight({
    required this.brand,
    required this.date,
    required this.perfumeCount,
  });

  /// null si el documento no tiene marca (no se enseña la tarjeta).
  static BrandHighlight? fromFirestore(Map<String, dynamic>? data) {
    final brand = data?['brand'];
    if (brand is! String || brand.isEmpty) return null;
    return BrandHighlight(
      brand: brand,
      date: data?['date'] as String? ?? '',
      perfumeCount: (data?['perfumeCount'] as num?)?.toInt() ?? 0,
    );
  }
}
