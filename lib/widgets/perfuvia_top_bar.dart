import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../routes/app_routes.dart';
import '../theme/theme_context.dart';
import 'perfuvia_logo.dart';
import 'theme_toggle_button.dart';
import 'user_avatar_button.dart';

/// Barra superior común. Cada pantalla de las pestañas la pone en su
/// propio Scaffold (`appBar: PerfuviaTopBar()`) y solo le pasa lo suyo
/// (por ahora, el buscador del catálogo).
///
/// Lo común lo calcula ella sola a partir del context:
/// - PC o móvil (context.isDesktop): alto, márgenes y pestañas.
/// - Pestañas Catálogo/Armario (solo PC), con StatefulNavigationShell.
/// - Flecha de volver, si la pantalla no es la raíz de su pestaña.
///
/// Se construye a mano (sin AppBar) para controlar alto y márgenes.
class PerfuviaTopBar extends StatelessWidget implements PreferredSizeWidget {
  const PerfuviaTopBar({super.key, this.search});

  /// Alto de la barra en escritorio y en móvil (sin contar la barra de
  /// estado del sistema, que añade el SafeArea).
  static const double desktopHeight = 88;
  static const double mobileHeight = 64;

  /// Buscador, en el hueco entre las pestañas y los botones. Lo pasa
  /// ExploreScreen en PC; null en el resto.
  final Widget? search;

  // preferredSize no tiene context y no puede saber si es PC o móvil, así
  // que da el alto mayor. El Scaffold lo usa solo como máximo: la barra
  // ocupa el alto real que pinta (88 o 64)
  @override
  Size get preferredSize => const Size.fromHeight(desktopHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    // Mismo fondo que daba appBarTheme, para no cambiar el aspecto.
    final background = theme.appBarTheme.backgroundColor ?? colors.surface;
    final isDark = theme.brightness == Brightness.dark;
    final bool isDesktop = context.isDesktop;
    final double height = isDesktop ? desktopHeight : mobileHeight;

    // En la raíz de una pestaña la ruta tiene un solo tramo (/explore,
    // /vault); las pantallas que cuelgan de ella tienen más
    // (/explore/detail/abc). Así la barra no conoce ninguna pantalla concreta
    final String location = GoRouterState.of(context).matchedLocation;
    final bool showBack = Uri.parse(location).pathSegments.length > 1;

    // El shell de las pestañas (null si la barra se usara fuera de él)
    final StatefulNavigationShellState? shell = StatefulNavigationShell.maybeOf(
      context,
    );
    // Pestaña a la que pertenece esta pantalla: la rama cuya ruta raíz es el
    // primer tramo de la ruta (/explore/detail/abc -> /explore -> Catálogo).
    // No se usa shell.currentIndex porque la barra de una pestaña oculta
    // puede reconstruirse mientras otra está activa (p. ej. al perder el
    // foco el buscador) y se quedaría marcando la pestaña equivocada
    final String tabRoot =
        '/${Uri.parse(location).pathSegments.firstOrNull ?? ''}';
    final int tabIndex =
        shell?.route.branches.indexWhere(
          (branch) => branch.defaultRoute?.path == tabRoot,
        ) ??
        -1;

    final row = Row(
      children: [
        if (showBack) ...[
          BackButton(
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(AppRoutes.explore);
              }
            },
          ),
          const SizedBox(width: 4),
        ],
        PerfuviaLogo(
          variant: PerfuviaLogoVariant.horizontal,
          height: isDesktop ? 52 : 38,
        ),
        if (isDesktop && shell != null) ...[
          const SizedBox(width: 40),
          _DesktopTabs(
            currentIndex: tabIndex,
            // Pulsar la pestaña activa vuelve a su raíz
            onSelected: (index) => shell.goBranch(
              index,
              initialLocation: index == shell.currentIndex,
            ),
          ),
        ],
        // Con buscador, ocupa el hueco del centro: el 40 % del ancho de la
        // ventana, entre 420 y 720 px (si el hueco es menor, encoge con él).
        // Sin él, un Spacer empuja los botones a la derecha
        if (search != null)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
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
            height: height,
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

/// Pestañas de la barra superior en escritorio (icono + texto).
class _DesktopTabs extends StatelessWidget {
  const _DesktopTabs({required this.currentIndex, required this.onSelected});

  final int currentIndex;
  final ValueChanged<int> onSelected;

  // Mismos iconos que la barra inferior del móvil.
  static const _labels = ['Catálogo', 'Armario'];
  static const _icons = [Symbols.explore, Symbols.inventory_2];

  @override
  Widget build(BuildContext context) {
    // Ocupan todo el alto de la barra para que el subrayado quede abajo.
    return SizedBox(
      height: PerfuviaTopBar.desktopHeight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < _labels.length; i++)
            _DesktopTab(
              label: _labels[i],
              icon: _icons[i],
              selected: i == currentIndex,
              onTap: () => onSelected(i),
            ),
        ],
      ),
    );
  }
}

/// Una pestaña: la activa va en color primario, con el icono relleno,
/// en peso 600 y con un subrayado de 2 px pegado al borde inferior.
class _DesktopTab extends StatelessWidget {
  const _DesktopTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = selected ? colors.primary : colors.onSurfaceVariant;

    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              // La inactiva lleva un borde transparente para no saltar.
              color: selected
                  ? colors.primary
                  : colors.primary.withValues(alpha: 0),
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24, color: color, fill: selected ? 1 : 0),
            const SizedBox(width: 8),
            Text(
              label,
              style: context.text.titleMedium?.copyWith(
                color: color,
                fontSize: 16,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
