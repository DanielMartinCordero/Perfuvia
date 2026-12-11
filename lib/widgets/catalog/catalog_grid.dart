import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/catalog_entry.dart';
import '../../theme/theme_context.dart';
import '../perfume_card.dart';

// En PC, 5 columnas si el contenido mide al menos 1100 px; si no, 4. Con
// más ancho no salen más perfumes por fila: las tarjetas se ensanchan
const double _fiveColumnsMinWidth = 1100;

// Hueco entre tarjetas, en horizontal y en vertical
const double _spacingDesktop = 24;
const double _spacingMobile = 14;

// Alto de las tarjetas = foto + datos. El texto es el protagonista: la
// foto es cuadrada en móvil y en PC mide el 55 % del ancho, hasta 220 px.
// Los datos tienen alto fijo: medido con PerfumeCard en el peor caso
// (nombre en 2 líneas, notas y precio) da 140 px en móvil y 167 en PC, más
// 1 de margen. Así no queda hueco ni overflow
const double _photoFactorDesktop = 0.55;
const double _maxPhotoHeightDesktop = 220;
const double _infoHeightMobile = 141;
const double _infoHeightDesktop = 168;

/// Cuadrícula de tarjetas del catálogo, como sliver (va dentro de un
/// CustomScrollView). En PC, 4 o 5 columnas según el ancho; en móvil, 2.
class CatalogGrid extends StatelessWidget {
  const CatalogGrid({
    super.key,
    required this.entries,
    required this.isDesktop,
    required this.sidePadding,
  });

  final List<CatalogEntry> entries;
  final bool isDesktop;

  /// Margen lateral. Va dentro del scroll (y no fuera) para que la rueda
  /// del ratón también haga scroll sobre los laterales
  final double sidePadding;

  @override
  Widget build(BuildContext context) {
    final double spacing = isDesktop ? _spacingDesktop : _spacingMobile;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: sidePadding),
      // SliverLayoutBuilder: da el ancho disponible (ya sin el margen) para
      // calcular el ancho de cada tarjeta y, con él, su alto
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final double width = constraints.crossAxisExtent;
          final int columns = !isDesktop
              ? 2
              : width >= _fiveColumnsMinWidth
              ? 5
              : 4;
          final double cardWidth = (width - spacing * (columns - 1)) / columns;
          final double photoHeight = isDesktop
              ? math.min(
                  cardWidth * _photoFactorDesktop,
                  _maxPhotoHeightDesktop,
                )
              : cardWidth;
          // Si el usuario agranda la letra del sistema, los datos crecen
          // con ella y la foto no pierde alto
          final double infoHeight = MediaQuery.textScalerOf(context)
              .scale(isDesktop ? _infoHeightDesktop : _infoHeightMobile);

          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisExtent: photoHeight + infoHeight,
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
            ),
            // Solo construye las tarjetas visibles, así que pasarle los 993
            // de una búsqueda no cuesta nada
            delegate: SliverChildBuilderDelegate(
              (context, index) => PerfumeCard(
                key: ValueKey(entries[index].id),
                entry: entries[index],
                large: isDesktop,
              ),
              childCount: entries.length,
            ),
          );
        },
      ),
    );
  }
}

/// Pie de la lista paginada, como sliver. Según el estado: cargando, error
/// con "Reintentar", botón "Cargar más" o aviso de que no quedan más.
class CatalogListFooter extends StatelessWidget {
  const CatalogListFooter({
    super.key,
    required this.isLoading,
    required this.failed,
    required this.hasMore,
    required this.onLoadMore,
  });

  final bool isLoading;
  final bool failed;
  final bool hasMore;

  /// Pide la página siguiente ("Cargar más" y "Reintentar")
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final TextStyle mutedStyle = TextStyle(color: context.brand.mutedOnAura);
    final Widget child;
    if (isLoading) {
      child = const CircularProgressIndicator();
    } else if (failed) {
      child = Column(
        children: [
          Text('No se pudieron cargar más perfumes.', style: mutedStyle),
          TextButton(onPressed: onLoadMore, child: const Text('Reintentar')),
        ],
      );
    } else if (hasMore) {
      child = OutlinedButton.icon(
        onPressed: onLoadMore,
        icon: const Icon(Icons.expand_more),
        label: const Text('Cargar más'),
      );
    } else {
      child = Text('Has llegado al final del catálogo.', style: mutedStyle);
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
        child: Center(child: child),
      ),
    );
  }
}

/// Estado sin cuadrícula (cargando, vacío o error), como sliver.
/// - [loading]: solo el indicador de carga.
/// - Con [onRetry]: icono de error, el texto y el botón "Reintentar".
/// - Si no: solo el texto.
class CatalogStatus extends StatelessWidget {
  const CatalogStatus.loading({super.key})
    : text = null,
      onRetry = null,
      loading = true;

  const CatalogStatus.message(String this.text, {super.key})
    : onRetry = null,
      loading = false;

  const CatalogStatus.error({super.key, required this.onRetry})
    : text = 'Error al cargar los perfumes.',
      loading = false;

  final String? text;
  final VoidCallback? onRetry;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (loading) {
      child = const Center(child: CircularProgressIndicator());
    } else if (onRetry != null) {
      child = Column(
        children: [
          Icon(Icons.error_outline, size: 60, color: context.colors.error),
          const SizedBox(height: 12),
          Text(text!, style: TextStyle(color: context.colors.onSurface)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      );
    } else {
      child = Text(
        text!,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, color: context.brand.mutedOnAura),
      );
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 24),
        child: child,
      ),
    );
  }
}
