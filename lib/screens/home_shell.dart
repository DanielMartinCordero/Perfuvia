import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../routes/app_routes.dart';
import '../theme/theme_context.dart';
import '../widgets/perfuvia_top_bar.dart';

/// Contenedor de las pantallas principales (Catálogo y Armario).
/// En móvil: barra superior + barra de navegación abajo.
/// En escritorio (>= kDesktopBreakpoint): las pestañas suben a la barra
/// superior y no hay barra abajo.
class HomeShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const HomeShell({super.key, required this.navigationShell});

  void _goBranch(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;

    // En la raíz de una pestaña la ruta tiene un solo tramo (/explore, /vault);
    // cualquier pantalla que cuelgue de ella tiene más (/explore/detail/abc).
    // Así el shell no conoce ninguna pantalla concreta. Convención: las pestañas
    // van en rutas de primer nivel y sus pantallas cuelgan debajo.
    // Se mira la ruta y no canPop(): el shell se construye antes que el
    // Navigator de la pestaña, y canPop() iría un paso por detrás.
    final location = GoRouter.of(context).state.matchedLocation;
    final canGoBack = Uri.parse(location).pathSegments.length > 1;

    return Scaffold(
      appBar: PerfuviaTopBar(
        isDesktop: isDesktop,
        showBack: canGoBack,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(AppRoutes.explore);
          }
        },
        tabs: isDesktop
            ? _DesktopTabs(
                currentIndex: navigationShell.currentIndex,
                onSelected: _goBranch,
              )
            : null,
      ),
      // No se limita el ancho aquí a propósito: la nube del catálogo tiene
      // que ocupar toda la pantalla, así que cada pantalla limita su propio
      // contenido cuando se rehaga.
      body: navigationShell,
      bottomNavigationBar: isDesktop
          ? null
          : NavigationBar(
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: _goBranch,
              // Etiquetas siempre visibles, también en la pestaña no activa.
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Symbols.explore, fill: 0),
                  selectedIcon: Icon(Symbols.explore, fill: 1),
                  label: 'Catálogo',
                ),
                NavigationDestination(
                  icon: Icon(Symbols.inventory_2, fill: 0),
                  selectedIcon: Icon(Symbols.inventory_2, fill: 1),
                  label: 'Armario',
                ),
              ],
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
