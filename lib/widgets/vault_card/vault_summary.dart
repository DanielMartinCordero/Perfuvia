import 'package:flutter/material.dart';

import '../../models/vault_item.dart';
import '../../theme/theme_context.dart';
import '../../utils/price_format.dart';

/// Resumen del armario: frascos, ml que quedan, dinero invertido y el frasco
/// que se acaba antes. Se calcula con la lista que ya ha cargado la
/// pantalla, sin ninguna lectura extra a Firestore.
/// En móvil ([compact]) solo se ven las tres primeras cifras.
class VaultSummary extends StatelessWidget {
  final List<VaultItem> items;
  final bool compact;

  const VaultSummary({
    super.key,
    required this.items,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colors;

    // 1. Sumamos los ml que quedan y lo que ha costado cada frasco
    double totalMl = 0;
    double totalSpent = 0;
    int perfumesAmount = 0;
    for (final VaultItem item in items) {
      // Si no sabemos lo que queda, contamos el frasco como lleno
      final double? remaining = item.remainingMl;
      final int? capacity = item.capacityMl;
      if (remaining != null) {
        totalMl = totalMl + remaining;
        perfumesAmount++;
      } else if (capacity != null) {
        totalMl = totalMl + capacity;
        perfumesAmount++;
      }

      final double? price = item.purchasePrice;
      if (price != null && price != 0) {
        totalSpent = totalSpent + price;
      }
    }
    // Debajo de los ml, en PC, de cuántos perfumes salen: puede haber
    // frascos sin cantidad guardada, así que no siempre coincide con "Frascos"
    String? remainingDetail;
    if (!compact) {
      remainingDetail = 'en $perfumesAmount perfumes';
      if (perfumesAmount == 1) {
        remainingDetail = 'en 1 perfume';
      }
    }

    // 2. Buscamos el frasco con menos porcentaje lleno (solo los que tienen
    // capacidad: sin ella no sabemos cuánto les queda)
    VaultItem? emptiest;
    for (final VaultItem item in items) {
      if (item.capacityMl == null) continue;
      if (emptiest == null || item.fillPercentage < emptiest.fillPercentage) {
        emptiest = item;
      }
    }

    String emptiestText = '—';
    if (emptiest != null) {
      final double ml = emptiest.remainingMl ?? emptiest.capacityMl!.toDouble();
      emptiestText = '${emptiest.name} · ${ml.toStringAsFixed(0)} ml';
    }

    // 3. Montamos las celdas, con una línea fina entre cada una
    final List<Widget> cells = [];
    cells.add(_buildCell(context, 'Frascos', '${items.length}'));
    // Si ningún frasco tiene cantidad, la celda "Quedan" no tiene sentido
    if (perfumesAmount > 0) {
      cells.add(
        _buildCell(
          context,
          'Quedan',
          '${totalMl.toStringAsFixed(0)} ml',
          detail: remainingDetail,
        ),
      );
    }
    cells.add(_buildCell(context, 'Invertido', formatPrice(totalSpent)));
    if (!compact) {
      cells.add(_buildCell(context, 'Se acaba antes', emptiestText, small: true));
    }

    final List<Widget> children = [];
    for (int i = 0; i < cells.length; i++) {
      if (i > 0) {
        children.add(VerticalDivider(width: 1, color: colors.outlineVariant));
      }
      children.add(Expanded(child: cells[i]));
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      // IntrinsicHeight: las líneas de separación ocupan todo el alto
      child: IntrinsicHeight(
        child: Row(children: children),
      ),
    );
  }

  // Una celda: etiqueta pequeña arriba y la cifra debajo
  Widget _buildCell(
    BuildContext context,
    String label,
    String value, {
    bool small = false,
    String? detail,
  }) {
    final ColorScheme colors = context.colors;

    final List<Widget> lines = [
      Text(
        label.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.text.labelSmall?.copyWith(
          color: colors.onSurfaceVariant,
          letterSpacing: 1.1,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.text.titleLarge?.copyWith(
          fontSize: small ? 15 : (compact ? 17 : 22),
          fontWeight: FontWeight.w700,
          color: colors.onSurface,
        ),
      ),
    ];
    // Línea extra en pequeño, por ejemplo "en 1 perfume"
    if (detail != null) {
      lines.add(
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 18,
        vertical: compact ? 10 : 14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: lines,
      ),
    );
  }
}
