import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/perfume.dart';
import '../models/wishlist_item.dart';
import '../utils/validators.dart';

/// Lista de deseos del usuario: users/{uid}/wishlist/{perfumeId}.
/// Las pantallas solo hablan con este servicio, nunca con Firestore.
class WishlistService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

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
}
