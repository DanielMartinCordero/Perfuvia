import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/theme_context.dart';

/// Fondo animado del catálogo (la "nube"): un degradado base y cuatro
/// manchas de color en elipse. Cada mancha está anclada en su zona de la
/// pantalla y solo se desplaza y cambia de tamaño un poco, así que las zonas
/// de color se empujan entre ellas en vez de dar vueltas por toda la
/// pantalla.
///
/// Los colores salen de `context.brand` (auraBase, auraStops y auraBlobs),
/// así que cambia solo entre tema claro y oscuro.
///
/// La animación se pausa sola cuando no se ve: go_router envuelve las
/// pestañas inactivas en `TickerMode(enabled: false)` y el Navigator hace lo
/// mismo con las pantallas tapadas por otra (detalle, perfil). Como los
/// controllers usan un TickerProvider, dejan de pedir frames en esos casos.
class LivingBackground extends StatefulWidget {
  const LivingBackground({super.key});

  @override
  State<LivingBackground> createState() => _LivingBackgroundState();
}

/// Un fotograma clave del movimiento de una mancha: en qué punto del ciclo
/// está ([at], de 0 a 1), cuánto se ha desplazado ([dx], [dy], en fracción
/// de su propio tamaño) y su escala.
class _Keyframe {
  const _Keyframe(this.at, this.dx, this.dy, this.scale);

  final double at;
  final double dx;
  final double dy;
  final double scale;
}

/// Datos fijos de cada mancha. El sitio y el tamaño van en fracción de la
/// pantalla, como en la maqueta (right: -0.3 es "right: -30 %"). De cada
/// eje se da solo uno de los dos lados.
class _Blob {
  const _Blob({
    required this.width,
    required this.height,
    this.left,
    this.right,
    this.top,
    this.bottom,
    required this.duration,
    required this.keyframes,
  });

  final double width;
  final double height;
  final double? left;
  final double? right;
  final double? top;
  final double? bottom;

  /// Lo que tarda en ir del primer fotograma al último (luego vuelve).
  final Duration duration;
  final List<_Keyframe> keyframes;
}

class _LivingBackgroundState extends State<LivingBackground>
    with TickerProviderStateMixin {
  // Fotogramas clave de la maqueta, uno por mancha
  static const List<_Keyframe> _framesA = [
    _Keyframe(0, 0, 0, 1),
    _Keyframe(0.35, -0.38, 0.24, 1.35),
    _Keyframe(0.70, -0.14, 0.52, 0.85),
    _Keyframe(1, -0.46, 0.10, 1.25),
  ];
  static const List<_Keyframe> _framesB = [
    _Keyframe(0, 0, 0, 1),
    _Keyframe(0.40, 0.42, -0.24, 1.3),
    _Keyframe(0.75, 0.14, -0.50, 0.9),
    _Keyframe(1, 0.50, -0.08, 1.35),
  ];
  static const List<_Keyframe> _framesC = [
    _Keyframe(0, 0, 0, 1),
    _Keyframe(0.50, -0.32, 0.28, 1.35),
    _Keyframe(1, 0.26, -0.20, 0.85),
  ];
  static const List<_Keyframe> _framesD = [
    _Keyframe(0, 0, 0, 1),
    _Keyframe(0.50, -0.40, -0.30, 1.3),
    _Keyframe(1, -0.10, -0.50, 1),
  ];

  /// Las cuatro manchas, en el mismo orden que `brand.auraBlobs`.
  static const List<_Blob> _blobs = [
    // Arriba a la derecha (violeta)
    _Blob(
      width: 0.95,
      height: 0.75,
      right: -0.30,
      top: -0.18,
      duration: Duration(seconds: 8),
      keyframes: _framesA,
    ),
    // Abajo a la izquierda (petróleo)
    _Blob(
      width: 1.05,
      height: 0.85,
      left: -0.40,
      bottom: -0.12,
      duration: Duration(seconds: 10),
      keyframes: _framesB,
    ),
    // Centro (luz blanca en claro, turquesa suave en oscuro)
    _Blob(
      width: 0.70,
      height: 0.55,
      left: 0.20,
      top: 0.18,
      duration: Duration(seconds: 7),
      keyframes: _framesC,
    ),
    // Abajo a la derecha (turquesa en claro, violeta en oscuro)
    _Blob(
      width: 0.75,
      height: 0.60,
      right: -0.20,
      bottom: -0.20,
      duration: Duration(seconds: 12),
      keyframes: _framesD,
    ),
  ];

  /// Un controller por mancha: cada una lleva su ritmo.
  late final List<AnimationController> _controllers = [
    for (final _Blob blob in _blobs)
      AnimationController(vsync: this, duration: blob.duration),
  ];

  /// Desplazamiento y escala de cada mancha a lo largo de su ciclo. Van con
  /// easeInOut y en repeat(reverse: true), igual que el
  /// `alternate ease-in-out` de CSS de la maqueta.
  late final List<Animation<Offset>> _offsets = [
    for (var i = 0; i < _blobs.length; i++)
      _sequence<Offset>(
        _blobs[i].keyframes,
        (frame) => Offset(frame.dx, frame.dy),
        (begin, end) => Tween<Offset>(begin: begin, end: end),
      ).animate(_curved(i)),
  ];

  late final List<Animation<double>> _scales = [
    for (var i = 0; i < _blobs.length; i++)
      _sequence<double>(
        _blobs[i].keyframes,
        (frame) => frame.scale,
        (begin, end) => Tween<double>(begin: begin, end: end),
      ).animate(_curved(i)),
  ];

  CurvedAnimation _curved(int index) =>
      CurvedAnimation(parent: _controllers[index], curve: Curves.easeInOut);

  /// Pasa los fotogramas clave a un TweenSequence: un tramo por cada par de
  /// fotogramas seguidos, con peso igual a lo que dura ese tramo.
  static TweenSequence<T> _sequence<T>(
    List<_Keyframe> frames,
    T Function(_Keyframe frame) valueOf,
    Tween<T> Function(T begin, T end) tween,
  ) {
    return TweenSequence<T>([
      for (var i = 0; i < frames.length - 1; i++)
        TweenSequenceItem<T>(
          tween: tween(valueOf(frames[i]), valueOf(frames[i + 1])),
          weight: frames[i + 1].at - frames[i].at,
        ),
    ]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Accesibilidad: si el sistema pide reducir animaciones, la nube se
    // queda quieta en su posición inicial. Se mira aquí y no en initState
    // porque depende de MediaQuery y puede cambiar mientras la app está
    // abierta.
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    for (final AnimationController controller in _controllers) {
      if (reduceMotion) {
        controller
          ..stop()
          ..value = 0;
      } else if (!controller.isAnimating) {
        controller.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    for (final AnimationController controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;

    // RepaintBoundary: la nube se repinta en cada frame; así ese repintado
    // no obliga a repintar el catálogo que va encima.
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final Size size = constraints.biggest;
          final Alignment gradientEnd = _cssGradientEnd(size);

          return Stack(
            children: [
              // Capa fija: el degradado base a 160° (hacia abajo y un poco a
              // la derecha)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: -gradientEnd,
                      end: gradientEnd,
                      colors: brand.auraBase,
                      stops: brand.auraStops,
                    ),
                  ),
                ),
              ),

              // Capa animada: las cuatro manchas
              for (var i = 0; i < _blobs.length; i++)
                _buildBlob(
                  index: i,
                  color: brand.auraBlobs[i % brand.auraBlobs.length],
                  area: size,
                ),
            ],
          );
        },
      ),
    );
  }

  /// Ángulo del degradado base, en grados CSS (0° hacia arriba, 90° hacia
  /// la derecha).
  static const double _gradientAngle = 160;

  /// Punto final de un `linear-gradient(160deg, ...)` de CSS en coordenadas
  /// de Alignment. En CSS el ángulo es en píxeles reales; Alignment va de -1
  /// a 1 en cada eje, así que en una pantalla ancha hay que corregirlo. El
  /// largo del degradado es el de CSS: llega justo a las esquinas.
  static Alignment _cssGradientEnd(Size size) {
    final double radians = _gradientAngle * math.pi / 180;
    final double dx = math.sin(radians);
    final double dy = -math.cos(radians);
    final double halfLength =
        (size.width / 2 * dx).abs() + (size.height / 2 * dy).abs();
    if (size.width == 0 || size.height == 0) return Alignment.bottomCenter;
    return Alignment(
      dx * halfLength / (size.width / 2),
      dy * halfLength / (size.height / 2),
    );
  }

  /// Una mancha: una elipse con un degradado radial que va del color a
  /// transparente justo en su borde, así no tiene borde visible.
  Widget _buildBlob({
    required int index,
    required Color color,
    required Size area,
  }) {
    final _Blob blob = _blobs[index];
    final double width = blob.width * area.width;
    final double height = blob.height * area.height;
    // El lado que no viene dado se saca del otro: left = ancho - right - w
    final double left = blob.left != null
        ? blob.left! * area.width
        : area.width - blob.right! * area.width - width;
    final double top = blob.top != null
        ? blob.top! * area.height
        : area.height - blob.bottom! * area.height - height;

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      // Solo esta mancha se reconstruye con su controller
      child: AnimatedBuilder(
        animation: _controllers[index],
        builder: (context, child) {
          final Offset offset = _offsets[index].value;
          // Primero escala y luego desplaza, como `translate() scale()` en
          // CSS. El desplazamiento va en fracción del tamaño de la mancha
          return Transform.translate(
            offset: Offset(offset.dx * width, offset.dy * height),
            child: Transform.scale(scale: _scales[index].value, child: child),
          );
        },
        // RadialGradient pinta círculos (su radio va según el lado corto).
        // Para la elipse se pinta en un cuadrado y FittedBox lo estira al
        // ancho y alto de la mancha. radius 0.5 = se apaga justo en el borde
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.square(
            dimension: 100,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 0.5,
                  colors: [color, color.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
