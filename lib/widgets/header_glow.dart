import 'package:flutter/material.dart';

import '../theme/theme_context.dart';

/// Velo de color quieto en la parte de arriba de una pantalla: una mancha
/// petróleo a la izquierda y otra morada a la derecha, que se difuminan hacia abajo
/// hasta el fondo normal. Lo usa el armario y se puede reutilizar en el
/// perfil. La nube animada sigue siendo solo del catálogo.
///
/// Se pone dentro de un Stack, detrás del contenido:
/// `Positioned(top: 0, left: 0, right: 0, child: HeaderGlow())`.
/// AppCard lo reutiliza, más suave, para el brillo al pasar el ratón.
class HeaderGlow extends StatelessWidget {
  // Alto del velo en píxeles
  final double height;

  // Intensidad del color: 1 es la de la cabecera; menos, más suave
  final double intensity;

  // Color al que se difumina hacia abajo. Si es null, el fondo de la página
  final Color? fadeColor;

  const HeaderGlow({
    super.key,
    this.height = 280,
    this.intensity = 1,
    this.fadeColor,
  });

  @override
  Widget build(BuildContext context) {
    // Los mismos tonos vivos que las manchas de la nube del catálogo: el
    // petróleo de primary es tan oscuro que, muy transparente, se ve gris
    final Color petrol = context.brand.auraBlobs[1];
    final Color purple = context.brand.auraBlobs[0];
    Color page = Theme.of(context).scaffoldBackgroundColor;
    final Color? fade = fadeColor;
    if (fade != null) page = fade;

    // En oscuro el color tiene que ser un poco más fuerte para notarse
    double strength = 0.42;
    if (Theme.of(context).brightness == Brightness.dark) {
      strength = 0.50;
    }
    strength = strength * intensity;

    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Capa 1: el color. Petróleo a la izquierda y morado a la
            // derecha; cada uno se desvanece antes de llegar al centro para
            // que no se mezclen (mezclados salía un gris)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    petrol.withValues(alpha: strength),
                    petrol.withValues(alpha: 0),
                    purple.withValues(alpha: 0),
                    purple.withValues(alpha: strength),
                  ],
                  stops: const [0, 0.5, 0.5, 1],
                ),
              ),
            ),
            // Capa 2: el fondo de la página, que va tapando el color hacia
            // abajo para que el velo no termine en una línea recta
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    page.withValues(alpha: 0),
                    page,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
