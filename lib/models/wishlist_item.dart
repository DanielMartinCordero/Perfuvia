import 'package:cloud_firestore/cloud_firestore.dart';

import 'perfume.dart';

/// Un perfume de la lista de deseos: users/{uid}/wishlist/{perfumeId}.
///
/// El ID del documento es el ID del perfume: así un mismo perfume no puede
/// estar dos veces en la lista y saber si está es leer un solo documento.
class WishlistItem {
  final String perfumeId;

  // Copiados del perfume al añadirlo: la lista se pinta sin leer cada
  // perfume del catálogo (una lectura por fila sería más lenta y más cara)
  final String name;
  final String brand;
  final String imageUrl;

  // Precio por debajo del cual el usuario quiere que le avisemos.
  // null = sin aviso, solo lo guarda en la lista.
  final double? targetPrice;

  final DateTime addedAt;

  // Último precio del que ya se avisó. Solo lo escribe el servidor (la
  // Cloud Function de bajadas de precio) para no repetir el mismo aviso.
  // La app solo lo lee: toFirestore() no lo incluye nunca.
  final double? lastNotifiedPrice;

  const WishlistItem({
    required this.perfumeId,
    required this.name,
    required this.brand,
    required this.imageUrl,
    this.targetPrice,
    required this.addedAt,
    this.lastNotifiedPrice,
  });

  // Crea la entrada a partir del perfume que se está viendo en el detalle
  factory WishlistItem.fromPerfume(Perfume perfume, {double? targetPrice}) {
    return WishlistItem(
      perfumeId: perfume.id,
      name: perfume.name,
      brand: perfume.brand,
      imageUrl: perfume.imageUrl,
      targetPrice: targetPrice,
      addedAt: DateTime.now(), // Solo para la app: en Firestore va la hora del servidor
    );
  }

  factory WishlistItem.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
    SnapshotOptions? options,
  ) {
    final data = snapshot.data();
    if (data == null) {
      throw Exception('El documento WishlistItem no contiene datos.');
    }

    return WishlistItem(
      perfumeId: snapshot.id,
      name: data['name'] as String? ?? 'Perfume sin nombre',
      brand: data['brand'] as String? ?? 'Marca desconocida',
      imageUrl: data['imageUrl'] as String? ?? '',
      // num -> double: Firestore puede devolver 50 (int) o 49.9 (double)
      targetPrice: (data['targetPrice'] as num?)?.toDouble(),
      // Justo después de añadirlo, la hora del servidor aún no ha llegado y
      // viene null: usamos la hora local hasta que llegue
      addedAt: (data['addedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      lastNotifiedPrice: (data['lastNotifiedPrice'] as num?)?.toDouble(),
    );
  }

  // Solo se usa al crear el documento. Las reglas comprueban que no lleve
  // más campos que estos y que addedAt sea la hora del servidor.
  Map<String, dynamic> toFirestore() {
    return {
      'perfumeId': perfumeId,
      'name': name,
      'brand': brand,
      'imageUrl': imageUrl,
      'targetPrice': targetPrice,
      // La hora la pone el servidor: el móvil puede tener la hora mal
      'addedAt': FieldValue.serverTimestamp(),
    };
  }
}
