import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/brand_colors.dart';
import '../theme/theme_context.dart';

/// Anillo con los colores de la nube (petróleo, cian y morado) que gira
/// despacio alrededor de [child] mientras [active] es true.
///
/// Cómo funciona:
/// - El anillo es un borde pintado con un SweepGradient: un degradado que
///   va dando la vuelta alrededor del centro, como las agujas de un reloj.
/// - Girarlo es solo rotar ese degradado: GradientRotation(ángulo). El
///   ángulo sale de un AnimationController que va de 0 a 1 cada 4 s en
///   bucle (0 = 0°, 1 = 360°).
/// - El controller solo corre con [active] a true; si no, se para y el
///   anillo no se pinta (no gasta nada).
/// - El hijo no se reconstruye al activarse: el TextField de dentro
///   conserva su estado (y su cursor).
/// - Si el sistema pide reducir movimiento, el anillo sale quieto.
class AuraRing extends StatefulWidget {
  const AuraRing({
    super.key,
    required this.active,
    required this.child,
    this.strokeWidth = 2,
  });

  final bool active;
  final Widget child;
  final double strokeWidth;

  @override
  State<AuraRing> createState() => _AuraRingState();
}

class _AuraRingState extends State<AuraRing>
    with SingleTickerProviderStateMixin {
  // Una vuelta completa cada 4 s
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AuraRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  // Arranca o para el giro según active y reduce-motion
  void _sync() {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (widget.active && !reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final BrandColors brand = context.brand;
    // Los tres colores de la nube, opacos; el primero se repite al final
    // para que el degradado cierre la vuelta sin un corte
    final List<Color> ringColors = [
      brand.auraBlobs[1].withValues(alpha: 1), // petróleo
      brand.auraBlobs[3].withValues(alpha: 1), // cian
      brand.auraBlobs[0].withValues(alpha: 1), // morado
      brand.auraBlobs[1].withValues(alpha: 1),
    ];
    // El CustomPaint está siempre, también sin anillo (painter a null). Si
    // solo se pusiera con active, al activarse cambiaría el árbol y Flutter
    // crearía de nuevo el hijo: el TextField del buscador perdería su
    // estado y no se vería el cursor parpadeando
    return CustomPaint(
      // Encima del hijo, para que el anillo tape su borde normal
      foregroundPainter: widget.active
          ? _RingPainter(
              rotation: _controller,
              colors: ringColors,
              strokeWidth: widget.strokeWidth,
            )
          : null,
      child: widget.child,
    );
  }
}

class _RingPainter extends CustomPainter {
  // repaint: rotation hace que solo se repinte el anillo en cada fotograma,
  // sin reconstruir ningún widget
  _RingPainter({
    required this.rotation,
    required this.colors,
    required this.strokeWidth,
  }) : super(repaint: rotation);

  final Animation<double> rotation;
  final List<Color> colors;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    // El trazo va centrado en la línea: se mete medio grosor hacia dentro
    // para que no se salga del widget
    final Rect rect = (Offset.zero & size).deflate(strokeWidth / 2);
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = SweepGradient(
        colors: colors,
        transform: GradientRotation(rotation.value * 2 * math.pi),
      ).createShader(rect);
    // Píldora: radio igual a medio alto
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.colors != colors || oldDelegate.strokeWidth != strokeWidth;
}
