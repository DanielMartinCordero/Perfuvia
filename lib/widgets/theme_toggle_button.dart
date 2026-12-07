import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../theme/theme_context.dart';
import '../theme/theme_controller.dart';

/// Botón de la barra superior que alterna entre tema claro y oscuro.
/// Muestra el icono del tema al que se va a cambiar.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark; //Comprueba el brillo que se esta mostrando
    final isDesktop = context.isDesktop;
    // Zona pulsable: 48x48 en escritorio, 40x40 en móvil.
    final size = isDesktop ? 48.0 : 40.0;

    return IconButton(
      iconSize: isDesktop ? 26 : 24,
      color: context.colors.onSurfaceVariant,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: size, height: size),
      icon: Icon(isDark ? Symbols.light_mode : Symbols.dark_mode),
      tooltip: isDark ? 'Tema claro' : 'Tema oscuro',
      // Partimos del brillo que se ve ahora (vale también en modo sistema).
      onPressed: () => ThemeController.instance.toggle(brightness),
    );
  }
}
