import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/theme_context.dart';
import 'perfuvia_logo.dart';
import 'theme_toggle_button.dart';
import 'user_avatar_button.dart';

/// Barra superior común de las pantallas principales.
///
/// Se construye a mano (sin AppBar) para controlar alto y márgenes.
/// Ocupa todo el ancho: logo y pestañas a la izquierda, tema y avatar a la
/// derecha, con 32 px de margen lateral en escritorio y 16 en móvil.
class PerfuviaTopBar extends StatelessWidget implements PreferredSizeWidget {
  const PerfuviaTopBar({
    super.key,
    this.isDesktop = false,
    this.showBack = false,
    this.onBack,
    this.tabs,
    this.search,
  });

  /// Alto de la barra en escritorio y en móvil (sin contar la barra de
  /// estado del sistema, que añade el SafeArea).
  static const double desktopHeight = 88;
  static const double mobileHeight = 64;

  /// true a partir de kDesktopBreakpoint: barra más alta y más margen.
  final bool isDesktop;

  /// Si es true, se muestra la flecha de volver.
  final bool showBack;

  /// Función que envian las pantallas que usan la barra que establece
  /// qué hacer al pulsar la flecha de volver.
  final VoidCallback? onBack;

  /// Pestañas de navegación de escritorio; null en móvil.
  final Widget? tabs;

  /// Buscador del catálogo, en el hueco entre las pestañas y los botones.
  /// Solo en escritorio y en la pestaña Catálogo; null en el resto.
  final Widget? search;

  double get _height => isDesktop ? desktopHeight : mobileHeight;

  @override
  Size get preferredSize => Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    // Mismo fondo que daba appBarTheme, para no cambiar el aspecto.
    final background = theme.appBarTheme.backgroundColor ?? colors.surface;
    final isDark = theme.brightness == Brightness.dark;

    final row = Row(
      children: [
        if (showBack) ...[
          BackButton(onPressed: onBack),
          const SizedBox(width: 4),
        ],
        PerfuviaLogo(
          variant: PerfuviaLogoVariant.horizontal,
          height: isDesktop ? 52 : 38,
        ),
        if (tabs != null) ...[const SizedBox(width: 40), tabs!],
        // Con buscador, ocupa el hueco del centro: el 40 % del ancho de la
        // ventana, entre 420 y 720 px (y nunca más del hueco que quede).
        // Sin él, un Spacer empuja los botones a la derecha
        if (search != null)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (MediaQuery.sizeOf(context).width * 0.4).clamp(
                      420,
                      720,
                    ),
                  ),
                  child: search,
                ),
              ),
            ),
          )
        else
          const Spacer(),
        const ThemeToggleButton(),
        const SizedBox(width: 8),
        const UserAvatarButton(),
      ],
    );

    // Iconos de la barra de estado (Android/iOS) según el tema, como hacía
    // el AppBar por su cuenta.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Material(
        color: background,
        child: SafeArea(
          bottom: false,
          child: Container(
            height: _height,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colors.outlineVariant, width: 1),
              ),
            ),
            padding: EdgeInsets.symmetric(horizontal: isDesktop ? 32 : 16),
            child: row,
          ),
        ),
      ),
    );
  }
}
