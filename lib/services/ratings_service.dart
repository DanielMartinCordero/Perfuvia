import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/perfume_rating.dart';
import 'api_client.dart';

/// Valoraciones de perfumes (1 a 5 estrellas).
///
/// - LEER se hace directamente en Firestore, escuchando el documento: las
///   reglas lo permiten, se actualiza solo cuando alguien vota y no cuesta
///   ninguna llamada a la Cloud Function.
/// - VOTAR va por la API (functions/api.py): las reglas no dejan escribir
///   desde la app, porque el voto y la media se tienen que actualizar juntos
///   en una transacción del servidor.
class RatingsService {
  RatingsService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _ratingRef(String perfumeId) =>
      _db.collection('ratings').doc(perfumeId);

  /// Media y nº de votos, en tiempo real.
  Stream<PerfumeRating> watchRating(String perfumeId) {
    return _ratingRef(perfumeId).snapshots().map(
          (snapshot) => PerfumeRating.fromFirestore(perfumeId, snapshot.data()),
        );
  }

  /// Mi voto (1..5) o null si no he votado. Solo para usuarios registrados:
  /// las reglas solo dejan leer el voto propio.
  Stream<int?> watchMyVote(String perfumeId) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return Stream.value(null);
    return _ratingRef(perfumeId)
        .collection('votes')
        .doc(user.uid)
        .snapshots()
        .map((snapshot) => (snapshot.data()?['stars'] as num?)?.toInt());
  }

  /// Vota (o cambia el voto). Devuelve la media nueva.
  Future<PerfumeRating> vote(String perfumeId, int stars) async {
    final json = await _api.post(_path(perfumeId), {'stars': stars});
    return PerfumeRating.fromJson(json);
  }

  /// Retira mi voto. Devuelve la media nueva.
  Future<PerfumeRating> removeVote(String perfumeId) async {
    final json = await _api.delete(_path(perfumeId));
    return PerfumeRating.fromJson(json);
  }

  // El ID va codificado por si tuviera caracteres raros.
  String _path(String perfumeId) =>
      '/perfumes/${Uri.encodeComponent(perfumeId)}/rating';
}
