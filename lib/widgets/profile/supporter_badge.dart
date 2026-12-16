import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../services/donations_service.dart';

/// Insignia "Mecenas" para quien ha donado. No ocupa nada si no lo es.
class SupporterBadge extends StatelessWidget {
  const SupporterBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: DonationsService().watchIsSupporter(),
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();

        final colors = Theme.of(context).colorScheme;
        return Center(
          child: Chip(
            avatar: Icon(Symbols.workspace_premium, color: colors.tertiary),
            label: const Text('Mecenas'),
            side: BorderSide.none,
          ),
        );
      },
    );
  }
}
