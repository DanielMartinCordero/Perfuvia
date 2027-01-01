import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/catalog_entry.dart';
import '../routes/app_routes.dart';
import '../theme/theme_context.dart';
import '../utils/catalog_labels.dart';
import '../utils/price_format.dart';
import 'header_glow.dart';

/// Tarjeta vertical del catálogo: foto grande arriba y, debajo, marca,
/// nombre, las dos primeras notas y el género.
/// Si la entrada trae precio (fromPrice, la oferta en stock más barata),
/// muestra a la derecha la etiqueta "desde X €" (solo "X €" en móvil).
/// Las entradas del índice de búsqueda no traen precio y no la muestran.
/// Con el ratón encima, detrás de los datos aparece un brillo suave con los
/// colores de la nube (el mismo HeaderGlow que AppCard).
class PerfumeCard extends StatefulWidget {
  final CatalogEntry entry;

  // true en pantallas grandes (PC): textos y márgenes más grandes
  final bool large;

  const PerfumeCard({super.key, required this.entry, this.large = false});

  /// Notas que caben en la tarjeta; el resto se ve en el detalle.
  static const int _maxNotes = 2;

  /// Radio de las esquinas de la tarjeta.
  static const double _radius = 16;

  /// Altura de línea de todos los textos de la tarjeta.
  static const double _lineHeight = 1.25;

  @override
  State<PerfumeCard> createState() => _PerfumeCardState();
}

class _PerfumeCardState extends State<PerfumeCard> {
  // ¿Está el ratón encima? Lo avisa el InkWell
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    // Sin sombra; el color de fondo sale de cardTheme. En claro no lleva
    // borde (la tarjeta clara ya destaca sobre la nube); en oscuro, un borde
    // fino para separarla del fondo.
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PerfumeCard._radius),
        side: isDark
            ? BorderSide(color: context.colors.outlineVariant)
            : BorderSide.none,
      ),
      child: InkWell(
        // Al tocar, navegamos solo con el ID: el detalle lee el perfume completo
        onTap: () => context.go('${AppRoutes.explore}/detail/${widget.entry.id}'),
        onHover: (bool hovering) {
          setState(() {
            _hovered = hovering;
          });
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // La foto se queda con todo el alto que no usan los datos. La
            // cuadrícula da a la tarjeta el alto justo (ver ExploreScreen)
            Expanded(child: _buildPhoto(context)),
            // Los datos, con el brillo detrás (la foto es opaca y lo taparía)
            Stack(
              children: [
                Positioned.fill(
                  child: AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: HeaderGlow(
                      intensity: 0.35,
                      fadeColor: Theme.of(context).cardTheme.color,
                    ),
                  ),
                ),
                _buildInfo(context),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Foto sobre su fondo de marca (las fotos suelen venir con fondo blanco),
  // con aire alrededor del frasco y una sombra suave debajo
  Widget _buildPhoto(BuildContext context) {
    return Container(
      color: context.brand.photoBackground,
      padding: EdgeInsets.all(widget.large ? 20 : 16),
      child: Stack(
        children: [
          // La sombra va primero en el Stack: así queda detrás del frasco
          Positioned.fill(child: _buildShadow(context)),
          Positioned.fill(child: _buildImage(context)),
        ],
      ),
    );
  }

  // Sombra elíptica bajo el frasco: un óvalo con un degradado radial que
  // se apaga hacia el borde, pegado abajo y centrado. Es un cuadrado
  // estirado con FittedBox porque RadialGradient solo pinta círculos
  Widget _buildShadow(BuildContext context) {
    final Color shadow = context.colors.shadow;
    return Align(
      alignment: Alignment.bottomCenter,
      child: FractionallySizedBox(
        widthFactor: 0.6,
        heightFactor: 0.08,
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.square(
            dimension: 100,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 0.5,
                  colors: [
                    shadow.withValues(alpha: 0.10),
                    shadow.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImage(BuildContext context) {
    return Hero(
      tag: 'perfume-${widget.entry.id}', // el mismo que en el detalle
      child: Image.network(
        widget.entry.imageUrl,
        fit: BoxFit.contain,
        // En web, si el servidor de la imagen no permite CORS,
        // la pinta como una etiqueta <img> normal
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        },
        errorBuilder: (context, _, _) => Icon(
          Icons.image_not_supported_outlined,
          color: context.colors.outline,
        ),
      ),
    );
  }

  // Marca, nombre, notas y, abajo, el género
  Widget _buildInfo(BuildContext context) {
    final colors = context.colors;
    // Peso medio y altura de línea 1,25 para que se lean bien también en
    // Android. En PC, letra más grande: el texto manda en la tarjeta y la
    // foto acompaña
    final TextStyle? notesStyle = context.text.bodyMedium?.copyWith(
      fontSize: widget.large ? 15 : 14,
      fontWeight: FontWeight.w500,
      height: PerfumeCard._lineHeight,
      color: colors.onSurfaceVariant,
    );
    final TextStyle? genreStyle = notesStyle?.copyWith(
      fontSize: widget.large ? 14 : 13,
    );

    // "Cardamomo · Toffee": las dos primeras notas, con mayúscula inicial
    final String notes = widget.entry.noteLabels
        .take(PerfumeCard._maxNotes)
        .map(_capitalize)
        .join(' · ');

    return Padding(
      padding: EdgeInsets.all(widget.large ? 20 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.entry.brand.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelMedium?.copyWith(
              fontSize: widget.large ? 13 : 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              height: PerfumeCard._lineHeight,
              color: colors.onSurfaceVariant,
            ),
          ),
          SizedBox(height: widget.large ? 4 : 2),
          Text(
            widget.entry.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.titleMedium?.copyWith(
              fontSize: widget.large ? 18 : 16,
              fontWeight: widget.large ? FontWeight.w700 : FontWeight.w600,
              height: PerfumeCard._lineHeight,
              color: colors.onSurface,
            ),
          ),
          if (notes.isNotEmpty) ...[
            SizedBox(height: widget.large ? 4 : 2),
            Text(
              notes,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: notesStyle,
            ),
          ],
          SizedBox(height: widget.large ? 12 : 8),
          // Fila inferior: el género a la izquierda y, pegado al borde
          // derecho, el precio más bajo si lo hay (en la búsqueda no viene).
          // spaceBetween manda todo el hueco sobrante al centro
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Sin Flexible: los géneros son palabras cortas y así nunca se
              // cortan; el que cede si falta sitio es el precio
              Text(genreLabels[widget.entry.genre] ?? '', style: genreStyle),
              if (widget.entry.fromPrice != null) ...[
                const SizedBox(width: 8),
                // Si no cabe (tarjeta estrecha con letra grande), el precio
                // se encoge un poco en vez de salirse de la tarjeta
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: _buildPriceTag(context),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // Etiqueta del precio: una píldora morada (el color de "emoción" de la
  // marca, el de ofertas y precios) para que se distinga del resto de
  // datos, con "desde" pequeño y el importe grande
  Widget _buildPriceTag(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: widget.large ? 10 : 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            // En móvil la tarjeta es estrecha: solo el importe, para que la
            // etiqueta quepa sin encogerse
            if (widget.large)
              TextSpan(
                text: 'desde ',
                style: context.text.bodySmall?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.onTertiaryContainer,
                ),
              ),
            TextSpan(
              text: formatPrice(widget.entry.fromPrice!),
              style: context.text.titleMedium?.copyWith(
                fontSize: widget.large ? 16 : 15,
                fontWeight: FontWeight.w700,
                color: colors.onTertiaryContainer,
              ),
            ),
          ],
        ),
        maxLines: 1,
        style: const TextStyle(height: PerfumeCard._lineHeight),
      ),
    );
  }

  // "vanilla" -> "Vanilla" (respeta tildes y letras compuestas)
  static String _capitalize(String text) {
    if (text.isEmpty) return text;
    return text.characters.first.toUpperCase() + text.characters.skip(1).string;
  }
}
