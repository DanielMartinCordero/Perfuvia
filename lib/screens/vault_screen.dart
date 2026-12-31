import 'dart:async'; // <-- Necesario para StreamSubscription
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../routes/app_routes.dart';
import '../models/vault_item.dart';
import '../services/photo_services/image_compression/image_compression.dart';
import '../services/photo_services/photo_service.dart';
import '../services/vault_service.dart';
import '../theme/theme_context.dart';
import '../utils/app_snackbar.dart';
import '../widgets/vault_card/flip_card.dart';
import '../widgets/vault_card/vault_card_edit_overlay.dart';
import '../widgets/vault_card/vault_card_front.dart';
import '../widgets/vault_card/vault_card_back.dart';
import '../widgets/vault_card/vault_edit_sheet.dart';
import '../widgets/vault_card/vault_summary.dart';
import '../widgets/empty_state.dart';
import '../widgets/guest_prompt.dart';
import '../widgets/header_glow.dart';
import '../widgets/perfuvia_top_bar.dart';
import '../widgets/wishlist/wishlist_tab.dart';

// Ancho máximo del contenido en PC (en pantallas grandes se centra)
const double _maxContentWidth = 1100;

// Pantalla del armario. Solo decide qué pintar según la sesión:
// - invitado (o sin sesión): GuestPrompt invitando a crear cuenta.
// - registrado: dos pestañas, "Tengo" (_RegisteredVault) y "Deseos"
//   (WishlistTab).
// El StreamBuilder vuelve a ejecutar el builder cada vez que cambia la
// sesión (entrar, salir, cambiar de cuenta), así que la pantalla se
// actualiza sola aunque la barra de abajo la mantenga viva.
class VaultScreen extends StatelessWidget {
  const VaultScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      // Sin esto, en el primer frame snapshot.data es null y un usuario
      // registrado vería un instante la vista de invitado.
      initialData: FirebaseAuth.instance.currentUser,
      builder: (context, snapshot) {
        final User? user = snapshot.data;

        // Invitado: no se crea _RegisteredVault, así que no se lanza
        // ninguna lectura del armario que las reglas rechazarían.
        if (user == null || user.isAnonymous) {
          return Scaffold(
            appBar: const PerfuviaTopBar(),
            body: const GuestPrompt(
              icon: Icons.inventory_2_outlined,
              title: 'Tu armario te espera',
              message: 'Crea una cuenta para guardar tus perfumes, '
                  'saber cuánto te queda de cada uno y tener una lista de '
                  'deseos que te avise cuando bajen de precio.',
            ),
          );
        }

        // key con el uid: si cambia la cuenta, Flutter tira el armario
        // anterior y crea uno nuevo (initState se suscribe al nuevo uid).
        return _VaultTabs(key: ValueKey(user.uid));
      },
    );
  }
}

// Armario del usuario registrado: título "Armario" con las pestañas en
// píldora ("Tengo n" y "Deseos n") y, debajo, el contenido de cada una.
// Cada pestaña nos avisa de cuántos elementos tiene para enseñar el número.
class _VaultTabs extends StatefulWidget {
  const _VaultTabs({super.key});

  @override
  State<_VaultTabs> createState() => _VaultTabsState();
}

class _VaultTabsState extends State<_VaultTabs>
    with SingleTickerProviderStateMixin {
  // Une la píldora con el TabBarView (deslizar también cambia de pestaña)
  late final TabController _tabController;

  // null mientras la pestaña aún no ha cargado: no se enseña número
  int? _vaultCount;
  int? _wishCount;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    // Al cambiar de pestaña (tocando o deslizando) repintamos la píldora
    _tabController.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _setVaultCount(int count) {
    if (count == _vaultCount) return;
    setState(() => _vaultCount = count);
  }

  void _setWishCount(int count) {
    if (count == _wishCount) return;
    setState(() => _wishCount = count);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const PerfuviaTopBar(),
      // Stack: el velo de color va detrás y el contenido encima
      body: Stack(
        children: [
          const Positioned(top: 0, left: 0, right: 0, child: HeaderGlow()),
          Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _RegisteredVault(onCountChanged: _setVaultCount),
                    WishlistTab(onCountChanged: _setWishCount),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Título y píldora, centrados al mismo ancho que el contenido
  Widget _buildHeader(BuildContext context) {
    final bool isDesktop = context.isDesktop;
    // Margen lateral: más aire en PC que en móvil
    final double side = context.isDesktop ? 24 : 16;

    final Widget title = Text(
      'Armario',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.text.headlineLarge?.copyWith(
        fontFamily: 'Montserrat',
        fontSize: isDesktop ? 34 : 26,
        fontWeight: FontWeight.w700,
        height: 1.15,
        color: context.colors.primary,
      ),
    );

    final Widget pills = _PillTabs(
      selectedIndex: _tabController.index,
      labels: const ['Mi colección', 'Lista de deseos'],
      counts: [_vaultCount, _wishCount],
      onSelected: (int index) => _tabController.animateTo(index),
    );

    // En PC la píldora va pegada al título; en móvil, a la derecha
    final List<Widget> children = [Flexible(child: title)];
    if (isDesktop) {
      children.add(const SizedBox(width: 24));
      children.add(pills);
    } else {
      children.add(const SizedBox(width: 12));
      children.add(const Spacer());
      children.add(pills);
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxContentWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, isDesktop ? 32 : 16, side, 8),
          child: Row(children: children),
        ),
      ),
    );
  }
}

// Pestañas en forma de píldora: fondo gris claro y la pestaña activa en
// blanco con una sombra suave. Cada una lleva su número al lado.
class _PillTabs extends StatelessWidget {
  final int selectedIndex;
  final List<String> labels;
  final List<int?> counts;
  final ValueChanged<int> onSelected;

  const _PillTabs({
    required this.selectedIndex,
    required this.labels,
    required this.counts,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colors;

    final List<Widget> tabs = [];
    for (int i = 0; i < labels.length; i++) {
      tabs.add(_buildTab(context, i));
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: tabs),
    );
  }

  Widget _buildTab(BuildContext context, int index) {
    final ColorScheme colors = context.colors;
    final bool selected = index == selectedIndex;
    final int? count = counts[index];

    // La activa en el color de las tarjetas, con sombra; las demás, sin fondo
    Color background = Colors.transparent;
    Color textColor = colors.onSurfaceVariant;
    List<BoxShadow> shadows = [];
    if (selected) {
      background = colors.surfaceContainerLowest;
      textColor = colors.onSurface;
      shadows = [
        BoxShadow(
          color: colors.shadow.withValues(alpha: 0.12),
          blurRadius: 6,
          offset: const Offset(0, 1),
        ),
      ];
    }

    final List<Widget> content = [
      Text(
        labels[index],
        style: context.text.labelLarge?.copyWith(
          color: textColor,
          fontWeight: FontWeight.w700,
        ),
      ),
    ];
    if (count != null) {
      content.add(const SizedBox(width: 6));
      content.add(
        Text(
          '$count',
          style: context.text.labelLarge?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    }

    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        onTap: () => onSelected(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(999),
            boxShadow: shadows,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: content),
        ),
      ),
    );
  }
}

// Pestaña "Tengo": los frascos del usuario registrado.
class _RegisteredVault extends StatefulWidget {
  // Avisa a la cabecera de cuántos frascos hay (para la píldora)
  final ValueChanged<int> onCountChanged;

  const _RegisteredVault({required this.onCountChanged});

  @override
  State<_RegisteredVault> createState() => _RegisteredVaultState();
}

class _RegisteredVaultState extends State<_RegisteredVault>
    // Mantiene viva la pestaña al cambiar a "Deseos" y volver: sin esto se
    // cancelaría la escucha del armario y se volvería a cargar
    with AutomaticKeepAliveClientMixin {
  final VaultService _vaultService = VaultService();

  @override
  bool get wantKeepAlive => true;

  // 1. Guardamos la suscripción al Stream
  StreamSubscription<List<VaultItem>>? _vaultSubscription;

  List<VaultItem> _vaultItems = [];
  bool _isLoading = true;
  String? _errorMessage;
  // Activado desde el botón "Editar"
  bool _isEditing = false;
  // Filtro "Últimos 30 días": cambia la consulta que escuchamos
  bool _onlyRecent = false;

  @override
  void initState() {
    super.initState();
    _subscribeToVault();
    // Sin await: initState no puede esperar. Se lanza y sigue por su cuenta
    _reviewForLostPhoto();
  }

  // Si Android cerró la app mientras la cámara estaba abierta, la foto se
  // quedó sin guardar. Aquí se termina lo que no pudo hacer el panel:
  // comprimirla y guardarla. El stream trae luego la tarjeta con la foto
  Future<void> _reviewForLostPhoto() async {
    try {
      final lost = await PhotoService().recoverLostPhoto();
      if (lost == null) return; // lo normal: no había nada pendiente

      final bytes = await compressPhoto(lost.file);
      // Si el frasco se borró mientras tanto, update() falla y va al catch
      await _vaultService.saveImage(lost.itemId, bytes);

      if (!mounted) return;
      AppSnackBar.success(context, 'Hemos recuperado la foto de tu frasco');
    } catch (e) {
      debugPrint('No se pudo recuperar la foto perdida: $e');
      if (!mounted) return;
      AppSnackBar.error(
        context,
        'No se pudo recuperar la última foto que hiciste',
      );
    }
  }

  void _subscribeToVault() {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    // Cancelamos cualquier suscripción previa por seguridad
    _vaultSubscription?.cancel();

    // 2. Nos suscribimos en tiempo real a la colección vault del usuario
    _vaultSubscription =
        _vaultService.streamUserVault(onlyRecent: _onlyRecent).listen(
          (items) {
        if (!mounted) return;
        setState(() {
          _vaultItems = items;
          _isLoading = false;
          // Sin perfumes no hay nada que editar
          if (items.isEmpty) _isEditing = false;
        });
        // Con el filtro solo vemos una parte: la píldora sigue con el total
        if (!_onlyRecent) widget.onCountChanged(items.length);
      },
      onError: (error) {
        if (!mounted) return;
        setState(() {
          _errorMessage = error.toString();
          _isLoading = false;
        });
      },
    );
  }

  // Al activar o quitar el filtro, cancelamos la escucha anterior y nos
  // suscribimos a la nueva consulta (_subscribeToVault ya cancela la vieja)
  void _toggleRecentFilter(bool selected) {
    setState(() => _onlyRecent = selected);
    _subscribeToVault();
  }

  @override
  void dispose() {
    //Cancelamos la suscripción activa al destruir la pantalla
    _vaultSubscription?.cancel();
    super.dispose();
  }

  Future<void> _confirmDelete(VaultItem item) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar perfume'),
        content: Text('¿Quieres quitar ${item.name} de tu armario?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await _vaultService.removeFromVault(item.id);
      if (!mounted) return;
      AppSnackBar.success(context, '${item.name} eliminado de tu armario');
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.error(context, 'Ha ocurrido un error');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Obligatorio con AutomaticKeepAliveClientMixin
    // Sin Scaffold propio: ya lo pone _VaultTabs con la barra superior
    return _buildBody();
  }

  Widget _buildBody() {
    final ColorScheme colors = context.colors;

    // FASE 1: CARGANDO
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    // FASE ERROR: Control de errores de red o base de datos con botón Reintentar
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 60, color: colors.error),
              const SizedBox(height: 12),
              Text(
                'Error al cargar tu armario: $_errorMessage',
                style: TextStyle(color: colors.error),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: _subscribeToVault,
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    // FASE 2: VACÍO (de verdad, no porque el filtro lo deje vacío)
    if (_vaultItems.isEmpty && !_onlyRecent) {
      return EmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'Aún no tienes frascos',
        message: 'Busca tus perfumes en el catálogo y añádelos con un toque.',
        actionLabel: 'Ir al catálogo',
        onAction: () => context.go(AppRoutes.explore),
      );
    }

    // FASE 3: CON DATOS
    // Todo va en una lista que se desplaza: acciones, resumen y tarjetas
    final bool isDesktop = context.isDesktop;
    final List<Widget> children = [];

    children.add(_buildActions(isDesktop));
    children.add(const SizedBox(height: 16));

    if (_vaultItems.isEmpty) {
      // Solo llega aquí con el filtro puesto (sin él se ve la FASE 2)
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Text(
            'No has añadido perfumes en los últimos '
            '${VaultService.recentDays} días.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: colors.onSurfaceVariant),
          ),
        ),
      );
    } else {
      children.add(VaultSummary(items: _vaultItems, compact: !isDesktop));
      children.add(const SizedBox(height: 20));
      children.addAll(_buildCardRows(isDesktop));
    }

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

  // Filtro, huecos usados y botones Editar y Añadir. En PC van en una sola
  // fila; en móvil, en dos para que quepan en pantallas estrechas
  Widget _buildActions(bool isDesktop) {
    final ColorScheme colors = context.colors;

    // Con el filtro puesto solo vemos una parte del armario, así que no
    // sabemos si está lleno. El detalle vuelve a comprobar el límite al añadir
    final bool isFull =
        !_onlyRecent && _vaultItems.length >= VaultService.freeLimit;

    String slotsText =
        '${_vaultItems.length} de ${VaultService.freeLimit} huecos';
    if (_onlyRecent) {
      slotsText = '${_vaultItems.length} recientes';
    }

    final Widget filterChip = FilterChip(
      avatar: _onlyRecent ? null : const Icon(Icons.schedule, size: 18),
      label: const Text('Últimos ${VaultService.recentDays} días'),
      selected: _onlyRecent,
      onSelected: _toggleRecentFilter,
    );

    final Widget slots = Text(
      slotsText,
      style: context.text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
    );

    // Sin frascos no hay nada que editar
    VoidCallback? onEdit;
    if (_vaultItems.isNotEmpty) {
      onEdit = () => setState(() => _isEditing = !_isEditing);
    }
    final Widget editButton = FilledButton.tonalIcon(
      onPressed: onEdit,
      icon: Icon(_isEditing ? Icons.check : Icons.edit_outlined),
      label: Text(_isEditing ? 'Hecho' : 'Editar'),
    );

    // Armario lleno: el botón se queda desactivado (el texto de huecos
    // ya dice que no queda sitio)
    VoidCallback? onAdd;
    if (!isFull) {
      onAdd = () => context.go(AppRoutes.explore);
    }
    final Widget addButton = FilledButton.icon(
      onPressed: onAdd,
      icon: const Icon(Icons.add),
      label: const Text('Añadir'),
    );

    if (isDesktop) {
      return Row(
        children: [
          filterChip,
          const SizedBox(width: 16),
          slots,
          const Spacer(),
          editButton,
          const SizedBox(width: 8),
          addButton,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            filterChip,
            const SizedBox(width: 12),
            const Spacer(),
            slots,
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: editButton),
            const SizedBox(width: 8),
            Expanded(child: addButton),
          ],
        ),
      ],
    );
  }

  // Tarjetas giratorias: dos por fila en PC y una en móvil
  List<Widget> _buildCardRows(bool isDesktop) {
    int perRow = 1;
    if (isDesktop) perRow = 2;

    final List<Widget> rows = [];
    for (int start = 0; start < _vaultItems.length; start += perRow) {
      // Separación entre filas
      if (start > 0) rows.add(const SizedBox(height: 24));

      final List<Widget> rowChildren = [];
      for (int i = start; i < start + perRow; i++) {
        if (i > start) rowChildren.add(const SizedBox(width: 24));
        if (i < _vaultItems.length) {
          rowChildren.add(Expanded(child: _buildCard(_vaultItems[i])));
        } else {
          // Hueco vacío al final para que la última tarjeta no se estire
          rowChildren.add(const Expanded(child: SizedBox.shrink()));
        }
      }
      rows.add(Row(children: rowChildren));
    }
    return rows;
  }

  Widget _buildCard(VaultItem item) {
    Widget? overlay;
    if (_isEditing) {
      overlay = VaultCardEditOverlay(
        borderRadius: 24,
        onEdit: () => VaultEditSheet.show(context, item),
        onDelete: () => _confirmDelete(item),
      );
    }

    return FlipCard(
      key: ValueKey(item.id),
      width: 500,
      height: 260,
      borderRadius: 24,
      edgeColor: Colors.amber.shade200,
      front: VaultCardFront(item: item),
      back: VaultCardBack(item: item),
      overlay: overlay,
    );
  }
}
