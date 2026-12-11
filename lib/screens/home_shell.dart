import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../theme/theme_context.dart';

/// Contenedor de las pantallas principales (Catálogo y Armario).
/// Solo pinta la pestaña activa y, en móvil, la barra de navegación de abajo.
/// La barra superior no está aquí: cada pantalla pone la suya
/// (PerfuviaTopBar), que en escritorio incluye las pestañas.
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
    return Scaffold(
      // No se limita el ancho aquí a propósito: la nube del catálogo tiene
      // que ocupar toda la pantalla, así que cada pantalla limita su propio
      // contenido.
      body: navigationShell,
      bottomNavigationBar: context.isDesktop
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
