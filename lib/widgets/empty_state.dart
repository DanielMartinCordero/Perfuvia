import 'package:flutter/material.dart';

import '../theme/theme_context.dart';

/// Estado vacío general: un icono en un círculo, un título, un texto corto
/// y, si se le pasan [actionLabel] y [onAction], un botón.
/// Lo usan las pestañas "Tengo" y "Deseos" del armario.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = context.colors;

    final List<Widget> children = [
      Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 44, color: colors.onPrimaryContainer),
      ),
      const SizedBox(height: 24),
      Text(
        title,
        textAlign: TextAlign.center,
        style: context.text.headlineSmall?.copyWith(
          fontFamily: 'Montserrat',
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: colors.onSurface,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        message,
        textAlign: TextAlign.center,
        style: context.text.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    ];

    // El botón solo aparece si nos dan el texto y lo que hace al pulsarlo
    final String? label = actionLabel;
    if (label != null && onAction != null) {
      children.add(const SizedBox(height: 24));
      children.add(FilledButton(onPressed: onAction, child: Text(label)));
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}
