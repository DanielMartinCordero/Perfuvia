/// Precio en formato español: "68 €" si es entero y "79,95 €" si no.
/// Lo usan la tarjeta del catálogo y la lista de deseos.
String formatPrice(double price) {
  final double rounded = (price * 100).roundToDouble() / 100;
  if (rounded == rounded.truncateToDouble()) {
    return '${rounded.toInt()} €';
  }
  return '${rounded.toStringAsFixed(2).replaceAll('.', ',')} €';
}
