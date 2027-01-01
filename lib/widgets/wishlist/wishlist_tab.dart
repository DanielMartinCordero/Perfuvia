import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/perfume.dart';
import '../../models/wishlist_item.dart';
import '../../routes/app_routes.dart';
import '../../services/wishlist_service.dart';
import '../../theme/theme_context.dart';
import '../../utils/app_snackbar.dart';
import '../empty_state.dart';
import 'target_price_dialog.dart';
import 'wishlist_row.dart';

// Ancho máximo del contenido en PC, el mismo que en la pestaña "Tengo"
const double _maxContentWidth = 1100;

/// Pestaña "Deseos" del armario. Solo se crea para usuarios registrados
/// (el invitado ve la GuestPrompt de VaultScreen).
///
/// Escucha la lista en tiempo real y, aparte, lee una vez los perfumes de
/// la lista para enseñar su precio actual más bajo ("desde X €").
class WishlistTab extends StatefulWidget {
  // Avisa a la cabecera del armario de cuántos deseos hay (para la píldora)
  final ValueChanged<int>? onCountChanged;

  const WishlistTab({super.key, this.onCountChanged});

  @override
  State<WishlistTab> createState() => _WishlistTabState();
}

class _WishlistTabState extends State<WishlistTab>
    // Mantiene viva la pestaña al cambiar a "Tengo" y volver: sin esto se
    // cancelaría la escucha y se volvería a cargar cada vez
    with AutomaticKeepAliveClientMixin {
  final WishlistService _wishlistService = WishlistService();

  StreamSubscription<List<WishlistItem>>? _subscription;
  List<WishlistItem> _items = [];
  bool _isLoading = true;
  String? _errorMessage;

  // Perfumes completos de la lista (id -> perfume), para el precio actual y
  // para abrir el detalle sin volver a leerlo. Los lee WishlistService
  Map<String, Perfume> _perfumes = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _subscribe() {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    _subscription?.cancel();
    _subscription = _wishlistService.watchAll().listen(
      (items) {
        if (!mounted) return;
        setState(() {
          _items = items;
          _isLoading = false;
        });
        widget.onCountChanged?.call(items.length);
        _loadPrices(items);
      },
      onError: (error) {
        debugPrint('Error al cargar la lista de deseos: $error');
        if (!mounted) return;
        setState(() {
          _errorMessage = 'No se pudo cargar tu lista de deseos.';
          _isLoading = false;
        });
      },
    );
  }

  // Pide al servicio los perfumes de la lista para enseñar su precio. Si
  // falla, la lista se ve igual pero sin precios: no bloquea nada
  Future<void> _loadPrices(List<WishlistItem> items) async {
    try {
      final Map<String, Perfume> perfumes =
          await _wishlistService.loadPerfumes(items);
      if (!mounted) return;
      setState(() => _perfumes = perfumes);
    } catch (e) {
      debugPrint('No se pudieron leer los precios de la lista: $e');
    }
  }

  // Quita el deseo y ofrece deshacerlo desde el SnackBar
  Future<void> _remove(WishlistItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    // Se quita ya de la lista local: el Dismissible exige que la fila
    // desaparezca en cuanto se desliza, sin esperar al stream
    setState(() => _items.remove(item));
    try {
      await _wishlistService.remove(item.perfumeId);
      AppSnackBar.infoOn(
        messenger,
        '${item.name} quitado de tu lista de deseos',
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => _restore(item, messenger),
        ),
      );
    } catch (e) {
      debugPrint('Error al quitar de la lista de deseos: $e');
      AppSnackBar.errorOn(messenger, 'No se pudo quitar el perfume');
      // El stream volverá a traer la fila; por si no cambia nada, se repone
      if (mounted && !_items.contains(item)) {
        setState(() => _items.add(item));
      }
    }
  }

  Future<void> _restore(
    WishlistItem item,
    ScaffoldMessengerState messenger,
  ) async {
    try {
      await _wishlistService.restore(item);
    } catch (e) {
      debugPrint('Error al deshacer: $e');
      AppSnackBar.errorOn(messenger, 'No se pudo deshacer');
    }
  }

  void _openDetail(WishlistItem item) {
    // Si ya tenemos el perfume completo se pasa como extra y el detalle
    // no tiene que volver a leerlo de Firestore
    context.go(
      '${AppRoutes.explore}/detail/${item.perfumeId}',
      extra: _perfumes[item.perfumeId],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Obligatorio con AutomaticKeepAliveClientMixin

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return _buildError();
    }

    if (_items.isEmpty) {
      return _buildEmpty();
    }

    // Ayuda corta arriba y luego los deseos: dos por fila en PC, uno en móvil
    final bool isDesktop = context.isDesktop;
    final List<Widget> children = [];
    children.add(_buildHeader());
    children.add(const SizedBox(height: 16));
    children.addAll(_buildRows(isDesktop));

    // Margen lateral: más aire en PC que en móvil
    final double side = context.isDesktop ? 24 : 16;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxContentWidth),
        child: ListView(
          padding: EdgeInsets.fromLTRB(side, 8, side, 24),
          children: children,
        ),
      ),
    );
  }

  // Filas de la lista. Igual que en "Tengo": se van metiendo de dos en dos
  // (o de uno en uno en móvil) dentro de un Row
  List<Widget> _buildRows(bool isDesktop) {
    int perRow = 1;
    if (isDesktop) perRow = 2;

    final List<Widget> rows = [];
    for (int start = 0; start < _items.length; start += perRow) {
      if (start > 0) rows.add(const SizedBox(height: 12));

      final List<Widget> rowChildren = [];
      for (int i = start; i < start + perRow; i++) {
        if (i > start) rowChildren.add(const SizedBox(width: 16));
        if (i < _items.length) {
          rowChildren.add(Expanded(child: _buildRow(_items[i])));
        } else {
          // Hueco vacío para que el último deseo no ocupe todo el ancho
          rowChildren.add(const Expanded(child: SizedBox.shrink()));
        }
      }
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rowChildren,
        ),
      );
    }
    return rows;
  }

  Widget _buildRow(WishlistItem item) {
    return WishlistRow(
      key: ValueKey(item.perfumeId),
      item: item,
      bestPrice: _perfumes[item.perfumeId]?.bestOffer?.price,
      onTap: () => _openDetail(item),
      onEditTarget: () => TargetPriceDialog.show(context, item),
      onRemove: () => _remove(item),
    );
  }

  // Solo la ayuda: el número de deseos ya va en la píldora de arriba
  Widget _buildHeader() {
    String help = 'Pon un precio objetivo y te avisamos cuando baje.';
    if (_items.length >= WishlistService.maxItems) {
      help = 'Se muestran los ${WishlistService.maxItems} más recientes.';
    }
    return Text(
      help,
      style: context.text.bodyMedium?.copyWith(
        color: context.colors.onSurfaceVariant,
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 60, color: context.colors.error),
            const SizedBox(height: 12),
            Text(
              _errorMessage!,
              style: TextStyle(color: context.colors.error),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: _subscribe,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return EmptyState(
      icon: Icons.favorite_border,
      title: 'Aún no tienes deseos',
      message: 'Pulsa el corazón en un perfume para guardarlo aquí y te '
          'avisaremos cuando baje de precio.',
      actionLabel: 'Ir al catálogo',
      onAction: () => context.go(AppRoutes.explore),
    );
  }
}