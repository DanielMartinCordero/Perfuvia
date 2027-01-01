import 'package:flutter/material.dart';

import '../theme/theme_context.dart';
import 'header_glow.dart';

/// Tarjeta plana de la app: fondo claro, borde fino y esquinas redondeadas,
/// sin sombra. La usan el detalle del perfume, la lista de deseos y el
/// resumen del armario, para que todas se vean iguales.
/// Si se puede pulsar ([onTap]), al pasar el ratón aparece un brillo suave
/// con los colores de la nube (el mismo HeaderGlow del armario).
class AppCard extends StatefulWidget {
  final Widget child;

  /// Título opcional, encima del contenido.
  final String? title;

  /// Espacio entre el borde y el contenido.
  final EdgeInsetsGeometry padding;

  /// Radio de las esquinas.
  final double radius;

  /// Si se pasa, la tarjeta se puede pulsar (con el efecto de toque).
  final VoidCallback? onTap;

  const AppCard({
    super.key,
    required this.child,
    this.title,
    this.padding = const EdgeInsets.all(20),
    this.radius = 16,
    this.onTap,
  });

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  // ¿Está el ratón encima? Solo cambia si la tarjeta se puede pulsar
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colors;
    final Widget child = widget.child;

    // Con título: el título arriba y el contenido debajo
    Widget content = child;
    final String? cardTitle = widget.title;
    if (cardTitle != null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cardTitle,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          child,
        ],
      );
    }

    Color borderColor = colors.outlineVariant;
    if (_hovered) borderColor = colors.primary.withValues(alpha: 0.35);

    // Material + InkWell: el efecto de toque se pinta dentro de la tarjeta
    // y respeta las esquinas redondeadas
    return Material(
      color: colors.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.radius),
        // Con el ratón encima, el borde pasa a un petróleo suave
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        onTap: widget.onTap,
        // InkWell ya avisa cuando entra y sale el ratón (solo si hay onTap)
        onHover: (bool hovering) {
          setState(() {
            _hovered = hovering;
          });
        },
        child: Stack(
          children: [
            // El brillo, detrás del contenido: aparece y desaparece suave.
            // Flojo (intensity) y difuminado hacia el color de la tarjeta,
            // para que se siga viendo el fondo blanco
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _hovered ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: HeaderGlow(
                  intensity: 0.55,
                  fadeColor: colors.surfaceContainerLowest,
                ),
              ),
            ),
            Padding(padding: widget.padding, child: content),
          ],
        ),
      ),
    );
  }
}
