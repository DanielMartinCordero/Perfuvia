import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/catalog_entry.dart';
import '../models/perfume.dart';
import '../routes/app_routes.dart';
import '../services/catalog_search_service.dart';
import '../services/perfumes_service.dart';
import '../theme/theme_context.dart';
import '../widgets/catalog/brand_of_day_card.dart';
import '../widgets/catalog/catalog_grid.dart';
import '../widgets/catalog/catalog_header.dart';
import '../widgets/catalog_filters.dart';
import '../widgets/living_background.dart';
import '../widgets/perfuvia_top_bar.dart';
import '../widgets/search_bar_widget.dart';

// Margen lateral del contenido: el mismo que el de PerfuviaTopBar, para que
// el título y la cuadrícula empiecen justo debajo del logo
const double _sideMarginDesktop = 32;
const double _sideMarginMobile = 16;

// Ancho del contenido en PC (título, filtros y cuadrícula), centrado: el
// 60 % de la ventana, para que en monitores anchos los perfumes llenen la
// pantalla, y nunca menos de 1240 px (o todo el ancho, si la ventana es
// más estrecha)
const double _contentBaseWidth = 1240;
const double _contentWidthFactor = 0.6;

/// Pantalla del catálogo: estado y lógica (búsqueda, paginación y filtros).
/// La cabecera y la cuadrícula están en lib/widgets/catalog/.
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final CatalogSearchService _catalogService = CatalogSearchService.instance;
  final PerfumesService _perfumesService = PerfumesService();

  // Texto de la búsqueda y foco del buscador. Son de esta pantalla: los
  // crea aquí y los libera en dispose. En PC el buscador va en la barra
  // superior y en móvil en la cabecera, siempre con estos mismos objetos
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  String _searchQuery = '';

  // --- Búsqueda: índice catalog/searchIndex ---
  // Solo se descarga al escribir la primera letra. Si nunca se busca,
  // no se gasta esa lectura
  Future<List<CatalogEntry>>? _catalogFuture;

  // --- Lista sin búsqueda: perfumes paginados por nombre ---
  final List<CatalogEntry> _pageEntries = [];
  // Último documento recibido: el cursor para pedir la página siguiente
  DocumentSnapshot<Perfume>? _lastDoc;
  bool _hasMore = true; // false cuando una página llega incompleta
  bool _isLoadingPage = false;
  bool _pageFailed = false;

  // --- Filtros de la lista (null = sin filtrar) ---
  String? _genre;
  String? _season;
  // Sube cada vez que cambian los filtros. Si llega una página pedida con
  // los filtros anteriores, su número ya no coincide y se descarta
  int _queryVersion = 0;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _loadNextPage(); // primera página
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  // Se llama con cada cambio del texto, escriba donde escriba el usuario
  // (barra superior en PC o buscador de esta pantalla en móvil)
  void _onSearchChanged() {
    // El servicio ya normaliza (minúsculas, tildes...): aquí solo quitamos
    // los espacios de los extremos para el mensaje
    final String query = _searchController.text.trim();
    if (query == _searchQuery) return; // p. ej., solo se movió el cursor
    setState(() {
      _searchQuery = query;
      // Primera letra escrita: descargamos el índice (1 lectura). ??= hace
      // que solo se pida una vez
      if (_searchQuery.isNotEmpty) {
        _catalogFuture ??= _catalogService.load();
      }
    });
  }

  // Pide la página siguiente a la última que tenemos. Con _lastDoc a null
  // (al empezar) pide la primera
  Future<void> _loadNextPage() async {
    // Evita pedir dos veces la misma página si se pulsa rápido
    if (_isLoadingPage || !_hasMore) return;
    setState(() {
      _isLoadingPage = true;
      _pageFailed = false;
    });

    // Apuntamos para qué filtros es esta petición
    final int version = _queryVersion;
    try {
      final page = await _perfumesService.getPerfumesPage(
        startAfter: _lastDoc,
        genre: _genre,
        season: _season,
      );
      // Si mientras esperábamos cambiaron los filtros, esta página ya no
      // pinta nada: la ignoramos
      if (!mounted || version != _queryVersion) return;
      setState(() {
        _pageEntries.addAll(page.perfumes.map(CatalogEntry.fromPerfume));
        _lastDoc = page.lastDoc ?? _lastDoc;
        // Si la página no llega llena, ya no quedan más perfumes
        _hasMore = page.perfumes.length == PerfumesService.pageSize;
        _isLoadingPage = false;
      });
    } catch (e) {
      if (!mounted || version != _queryVersion) return;
      // Conservamos lo ya cargado; el pie de la lista ofrece "Reintentar"
      setState(() {
        _isLoadingPage = false;
        _pageFailed = true;
      });
    }
  }

  // Cambiar un filtro es otra consulta: se tira lo cargado y se empieza
  // desde la primera página, con el cursor a null
  void _changeFilters({required String? genre, required String? season}) {
    if (genre == _genre && season == _season) return;
    setState(() {
      _genre = genre;
      _season = season;
      _queryVersion++; // invalida la página que pudiera estar en camino
      _pageEntries.clear();
      _lastDoc = null;
      _hasMore = true;
      _isLoadingPage = false;
      _pageFailed = false;
    });
    _loadNextPage();
  }

  // Los filtros del catálogo (una fila de chips). Pulsar el chip marcado lo
  // desmarca (null = todos)
  Widget _buildFilters(bool isDesktop) {
    return CatalogFilters(
      genre: _genre,
      season: _season,
      large: isDesktop,
      // La búsqueda va sobre el índice, que no sabe de temporadas
      enabled: _searchQuery.isEmpty,
      onGenreChanged: (genre) => _changeFilters(genre: genre, season: _season),
      onSeasonChanged: (season) =>
          _changeFilters(genre: _genre, season: season),
      // "Todos": quita los dos filtros en una sola consulta
      onClear: () => _changeFilters(genre: null, season: null),
    );
  }

  // El buscador, con el texto y el foco de esta pantalla
  Widget _buildSearchBar({bool large = false}) {
    return SearchBarWidget(
      controller: _searchController,
      focusNode: _searchFocusNode,
      large: large,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDesktop = context.isDesktop;
    // Margen lateral. En PC, el que deja el contenido centrado
    final double width = MediaQuery.sizeOf(context).width;
    final double contentWidth = math.max(
      math.min(width - 2 * _sideMarginDesktop, _contentBaseWidth),
      width * _contentWidthFactor,
    );
    final double padding = isDesktop
        ? (width - contentWidth) / 2
        : _sideMarginMobile;

    return Scaffold(
      // En PC el buscador va en la barra superior; en móvil, en la cabecera
      appBar: PerfuviaTopBar(
        search: isDesktop ? _buildSearchBar(large: true) : null,
      ),
      body: Stack(
        children: [
          // Capa 1: la nube animada, a pantalla completa
          const Positioned.fill(child: LivingBackground()),

          // Capa 2: el catálogo. Tocar fuera del buscador le quita el foco
          GestureDetector(
            onTap: () => _searchFocusNode.unfocus(),
            behavior: HitTestBehavior.opaque,
            child: CustomScrollView(
              slivers: [
                // Título y subtítulo (en PC, también los chips): se van con
                // el scroll
                SliverToBoxAdapter(
                  child: CatalogHeader(
                    isDesktop: isDesktop,
                    sidePadding: padding,
                    below: [if (isDesktop) _buildFilters(true)],
                  ),
                ),
                if (!isDesktop) _buildMobileSearchHeader(padding),
                _buildBrandOfDay(padding),
                // Sin texto: lista paginada. Con texto: búsqueda en el índice
                if (_searchQuery.isEmpty)
                  ..._buildPagedList(isDesktop, padding)
                else
                  _buildSearchResults(isDesktop, padding),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Solo móvil: buscador y chips. Para dejar sitio a los perfumes, se
  // esconden al bajar con el scroll y vuelven en cuanto se sube un poco
  // (floating). Mientras se busca no hay chips (no se aplican a la búsqueda)
  Widget _buildMobileSearchHeader(double padding) {
    final bool showChips = _searchQuery.isEmpty;
    // Alto de los chips: su zona táctil (48), o más si la letra del sistema
    // es grande. El buscador mide 48 y hay 8 + 14 de margen (y 8 entre ambos)
    final double chipsHeight = math.max(
      48,
      MediaQuery.textScalerOf(context).scale(20) + 28,
    );
    final double height = 8 + 48 + (showChips ? 8 + chipsHeight : 0) + 14;
    return SliverAppBar(
      floating: true,
      primary: false, // ya hay barra superior encima: sin hueco de estado
      automaticallyImplyLeading: false,
      toolbarHeight: 0,
      // Transparente en su sitio (se ve la nube); opaca solo cuando vuelve
      // flotando por encima de las tarjetas (estado scrolledUnder)
      backgroundColor: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.scrolledUnder)
            ? context.colors.surface.withValues(alpha: 0.92)
            : Colors.transparent,
      ),
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(height),
        child: Padding(
          padding: EdgeInsets.fromLTRB(padding, 8, padding, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSearchBar(),
              if (showChips) ...[
                const SizedBox(height: 8),
                _buildFilters(false),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // Marca del día, solo en el catálogo "limpio" (sin búsqueda ni filtros).
  // SliverVisibility con maintainState: al buscar o filtrar se oculta pero
  // no se destruye, así al volver no lee Firestore otra vez
  Widget _buildBrandOfDay(double padding) {
    final bool show = _searchQuery.isEmpty && _genre == null && _season == null;
    return SliverVisibility(
      visible: show,
      maintainState: true,
      sliver: SliverToBoxAdapter(
        child: BrandOfDayCard(
          sidePadding: padding,
          // Mismo destino que las tarjetas del catálogo. Se pasa el
          // perfume entero (extra) para que el detalle no tenga que leerlo
          onPerfumeTap: (Perfume perfume) => context.go(
            '${AppRoutes.explore}/detail/${perfume.id}',
            extra: perfume,
          ),
        ),
      ),
    );
  }

  // Catálogo completo por orden alfabético, de PerfumesService.pageSize en
  // PerfumesService.pageSize, con un botón "Cargar más" al final.
  // Devuelve slivers: la cuadrícula y el pie
  List<Widget> _buildPagedList(bool isDesktop, double padding) {
    // Todavía no hay ninguna página
    if (_pageEntries.isEmpty) {
      if (_pageFailed) return [CatalogStatus.error(onRetry: _loadNextPage)];
      if (_isLoadingPage) return [const CatalogStatus.loading()];
      return [
        CatalogStatus.message(
          _genre != null || _season != null
              ? 'No hay perfumes con estos filtros.'
              : 'No hay perfumes en el catálogo.',
        ),
      ];
    }
    return [
      CatalogGrid(
        entries: _pageEntries,
        isDesktop: isDesktop,
        sidePadding: padding,
      ),
      CatalogListFooter(
        isLoading: _isLoadingPage,
        failed: _pageFailed,
        hasMore: _hasMore,
        onLoadMore: _loadNextPage,
      ),
    ];
  }

  // Resultados de la búsqueda sobre el índice ya descargado. El
  // FutureBuilder devuelve siempre un sliver
  Widget _buildSearchResults(bool isDesktop, double padding) {
    return FutureBuilder<List<CatalogEntry>>(
      future: _catalogFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const CatalogStatus.loading();
        }
        if (snapshot.hasError) {
          return CatalogStatus.error(
            onRetry: () =>
                setState(() => _catalogFuture = _catalogService.load()),
          );
        }

        // Búsqueda en memoria: no gasta lecturas y tarda menos de
        // un milisegundo, así que se hace en cada pulsación
        final results = _catalogService.search(_searchQuery);
        if (results.isEmpty) {
          return CatalogStatus.message(
            'No se encontraron resultados para "$_searchQuery".',
          );
        }
        return SliverPadding(
          padding: const EdgeInsets.only(bottom: 32),
          sliver: CatalogGrid(
            entries: results,
            isDesktop: isDesktop,
            sidePadding: padding,
          ),
        );
      },
    );
  }
}
