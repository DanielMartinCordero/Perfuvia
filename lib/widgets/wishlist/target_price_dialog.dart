import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/wishlist_item.dart';
import '../../services/wishlist_service.dart';
import '../../services/push_service.dart';
import '../../utils/app_snackbar.dart';
import '../../utils/validators.dart';

/// Diálogo para poner, cambiar o quitar el precio objetivo de un deseo
/// ("Avísame por debajo de X €"). Guarda él mismo con WishlistService y
/// avisa con un SnackBar; quien lo abre no tiene que hacer nada más.
class TargetPriceDialog extends StatefulWidget {
  final WishlistItem item;

  const TargetPriceDialog({super.key, required this.item});

  static Future<void> show(BuildContext context, WishlistItem item) {
    return showDialog<void>(
      context: context,
      builder: (_) => TargetPriceDialog(item: item),
    );
  }

  @override
  State<TargetPriceDialog> createState() => _TargetPriceDialogState();
}

class _TargetPriceDialogState extends State<TargetPriceDialog> {
  final WishlistService _wishlistService = WishlistService();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _priceController;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final double? current = widget.item.targetPrice;
    _priceController = TextEditingController(
      text: current == null ? '' : _formatNumber(current),
    );
  }

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  // 80.0 se muestra como "80" y 79.5 como "79,5"
  String _formatNumber(double value) {
    final String text = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
    return text.replaceAll('.', ',');
  }

  // Acepta "79,95" y "79.95". Devuelve null si el texto no es un número
  double? _parsePrice(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  String? _validate(String? text) {
    if (text == null || text.trim().isEmpty) {
      return 'Escribe un precio';
    }
    final double? price = _parsePrice(text);
    if (price == null) return 'Escribe un número, por ejemplo 79,95';
    return Validators.validateTargetPrice(price);
  }

  // Guarda el precio nuevo, o lo quita si targetPrice es null
  Future<void> _save(double? targetPrice) async {
    // Se guardan antes del await: después el diálogo ya puede estar cerrado
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    setState(() => _isSaving = true);
    try {
      await _wishlistService.setTargetPrice(
        widget.item.perfumeId,
        targetPrice,
      );
      navigator.pop();
      if(targetPrice != null) {
        PushService.instance.askPermission();
      }
      AppSnackBar.successOn(
        messenger,
        targetPrice == null
            ? 'Ya no te avisaremos del precio de ${widget.item.name}'
            : 'Te avisaremos si ${widget.item.name} baja de '
                  '${_formatNumber(targetPrice)} €',
      );
    } catch (e) {
      debugPrint('Error al guardar el precio objetivo: $e');
      if (mounted) setState(() => _isSaving = false);
      AppSnackBar.errorOn(messenger, 'No se pudo guardar el precio');
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    _save(_parsePrice(_priceController.text));
  }

  @override
  Widget build(BuildContext context) {
    final bool hasTarget = widget.item.targetPrice != null;

    return AlertDialog(
      title: const Text('Avísame si baja de precio'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Te avisaremos cuando ${widget.item.name} cueste menos que '
              'este precio en alguna tienda.',
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _priceController,
              autofocus: true,
              enabled: !_isSaving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              // Solo números y un separador decimal (coma o punto)
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Precio objetivo',
                suffixText: '€',
                border: OutlineInputBorder(),
              ),
              validator: _validate,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        // Solo si ya tenía precio: quitarlo (deja de avisar)
        if (hasTarget)
          TextButton(
            onPressed: _isSaving ? null : () => _save(null),
            child: const Text('Quitar aviso'),
          ),
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submit,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
