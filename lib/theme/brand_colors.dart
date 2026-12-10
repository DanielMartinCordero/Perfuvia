import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Colores propios de Perfuvia que no existen en el ColorScheme de Material.
/// Se leen con `context.brand` (ver theme_context.dart).
@immutable
class BrandColors extends ThemeExtension<BrandColors> {
  const BrandColors({
    required this.photoBackground,
    required this.success,
    required this.onSuccess,
    required this.warning,
    required this.onWarning,
    required this.mapMarker,
    required this.mutedOnAura,
    required this.auraBase,
    required this.auraStops,
    required this.auraBlobs,
  });

  /// Fondo detrás de las fotos de perfume (suelen venir con fondo blanco).
  final Color photoBackground;

  /// Mensajes y estados de éxito.
  final Color success;

  /// Texto e iconos encima de [success].
  final Color onSuccess;

  /// Avisos.
  final Color warning;

  /// Texto e iconos encima de [warning].
  final Color onWarning;

  /// Marcadores del mapa. Es igual en los dos temas porque el mapa OSM
  /// siempre se pinta claro.
  final Color mapMarker;

  /// Texto secundario sobre la nube de color (aura).
  final Color mutedOnAura;

  /// Los 3 colores del degradado base del aura.
  final List<Color> auraBase;

  /// Dónde está cada color de [auraBase] dentro del degradado (0..1).
  final List<double> auraStops;

  /// Los 4 colores de las manchas del aura.
  final List<Color> auraBlobs;

  static const BrandColors light = BrandColors(
    photoBackground: Color(0xFFFFFFFF),
    success: Color(0xFF2E7D32),
    onSuccess: Color(0xFFFFFFFF),
    warning: Color(0xFFB26A00),
    onWarning: Color(0xFFFFFFFF),
    mapMarker: Color(0xFF0E5361),
    mutedOnAura: Color(0xFF3F4A4C),
    // Más color que antes: base algo más profunda, manchas casi opacas y
    // la blanca rebajada (antes tapaba el centro y lo dejaba lavado)
    auraBase: [Color(0xFFBFE0E7), Color(0xFFE0ECF0), Color(0xFFDCCDF6)],
    auraStops: [0, 0.45, 1],
    auraBlobs: [
      Color(0xF27A42EE), // 95 %
      Color(0xE6128AA3), // 90 %
      Color(0x8CFFFFFF), // 55 %
      Color(0xE63CB8CE), // 90 %
    ],
  );

  static const BrandColors dark = BrandColors(
    // Blanco también en oscuro: las fotos traen fondo blanco y así la zona
    // de la foto es un bloque uniforme, sin recuadro gris alrededor
    photoBackground: Color(0xFFFFFFFF),
    success: Color(0xFF81C784),
    onSuccess: Color(0xFF0B0E0F), // en oscuro el fondo es claro: texto oscuro
    warning: Color(0xFFFFB74D),
    onWarning: Color(0xFF0B0E0F),
    mapMarker: Color(0xFF0E5361),
    mutedOnAura: Color(0xFFC2CCCE),
    auraBase: [Color(0xFF061B1F), Color(0xFF0A1417), Color(0xFF1A1033)],
    auraStops: [0, 0.5, 1],
    auraBlobs: [
      Color(0xE68C55F0), // 90 %
      Color(0xCC1EA5BE), // 80 %
      Color(0x616EC8D7), // 38 %
      Color(0xB36E3CC8), // 70 %
    ],
  );

  @override
  BrandColors copyWith({
    Color? photoBackground,
    Color? success,
    Color? onSuccess,
    Color? warning,
    Color? onWarning,
    Color? mapMarker,
    Color? mutedOnAura,
    List<Color>? auraBase,
    List<double>? auraStops,
    List<Color>? auraBlobs,
  }) {
    return BrandColors(
      photoBackground: photoBackground ?? this.photoBackground,
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      mapMarker: mapMarker ?? this.mapMarker,
      mutedOnAura: mutedOnAura ?? this.mutedOnAura,
      auraBase: auraBase ?? this.auraBase,
      auraStops: auraStops ?? this.auraStops,
      auraBlobs: auraBlobs ?? this.auraBlobs,
    );
  }

  @override
  BrandColors lerp(ThemeExtension<BrandColors>? other, double t) {
    if (other is! BrandColors) return this;
    return BrandColors(
      photoBackground: Color.lerp(photoBackground, other.photoBackground, t)!,
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      mapMarker: Color.lerp(mapMarker, other.mapMarker, t)!,
      mutedOnAura: Color.lerp(mutedOnAura, other.mutedOnAura, t)!,
      auraBase: _lerpList(auraBase, other.auraBase, t),
      auraStops: _lerpStops(auraStops, other.auraStops, t),
      auraBlobs: _lerpList(auraBlobs, other.auraBlobs, t),
    );
  }

  // Interpola dos listas elemento a elemento. Si no miden lo mismo,
  // salta de una a otra a mitad de la transición.
  static List<Color> _lerpList(List<Color> a, List<Color> b, double t) {
    if (a.length != b.length) return t < 0.5 ? a : b;
    return List<Color>.generate(a.length, (i) => Color.lerp(a[i], b[i], t)!);
  }

  // Lo mismo para las posiciones del degradado.
  static List<double> _lerpStops(List<double> a, List<double> b, double t) {
    if (a.length != b.length) return t < 0.5 ? a : b;
    return List<double>.generate(a.length, (i) => lerpDouble(a[i], b[i], t)!);
  }
}
