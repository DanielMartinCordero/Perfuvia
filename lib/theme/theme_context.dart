import 'package:flutter/material.dart';

import 'brand_colors.dart';

/// Ancho (en píxeles lógicos) a partir del cual la app se trata como
/// escritorio: la navegación va arriba y, en los próximos pasos, se usará
/// para las columnas del catálogo, el detalle, el armario y la hoja de acceso.
const double kDesktopBreakpoint = 840;

/// Atajos para leer el tema: `context.colors.primary`,
/// `context.brand.success`, `context.text.titleLarge`.
extension ThemeContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;

  BrandColors get brand =>
      Theme.of(this).extension<BrandColors>() ?? BrandColors.light;

  TextTheme get text => Theme.of(this).textTheme;

  /// ¿Ventana de escritorio? Usa MediaQuery.sizeOf, que solo reconstruye el
  /// widget cuando cambia el tamaño (no con el teclado, la escala de texto…).
  bool get isDesktop => MediaQuery.sizeOf(this).width >= kDesktopBreakpoint;
}
