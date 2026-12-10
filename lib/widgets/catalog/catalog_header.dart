import 'package:flutter/material.dart';

import '../../theme/theme_context.dart';

// Opacidad del halo detrás del título. Medido sobre la nube animada: con
// 0,6 el título y el subtítulo superan 4,5:1 en todo momento, en claro y
// en oscuro
const double _titleGlowAlpha = 0.6;

/// Cabecera del catálogo: título y subtítulo y, debajo, lo que pase la
/// pantalla en [below] (en PC, el buscador si no va en la barra y los
/// filtros; en móvil, nada: van en la cabecera que se esconde).
class CatalogHeader extends StatelessWidget {
  const CatalogHeader({
    super.key,
    required this.isDesktop,
    required this.sidePadding,
    this.below = const [],
  });

  final bool isDesktop;
  final double sidePadding;
  final List<Widget> below;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        sidePadding,
        isDesktop ? 40 : 20,
        sidePadding,
        isDesktop ? 28 : 6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Un halo suave del color de fondo detrás del título: sin él, el
          // texto no llega al contraste mínimo cuando pasa por detrás una
          // mancha intensa de la nube. Solo ocupa la zona del texto
          DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: colors.surface.withValues(alpha: _titleGlowAlpha),
                  blurRadius: 60,
                  spreadRadius: 40,
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Catálogo de perfumes',
                  style: context.text.headlineLarge?.copyWith(
                    fontFamily: 'Montserrat',
                    fontSize: isDesktop ? 34 : 24,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    color: colors.primary,
                  ),
                ),
                SizedBox(height: isDesktop ? 8 : 4),
                Text(
                  'Explora por marca, perfume o nota olfativa.',
                  style: context.text.bodyLarge?.copyWith(
                    fontSize: isDesktop ? 17 : 15,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          for (final Widget widget in below) ...[
            const SizedBox(height: 24),
            widget,
          ],
        ],
      ),
    );
  }
}
