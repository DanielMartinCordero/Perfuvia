import 'package:flutter/material.dart';

import '../theme/theme_context.dart';
import 'aura_ring.dart';

/// Buscador del catálogo: una píldora con fondo sólido (para leerse bien
/// encima de la nube) y borde visible. Con el foco, el borde pasa a ser un
/// anillo con los colores de la nube que gira despacio (AuraRing).
///
/// El texto y el foco los guardan [controller] y [focusNode], que vienen de
/// fuera (de ExploreScreen, que es su dueña): así da igual si el buscador se
/// pinta en la barra superior o en la cabecera de la página. Este widget
/// solo los escucha para repintarse (borde con el foco, X con texto).
class SearchBarWidget extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;

  // true en PC: algo más alto y con la pista más larga
  final bool large;

  const SearchBarWidget({
    super.key,
    required this.controller,
    required this.focusNode,
    this.large = false,
  });

  void _clear() {
    controller.clear();
    focusNode.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    // ListenableBuilder: se repinta cuando cambia el foco o el texto
    return ListenableBuilder(
      listenable: Listenable.merge([controller, focusNode]),
      builder: (context, _) {
        final bool isFocused = focusNode.hasFocus;
        final bool hasText = controller.text.isNotEmpty;

        // Con el foco, AuraRing pinta su anillo encima del borde (que se
        // vuelve transparente, sin cambiar de grosor para que nada salte)
        return AuraRing(
          active: isFocused,
          child: Container(
            height: large ? 52 : 48,
            decoration: BoxDecoration(
              // Un poco translúcido: deja intuir la nube por detrás
              color: colors.surfaceContainerLowest.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isFocused
                    ? colors.outline.withValues(alpha: 0)
                    : colors.outline,
                width: 1.2,
              ),
            ),
            // La fila se monta a mano (lupa, campo, X) y se centra en vertical
            // con crossAxisAlignment; así el texto queda siempre centrado, sin
            // depender de los márgenes internos de InputDecoration
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(
                  Icons.search,
                  size: 22,
                  color: isFocused ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  // El ancho del campo decide la pista: en la barra de un PC
                  // estrecho la píldora encoge y la larga se cortaría
                  child: LayoutBuilder(
                    builder: (context, constraints) => TextField(
                      controller: controller,
                      focusNode: focusNode,
                      style: context.text.bodyLarge?.copyWith(
                        color: colors.onSurface,
                      ),
                      cursorColor: colors.primary,
                      // Sin relleno, bordes ni márgenes: el fondo y el borde los
                      // pinta la píldora. Hay que quitar los tres bordes a mano;
                      // si no, el tema pone su borde alrededor del texto
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: constraints.maxWidth < 200
                            ? 'Buscar'
                            : large
                            ? 'Buscar perfume, marca o nota'
                            : 'Buscar perfume',
                        hintStyle: TextStyle(
                          fontSize: 15,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                // La X aparece si hay algo escrito
                if (hasText)
                  IconButton(
                    icon: Icon(Icons.close, color: colors.onSurfaceVariant),
                    tooltip: 'Borrar búsqueda',
                    onPressed: _clear,
                  )
                else
                  const SizedBox(width: 16),
              ],
            ),
          ),
        );
      },
    );
  }
}
