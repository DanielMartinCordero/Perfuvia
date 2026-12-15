/// Valoración media de un perfume: ratings/{perfumeId} en Firestore, o la
/// respuesta de la API {perfumeId, average, count}.
class PerfumeRating {
  /// Votos mínimos para enseñar la media y el número. Con menos, la media de
  /// 2 o 3 votos no dice nada. Mismo valor que MIN_VOTES_TO_SHOW en
  /// functions/ratings.py.
  static const int minVotesToShow = 10;

  final String perfumeId;
  final double average;
  final int count;

  const PerfumeRating({
    required this.perfumeId,
    required this.average,
    required this.count,
  });

  /// ¿Hay votos suficientes para enseñar la media?
  bool get hasEnoughVotes => count >= minVotesToShow;

  /// Sin votos todavía (el documento aún no existe).
  const PerfumeRating.empty(this.perfumeId) : average = 0, count = 0;

  /// Respuesta JSON de la API: la media ya viene calculada. Con pocos votos
  /// la API manda average y count a null: quedan a 0 y hasEnoughVotes es false.
  factory PerfumeRating.fromJson(Map<String, dynamic> json) {
    return PerfumeRating(
      perfumeId: json['perfumeId'] as String? ?? '',
      // num -> double: 4 llega como int y 4.25 como double
      average: (json['average'] as num?)?.toDouble() ?? 0,
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }

  /// Documento de Firestore {count, sum}: la media se calcula aquí.
  factory PerfumeRating.fromFirestore(String perfumeId, Map<String, dynamic>? data) {
    final int count = (data?['count'] as num?)?.toInt() ?? 0;
    final num sum = (data?['sum'] as num?) ?? 0;
    return PerfumeRating(
      perfumeId: perfumeId,
      average: count > 0 ? sum / count : 0,
      count: count,
    );
  }
}
