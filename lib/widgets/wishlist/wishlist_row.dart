
import 'package:flutter/material.dart';

import '../../models/wishlist_item.dart';
import '../../theme/theme_context.dart';
import '../../utils/price_format.dart';

/// Una fila de la lista: foto, nombre, marca, precio actual y aviso.
/// Se puede quitar deslizando o con el botón de la papelera.
class WishlistRow extends StatelessWidget {
  final WishlistItem item;
  final double? bestPrice; // null si no hay ofertas o aún no se ha leído
  final VoidCallback onTap;
  final VoidCallback onEditTarget;
  final VoidCallback onRemove;

  const WishlistRow({
    super.key,
    required this.item,
    required this.bestPrice,
    required this.onTap,
    required this.onEditTarget,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    //Dismisible para poder deslizar un elemento y eliminarlo
    return Dismissible(
      key: ValueKey('dismiss-${item.perfumeId}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
      ),
      // Tarjeta plana, sin sombra, con un borde fino como el resumen
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: colors.surfaceContainerLowest,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildPhoto(),
                const SizedBox(width: 12),
                Expanded(child: _buildInfo(context)),
                IconButton(
                  tooltip: 'Quitar de la lista',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoto() {
    return Container(
      width: 72,
      height: 72,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        // Fondo blanco también en oscuro: las fotos de los frascos lo traen
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Image.network(
        item.imageUrl,
        fit: BoxFit.contain,
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        errorBuilder: (_, _, _) => Icon(
          Icons.image_not_supported_outlined,
          color: Colors.grey.shade400,
        ),
      ),
    );
  }

  Widget _buildInfo(BuildContext context) {
    final colors = context.colors;
    final double? target = item.targetPrice;
    // ¿El precio actual ya está por debajo del objetivo?
    final bool reached =
        target != null && bestPrice != null && bestPrice! <= target;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.brand.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            letterSpacing: 1.1,
          ),
        ),
        Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.text.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        if (bestPrice != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: colors.tertiaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'desde ${formatPrice(bestPrice!)}',
              style: TextStyle(
                color: colors.onTertiaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const SizedBox(height: 4),
        // Precio objetivo: se toca para cambiarlo o quitarlo
        TextButton.icon(
          onPressed: onEditTarget,
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            foregroundColor: colors.tertiary,
          ),
          icon: Icon(
            target == null
                ? Icons.notifications_none
                : Icons.notifications_active,
            size: 18,
          ),
          label: Text(
            target == null
                ? 'Avísame si baja de precio'
                : 'Avísame por debajo de ${formatPrice(target)}',
          ),
        ),
        if (reached)
          Text(
            '¡Por debajo de tu precio!',
            style: TextStyle(
              color: context.brand.success,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}
