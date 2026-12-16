import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../services/live_service.dart';
import '../../utils/app_snackbar.dart';

/// "N personas viendo este perfume", en directo (servidor WebSocket).
///
/// Solo aparece si hay al menos 2 (tú y alguien más). Mientras está en
/// pantalla, si llega una bajada de precio de este perfume, la enseña en un
/// aviso inferior. Sin servidor configurado no ocupa nada.
class LiveViewersChip extends StatefulWidget {
  final String perfumeId;

  const LiveViewersChip({super.key, required this.perfumeId});

  @override
  State<LiveViewersChip> createState() => _LiveViewersChipState();
}

class _LiveViewersChipState extends State<LiveViewersChip> {
  StreamSubscription<Map<String, dynamic>>? _subscription;
  int _viewers = 0;

  @override
  void initState() {
    super.initState();
    // Escuchar = entrar en la sala; cancelar en dispose = salir
    _subscription = LiveService.instance
        .watchPerfume(widget.perfumeId)
        .listen(_onEvent);
  }

  void _onEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    switch (event['type']) {
      case 'viewers':
        final Object? count = event['count'];
        if (count is int) setState(() => _viewers = count);
      case 'price_drop':
        final Object? price = event['price'];
        final Object? store = event['storeName'];
        if (price is num && store is String) {
          final String text = price.toStringAsFixed(2).replaceAll('.', ',');
          AppSnackBar.info(context, '¡Ha bajado de precio! Ahora $text € en $store');
        }
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_viewers < 2) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Chip(
        avatar: Icon(Symbols.visibility, size: 18, color: colors.primary),
        label: Text('$_viewers personas viendo este perfume'),
        side: BorderSide.none,
      ),
    );
  }
}
