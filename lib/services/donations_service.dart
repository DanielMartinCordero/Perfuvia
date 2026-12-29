import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'api_client.dart';

/// Donaciones con Stripe Checkout (modo prueba).
///
/// - Crear el pago va por la API (POST /donations): el servidor fija el
///   importe, crea la sesión de Stripe y guarda el pedido.
/// - Que se ha pagado solo lo sabe el servidor (webhook de Stripe), que pone
///   supporter: true en el perfil. La app solo lo escucha.
class DonationsService {
  DonationsService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;

  /// Importes que se ofrecen. El servidor solo acepta estos mismos.
  static const List<int> amountsEur = [2, 5, 10];

  /// Pide al servidor la página de pago de Stripe para [amountEur] euros.
  /// Lanza ApiException con un mensaje para el usuario si algo falla.
  Future<Uri> createCheckout(int amountEur) async {
    final json = await _api.post('/donations', {'amountEur': amountEur});
    final Object? url = json['url'];
    if (url is! String || url.isEmpty) {
      throw const ApiException('No se pudo iniciar el pago.');
    }
    return Uri.parse(url);
  }

  /// ¿Es mecenas? En tiempo real: al volver de pagar, la insignia aparece
  /// sola en cuanto el webhook actualiza el perfil.
  Stream<bool> watchIsSupporter() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return Stream.value(false);
    return FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .map((snapshot) => snapshot.data()?['supporter'] == true);
  }
}
