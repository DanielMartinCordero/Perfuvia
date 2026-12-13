import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/perfume.dart';
import '../../models/wishlist_item.dart';
import '../../routes/app_routes.dart';
import '../../services/perfumes_service.dart';
import '../../services/wishlist_service.dart';
import '../../theme/theme_context.dart';
import '../../utils/app_snackbar.dart';
import '../../utils/price_format.dart';
import 'target_price_dialog.dart';

/// Pestaña "Deseos" del armario. Solo se crea para usuarios registrados
/// (el invitado ve la GuestPrompt de VaultScreen).
///
/// Escucha la lista en tiempo real y, aparte, lee una vez los perfumes de
/// la lista para enseñar su precio actual más bajo ("desde X €").
class WishlistTab extends StatefulWidget {
  const WishlistTab({super.key});

  @override
  State<WishlistTab> createState() => _WishlistTabState();
}

class _WishlistTabState extends State<WishlistTab>
    // Mantiene viva la pestaña al cambiar a "Tengo" y volver: sin esto se
    // cancelaría la escucha y se volvería a cargar cada vez
    with AutomaticKeepAliveClientMixin {
  final WishlistService _wishlistService = WishlistService();
  final PerfumesService _perfumesService = PerfumesService();

  StreamSubscription<List<WishlistItem>>? _subscription;
  List<WishlistItem> _items = [];
  bool _isLoading = true;
  String? _errorMessage;

  // Perfumes completos ya leídos (id -> perfume), para el precio actual y
  // para abrir el detalle sin volver a leerlo
  final Map<String, Perfume> _perfumes = {};
  // IDs ya pedidos, aunque no llegaran: así no se piden en cada cambio
  final Set<String> _requestedIds = {};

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

  // Lee en una sola consulta los perfumes que aún no tenemos. Si falla, la
  // lista se ve igual pero sin precios: no es un error que bloquee nada
  Future<void> _loadPrices(List<WishlistItem> items) async {
    final List<String> missing = items
        .map((item) => item.perfumeId)
        .where((id) => !_requestedIds.contains(id))
        .toList();
    if (missing.isEmpty) return;
    _requestedIds.addAll(missing);

    try {
      final perfumes = await _perfumesService.getPerfumesByIds(missing);
      if (!mounted) return;
      setState(() => _perfumes.addAll(perfumes));
    } catch (e) {
      debugPrint('No se pudieron leer los precios de la lista: $e');
      // Se olvidan para volver a intentarlo en el próximo cambio
      _requestedIds.removeAll(missing);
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

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        // En PC la lista no se estira de lado a lado
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          // +1: la primera fila es el título con el número de deseos
          itemCount: _items.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (index == 0) return _buildHeader();
            final WishlistItem item = _items[index - 1];
            return _WishlistRow(
              key: ValueKey(item.perfumeId),
              item: item,
              bestPrice: _perfumes[item.perfumeId]?.bestOffer?.price,
              onTap: () => _openDetail(item),
              onEditTarget: () => TargetPriceDialog.show(context, item),
              onRemove: () => _remove(item),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Mis deseos (${_items.length})',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          _items.length >= WishlistService.maxItems
              ? 'Se muestran los ${WishlistService.maxItems} más recientes.'
              : 'Pon un precio objetivo y te avisaremos cuando baje.',
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
      ],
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
            ElevatedButton(
              onPressed: _subscribe,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.favorite_border,
              size: 100,
              color: context.colors.tertiary.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 24),
            const Text(
              'Tu lista de deseos está vacía',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Pulsa el corazón en un perfume para guardarlo aquí y te '
              'avisaremos cuando baje de precio.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.onSurfaceVariant),
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: () => context.go(AppRoutes.explore),
              icon: const Icon(Icons.search),
              label: const Text('Ir al catálogo'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una fila de la lista: foto, nombre, marca, precio actual y aviso.
/// Se puede quitar deslizando o con el botón de la papelera.
class _WishlistRow extends StatelessWidget {
  final WishlistItem item;
  final double? bestPrice; // null si no hay ofertas o aún no se ha leído
  final VoidCallback onTap;
  final VoidCallback onEditTarget;
  final VoidCallback onRemove;

  const _WishlistRow({
    super.key,
    required this.item,
    required this.bestPrice,
    required this.onTap,
    required this.onEditTarget,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    //Dismisible para poder deslizar un elemento y eliminarlo
    return Dismissible(
      key: ValueKey('dismiss-${item.perfumeId}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
      ),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildPhoto(),
                const SizedBox(width: 12),
                Expanded(child: _buildInfo(context)),
                IconButton(
                  tooltip: 'Quitar de la lista',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoto() {
    return Container(
      width: 72,
      height: 72,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        // Fondo blanco también en oscuro: las fotos de los frascos lo traen
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Image.network(
        item.imageUrl,
        fit: BoxFit.contain,
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        errorBuilder: (_, _, _) =>
            Icon(Icons.image_not_supported_outlined, color: Colors.grey.shade400),
      ),
    );
  }

  Widget _buildInfo(BuildContext context) {
    final colors = context.colors;
    final double? target = item.targetPrice;
    // ¿El precio actual ya está por debajo del objetivo?
    final bool reached =
        target != null && bestPrice != null && bestPrice! <= target;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.brand.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            letterSpacing: 1.1,
          ),
        ),
        Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        if (bestPrice != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: colors.tertiaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'desde ${formatPrice(bestPrice!)}',
              style: TextStyle(
                color: colors.onTertiaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const SizedBox(height: 4),
        // Precio objetivo: se toca para cambiarlo o quitarlo
        TextButton.icon(
          onPressed: onEditTarget,
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            foregroundColor: colors.tertiary,
          ),
          icon: Icon(
            target == null
                ? Icons.notifications_none
                : Icons.notifications_active,
            size: 18,
          ),
          label: Text(
            target == null
                ? 'Avísame si baja de precio'
                : 'Avísame por debajo de ${formatPrice(target)}',
          ),
        ),
        if (reached)
          Text(
            '¡Ya está por debajo de tu precio!',
            style: TextStyle(
              color: context.brand.success,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}
