import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/brand_highlight.dart';
import '../../models/perfume.dart';
import '../../models/wiki_summary.dart';
import '../../services/highlights_service.dart';
import '../../services/wikipedia_service.dart';
import '../../theme/theme_context.dart';
import '../../utils/perfume_lists.dart';
import '../../utils/price_format.dart';

/// Qué hacer al tocar un perfume de la fila. Un typedef da nombre al tipo
/// de la función: se lee mejor `PerfumeTapCallback onPerfumeTap` que
/// `void Function(Perfume) onPerfumeTap`.
typedef PerfumeTapCallback = void Function(Perfume perfume);

/// Lo que necesita la tarjeta de Firestore, cargado de una vez. El resumen
/// de Wikipedia va aparte, con sus propios estados (cargando, vacío, error).
class _BrandOfDayData {
  final BrandHighlight highlight;
  final List<Perfume> perfumes;

  const _BrandOfDayData(this.highlight, this.perfumes);
}

/// Tarjeta "Marca del día" de arriba del catálogo: la marca que eligió la
/// función programada brandOfDay, su resumen de Wikipedia y una fila con
/// sus perfumes. Si no hay marca del día (o falla Firestore), no ocupa
/// nada; el resumen de Wikipedia enseña sus estados dentro de la tarjeta.
class BrandOfDayCard extends StatefulWidget {
  const BrandOfDayCard({
    super.key,
    required this.sidePadding,
    required this.onPerfumeTap,
  });

  final double sidePadding;
  final PerfumeTapCallback onPerfumeTap;

  @override
  State<BrandOfDayCard> createState() => _BrandOfDayCardState();
}

class _BrandOfDayCardState extends State<BrandOfDayCard> {
  final HighlightsService _highlights = HighlightsService();

  // En initState y no en build: si no, cada repintado (p. ej. al hacer
  // scroll) volvería a leer Firestore y a llamar a Wikipedia
  late final Future<_BrandOfDayData?> _future = _load();

  // Resumen de Wikipedia. Se pide al conocer la marca; "Reintentar" lo
  // vuelve a pedir
  Future<WikiSummary?>? _summary;

  Future<_BrandOfDayData?> _load() async {
    final BrandHighlight? highlight = await _highlights.getBrandOfDay();
    if (highlight == null) return null;

    // Si falla la fila, la tarjeta sale igual, sin perfumes
    final List<Perfume> perfumes = await _highlights
        .getPerfumesOfBrand(highlight.brand)
        .catchError((Object e) => <Perfume>[]);
    return _BrandOfDayData(highlight, prepareBrandRow(perfumes));
  }

  void _retrySummary(String brand) {
    setState(() => _summary = WikipediaService.instance.summaryFor(brand));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_BrandOfDayData?>(
      future: _future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        // Sin marca del día (o falla Firestore): la tarjeta no ocupa nada
        if (data == null) return const SizedBox.shrink();
        _summary ??= WikipediaService.instance.summaryFor(data.highlight.brand);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            widget.sidePadding,
            0,
            widget.sidePadding,
            20,
          ),
          child: _buildCard(context, data),
        );
      },
    );
  }

  Widget _buildCard(BuildContext context, _BrandOfDayData data) {
    final colors = context.colors;
    final double? fromPrice = lowestPrice(data.perfumes);

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        // Borde morado (tertiary): el color de lo destacado en la app
        side: BorderSide(color: colors.tertiary.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FutureBuilder<WikiSummary?>(
              future: _summary,
              builder: (context, snapshot) {
                final WikiSummary? summary = snapshot.data;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildHeader(context, data, fromPrice),
                          const SizedBox(height: 8),
                          _buildSummary(context, data.highlight.brand, snapshot),
                        ],
                      ),
                    ),
                    if (summary?.thumbnailUrl != null) ...[
                      const SizedBox(width: 12),
                      _buildThumbnail(context, summary!.thumbnailUrl!),
                    ],
                  ],
                );
              },
            ),
            if (data.perfumes.isNotEmpty) ...[
              const SizedBox(height: 12),
              _BrandPerfumeRow(
                perfumes: data.perfumes,
                onTap: widget.onPerfumeTap,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// "MARCA DEL DÍA", el nombre y cuántos perfumes hay (de Firestore).
  Widget _buildHeader(
    BuildContext context,
    _BrandOfDayData data,
    double? fromPrice,
  ) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'MARCA DEL DÍA',
          style: context.text.labelMedium?.copyWith(
            color: colors.tertiary,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          data.highlight.brand,
          style: context.text.titleLarge?.copyWith(
            fontFamily: 'Montserrat',
            fontWeight: FontWeight.w700,
            color: colors.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          [
            '${data.highlight.perfumeCount} perfumes en el catálogo',
            if (fromPrice != null) 'desde ${formatPrice(fromPrice)}',
          ].join(' · '),
          style: context.text.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// El resumen de Wikipedia con sus cuatro estados: cargando, error (con
  /// "Reintentar"), vacío (la marca no tiene artículo) y con datos.
  Widget _buildSummary(
    BuildContext context,
    String brand,
    AsyncSnapshot<WikiSummary?> snapshot,
  ) {
    final TextStyle? muted = context.text.bodyMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    );

    if (snapshot.connectionState != ConnectionState.done) {
      return Row(
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text('Cargando información…', style: muted),
        ],
      );
    }

    if (snapshot.hasError) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text('No se pudo cargar la información', style: muted),
          TextButton(
            onPressed: () => _retrySummary(brand),
            child: const Text('Reintentar'),
          ),
        ],
      );
    }

    final WikiSummary? summary = snapshot.data;
    if (summary == null) {
      return Text('Sin resumen disponible', style: muted);
    }

    final String? pageUrl = summary.pageUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          summary.extract,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodyMedium,
        ),
        // Wikipedia pide citar la fuente (licencia CC BY-SA)
        TextButton(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: pageUrl == null
              ? null
              : () => launchUrl(
                  Uri.parse(pageUrl),
                  mode: LaunchMode.externalApplication,
                ),
          child: const Text('Fuente: Wikipedia'),
        ),
      ],
    );
  }

  Widget _buildThumbnail(BuildContext context, String url) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 80,
        height: 80,
        color: context.brand.photoBackground,
        child: Image.network(
          url,
          fit: BoxFit.contain,
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          // Si la foto no carga, el hueco se queda vacío
          errorBuilder: (context, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Fila horizontal con los perfumes de la marca. No sabe adónde navegar:
/// avisa con [onTap] y decide la pantalla que la usa.
class _BrandPerfumeRow extends StatelessWidget {
  const _BrandPerfumeRow({required this.perfumes, required this.onTap});

  final List<Perfume> perfumes;
  final PerfumeTapCallback onTap;

  static const double _tileWidth = 116;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 168,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: perfumes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) => _buildTile(context, perfumes[index]),
      ),
    );
  }

  Widget _buildTile(BuildContext context, Perfume perfume) {
    return SizedBox(
      width: _tileWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onTap(perfume),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Sin Hero: el mismo perfume puede estar también en la
            // cuadrícula, y dos Hero con la misma etiqueta dan error
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: _tileWidth,
                height: 116,
                padding: const EdgeInsets.all(10),
                color: context.brand.photoBackground,
                child: Image.network(
                  perfume.imageUrl,
                  fit: BoxFit.contain,
                  webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                  errorBuilder: (context, _, _) => Icon(
                    Icons.image_not_supported_outlined,
                    color: context.colors.outline,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              perfume.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
