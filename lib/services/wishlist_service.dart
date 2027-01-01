import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/perfume.dart';
import '../models/wishlist_item.dart';
import '../utils/validators.dart';
import 'perfumes_service.dart';

/// Lista de deseos del usuario: users/{uid}/wishlist/{perfumeId}.
/// Las pantallas solo hablan con este servicio, nunca con Firestore.
class WishlistService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final PerfumesService _perfumesService = PerfumesService();

  // Perfumes completos ya leídos (id -> perfume), para el precio actual de
  // cada deseo y para abrir el detalle sin volver a leerlo. Va aquí y no en
  // la pestaña porque es acceso a datos (una lectura en lote a Firestore)
  final Map<String, Perfume> _perfumes = {};
  // IDs ya pedidos, aunque no llegaran: así no se piden en cada cambio
  final Set<String> _requestedIds = {};

  // Máximo de perfumes que se leen de la lista. Las reglas rechazan los
  // listados sin limit o con más de 30 (smallList(30)). Además 30 es el
  // máximo de IDs que admite un whereIn, que usa la lista para leer los
  // precios de todos sus perfumes en una sola consulta.
  static const int maxItems = 30;

  // Referencia a la lista del usuario con sesión, igual que VaultService
  CollectionReference<WishlistItem> get _userWishlistRef {
    final user = FirebaseAuth.instance.currentUser;
    //Aunque no sea estrictamente necesario comprbar qu ees anónimo,
    // lo vuelvo a comprobar por si en un futuro se usa en otra pantalla
    if (user == null || user.isAnonymous) {
      throw Exception('Usuario no autenticado');
    }
    return _db
        .collection('users')
        .doc(user.uid)
        .collection('wishlist')
        .withConverter<WishlistItem>(
          fromFirestore: WishlistItem.fromFirestore,
          toFirestore: (WishlistItem item, _) => item.toFirestore(),
        );
  }

  // La lista en tiempo real, el último añadido primero. orderBy sobre un
  // solo campo: basta el índice simple que Firestore crea solo
  Stream<List<WishlistItem>> watchAll() {
    return _userWishlistRef
        .orderBy('addedAt', descending: true)
        .limit(maxItems)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
  }

  // ¿Está este perfume en la lista? Como el ID del documento es el del
  // perfume, basta con escuchar y ver el documento y no el contenido (sin consultas)
  Stream<bool> watchIsWished(String perfumeId) {
    return _userWishlistRef
        .doc(perfumeId)
        .snapshots()
        .map((snapshot) => snapshot.exists);
  }

  // Añade el perfume. doc(perfume.id).set(): el ID es el del perfume, así
  // nunca hay duplicados
  Future<void> add(Perfume perfume) {
    return _userWishlistRef
        .doc(perfume.id)
        .set(WishlistItem.fromPerfume(perfume));
  }

  // Vuelve a guardar un elemento recién quitado (botón "Deshacer").
  // Conserva su precio objetivo; la fecha pasa a ser la de ahora
  Future<void> restore(WishlistItem item) {
    return _userWishlistRef.doc(item.perfumeId).set(item);
  }

  Future<void> remove(String perfumeId) {
    return _userWishlistRef.doc(perfumeId).delete();
  }

  // Cambia el precio objetivo. null lo quita (deja de avisar).
  // update() solo toca este campo: lastNotifiedPrice no lo toca nunca
  Future<void> setTargetPrice(String perfumeId, double? targetPrice) {
    final String? error = Validators.validateTargetPrice(targetPrice);
    if (error != null) {
      throw Exception(error);
    }
    return _userWishlistRef.doc(perfumeId).update({'targetPrice': targetPrice});
  }

  // Devuelve los perfumes completos de los deseos de [items]. Solo pide a
  // Firestore los que aún no se han pedido, todos en una sola consulta.
  // Si la lectura falla, se olvidan para volver a intentarlo la próxima vez
  // y el error sube a quien llama.
  Future<Map<String, Perfume>> loadPerfumes(List<WishlistItem> items) async {
    final List<String> missing = [];
    for (final WishlistItem item in items) {
      if (!_requestedIds.contains(item.perfumeId)) {
        missing.add(item.perfumeId);
      }
    }
    if (missing.isEmpty) return Map.of(_perfumes);

    _requestedIds.addAll(missing);
    try {
      final Map<String, Perfume> found =
          await _perfumesService.getPerfumesBatch(missing);
      _perfumes.addAll(found);
    } catch (e) {
      _requestedIds.removeAll(missing);
      rethrow;
    }
    // Copia: quien llama no puede cambiar la caché del servicio
    return Map.of(_perfumes);
  }
}
