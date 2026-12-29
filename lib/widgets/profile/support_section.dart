import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_client.dart';
import '../../services/donations_service.dart';
import '../../utils/app_snackbar.dart';

/// "Apoya a Perfuvia": tres botones (2, 5 y 10 €) que abren el pago de
/// Stripe (en Android, dentro de la app). Es modo prueba: no se cobra dinero real.
class SupportSection extends StatefulWidget {
  const SupportSection({super.key});

  @override
  State<SupportSection> createState() => _SupportSectionState();
}

class _SupportSectionState extends State<SupportSection> {
  final DonationsService _donations = DonationsService();
  int? _loadingAmount; // importe que se está preparando (spinner en su botón)

  Future<void> _donate(int amountEur) async {
    setState(() => _loadingAmount = amountEur);
    // El messenger se coge antes del await: el context podría dejar de valer
    final messenger = ScaffoldMessenger.of(context);
    try {
      final Uri url = await _donations.createCheckout(amountEur);
      // La página de pago es de Stripe, no de la app.
      // Android: pestaña dentro de la app (Custom Tab); al pagar se cierra con
      // la X y se vuelve al perfil, donde la insignia aparece sola.
      // Web: pestaña nueva; Stripe vuelve a perfuvia.com con la sesión iniciada.
      final bool opened = await launchUrl(
        url,
        mode: kIsWeb ? LaunchMode.externalApplication : LaunchMode.inAppBrowserView,
      );
      if (!opened) AppSnackBar.errorOn(messenger, 'No se pudo abrir la página de pago.');
    } on ApiException catch (e) {
      AppSnackBar.errorOn(messenger, e.message);
    } finally {
      if (mounted) setState(() => _loadingAmount = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Apoya a Perfuvia', style: textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Con tu donación recibes la insignia de Mecenas. '
              'Pago de prueba con Stripe: no se cobra nada.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final int amount in DonationsService.amountsEur) ...[
                  if (amount != DonationsService.amountsEur.first) const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonal(
                      // Mientras se prepara un pago, los tres botones se desactivan
                      onPressed: _loadingAmount == null ? () => _donate(amount) : null,
                      child: _loadingAmount == amount
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text('$amount €'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
