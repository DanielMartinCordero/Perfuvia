import 'package:flutter/material.dart';

import '../theme/theme_context.dart';
import '../utils/catalog_labels.dart';

// Filtros del catálogo (género y temporada). Aquí solo está la parte
// visual: qué filtro está marcado y la consulta a Firestore los lleva
// ExploreScreen, que recibe los cambios por onGenreChanged/onSeasonChanged

// Los textos de cada valor están en utils/catalog_labels.dart

/// Filtros del catálogo: Todos, género | temporada. Solo pinta y avisa:
/// qué está marcado lo guarda la pantalla, que es quien lanza la consulta.
///
/// Una fila con un separador entre los dos grupos. En PC, si no cabe, sigue
/// en una segunda fila. En móvil tiene scroll horizontal y el borde por el
/// que quedan más chips se difumina, para que se note que se puede deslizar.
class CatalogFilters extends StatefulWidget {
  final String? genre;
  final String? season;
  final bool enabled;
  final ValueChanged<String?> onGenreChanged;
  final ValueChanged<String?> onSeasonChanged;

  /// Chip "Todos": quita los dos filtros de una vez.
  final VoidCallback onClear;

  // true en PC: chips más altos
  final bool large;

  const CatalogFilters({
    super.key,
    required this.genre,
    required this.season,
    required this.enabled,
    required this.onGenreChanged,
    required this.onSeasonChanged,
    required this.onClear,
    this.large = false,
  });

  @override
  State<CatalogFilters> createState() => _CatalogFiltersState();
}

class _CatalogFiltersState extends State<CatalogFilters> {
  /// Ancho del difuminado de cada borde.
  static const double _fadeWidth = 40;

  final ScrollController _scrollController = ScrollController();

  // Si quedan chips por ver a cada lado
  bool _moreAtStart = false;
  bool _moreAtEnd = false;

  @override
  void initState() {
    super.initState();
    // Tras el primer pintado ya se sabe si la fila cabe o no
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateFades());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  // Mira la posición del scroll y actualiza los difuminados si cambian
  void _updateFades() {
    if (!mounted || !_scrollController.hasClients) return;
    final ScrollPosition position = _scrollController.position;
    final bool atStart = position.pixels > position.minScrollExtent + 1;
    final bool atEnd = position.pixels < position.maxScrollExtent - 1;
    if (atStart != _moreAtStart || atEnd != _moreAtEnd) {
      setState(() {
        _moreAtStart = atStart;
        _moreAtEnd = atEnd;
      });
    }
  }

  // Un chip con el estilo del catálogo. El fondo sin marcar es sólido para
  // que se lea encima de la nube; el color del marcado (primaryContainer)
  // sale de chipTheme
  Widget _chip({
    required String label,
    required bool selected,
    required ValueChanged<bool>? onSelected,
  }) {
    final colors = context.colors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Widget chip = ChoiceChip(
      label: Text(label),
      selected: selected,
      // En oscuro, surfaceContainerLowest es casi negro y el chip parece
      // un agujero en la nube: usamos uno algo más claro
      backgroundColor: isDark
          ? colors.surfaceContainerHigh
          : colors.surfaceContainerLowest,
      // Como en la maqueta: sin borde ni marca ✓ (el seleccionado ya se
      // distingue por el color). Solo aquí; chipTheme no cambia
      side: BorderSide.none,
      showCheckmark: false,
      labelStyle: context.text.labelLarge?.copyWith(
        fontSize: widget.large ? 15 : null,
        fontWeight: FontWeight.w500,
        color: selected ? colors.onPrimaryContainer : colors.onSurface,
      ),
      // Alto de unos 44 px en PC (letra de 15) y 36 en móvil. En móvil,
      // algo más estrechos para que se vean más chips en la fila
      padding: EdgeInsets.symmetric(
        horizontal: widget.large ? 18 : 12,
        vertical: widget.large ? 10 : 7,
      ),
      labelPadding: EdgeInsets.zero,
      // onSelected a null deja el chip desactivado
      onSelected: widget.enabled ? onSelected : null,
    );
    return Padding(padding: const EdgeInsets.only(right: 8), child: chip);
  }

  // Un chip por cada valor. Selección única por grupo: al pulsar el que ya
  // estaba marcado, se desmarca y se avisa con null (sin filtro)
  List<Widget> _chips(
    Map<String, String> labels,
    String? selected,
    ValueChanged<String?> onChanged,
  ) {
    return [
      for (final MapEntry<String, String> option in labels.entries)
        _chip(
          label: option.value,
          selected: selected == option.key,
          onSelected: (isSelected) => onChanged(isSelected ? option.key : null),
        ),
    ];
  }

  // "Todos" está marcado cuando no hay ningún filtro. Pulsarlo ya marcado
  // no hace nada (no hay nada que quitar)
  Widget _allChip() => _chip(
    label: 'Todos',
    selected: widget.genre == null && widget.season == null,
    onSelected: (_) => widget.onClear(),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final List<Widget> children = [
      _allChip(),
      ..._chips(genreLabels, widget.genre, widget.onGenreChanged),
      // Separador vertical entre los dos grupos, bien visible. El chip
      // anterior ya deja 8 px a su derecha: 4 más dan los 12 de margen
      Container(
        width: 1.5,
        height: 28,
        margin: const EdgeInsets.only(left: 4, right: 12),
        color: colors.outline,
      ),
      ..._chips(seasonLabels, widget.season, widget.onSeasonChanged),
    ];

    // PC: si no caben en una fila, los que sobran bajan a la siguiente
    // (sin scroll horizontal, que con ratón no se descubre)
    if (widget.large) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        children: children,
      );
    }

    // Móvil: una fila con scroll horizontal
    final Widget row = SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      child: Row(children: children),
    );

    // El difuminado se hace con una máscara: ShaderMask con dstIn solo usa
    // la opacidad del degradado (opaco = se ve, transparente = no se ve),
    // así que el color da igual
    final Color visible = colors.surface;
    final Color hidden = colors.surface.withValues(alpha: 0);

    // NotificationListener: avisa de cada scroll y de cada cambio de tamaño
    // (por ejemplo, al girar el móvil o cambiar el ancho de la ventana)
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _updateFades();
        return false;
      },
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (_) {
          _updateFades();
          return false;
        },
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (Rect bounds) {
            // Qué fracción del ancho ocupa cada difuminado
            final double fade = bounds.width == 0
                ? 0
                : (_fadeWidth / bounds.width).clamp(0.0, 0.5);
            return LinearGradient(
              colors: [
                _moreAtStart ? hidden : visible,
                visible,
                visible,
                _moreAtEnd ? hidden : visible,
              ],
              stops: [0, fade, 1 - fade, 1],
            ).createShader(bounds);
          },
          child: row,
        ),
      ),
    );
  }
}
