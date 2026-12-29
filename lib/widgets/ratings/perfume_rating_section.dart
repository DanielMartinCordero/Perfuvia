import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/perfume_rating.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/ratings_service.dart';
import '../../theme/theme_context.dart';
import '../../utils/app_snackbar.dart';

/// Valoración de un perfume en su detalle: media, nº de votos y 5 estrellas
/// para votar. Mi voto sale marcado; tocar otra vez la misma estrella lo
/// quita.
///
/// La media y mi voto se escuchan en Firestore (se actualizan solos); el
/// voto se envía a la API. Mientras se envía, las estrellas se desactivan.
class PerfumeRatingSection extends StatefulWidget {
  final String perfumeId;

  const PerfumeRatingSection({super.key, required this.perfumeId});

  @override
  State<PerfumeRatingSection> createState() => _PerfumeRatingSectionState();
}

class _PerfumeRatingSectionState extends State<PerfumeRatingSection> {
  final RatingsService _service = RatingsService();

  // Se crean en initState (y al pulsar "Reintentar"), no en build, que se
  // repite: si no, cada repintado abriría una escucha nueva.
  late Stream<PerfumeRating> _ratingStream;
  late Stream<int?> _myVoteStream;

  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _ratingStream = _service.watchRating(widget.perfumeId);
    _myVoteStream = _service.watchMyVote(widget.perfumeId);
  }

  Future<void> _onStarTap(int stars, int? myVote) async {
    // Invitado: mismo trato que el corazón de la lista de deseos, con un
    // botón directo para crear la cuenta.
    if (!AuthService().isRegistered) {
      AppSnackBar.info(
        context,
        'Crea una cuenta para valorar perfumes',
        action: SnackBarAction(
          label: 'Crear cuenta',
          onPressed: () => context.push(AppRoutes.register),
        ),
      );
      return;
    }

    // Se guarda antes del await: después el context puede no valer.
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSending = true);
    try {
      if (stars == myVote) {
        await _service.removeVote(widget.perfumeId);
        AppSnackBar.infoOn(messenger, 'Has quitado tu valoración');
      } else {
        await _service.vote(widget.perfumeId, stars);
        AppSnackBar.successOn(
          messenger,
          'Has valorado este perfume con $stars ${stars == 1 ? 'estrella' : 'estrellas'}',
        );
      }
    } on ApiException catch (e) {
      AppSnackBar.errorOn(messenger, e.message);
    } catch (e) {
      debugPrint('Error al votar: $e');
      AppSnackBar.errorOn(messenger, 'No se pudo guardar tu valoración');
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Valoraciones',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          StreamBuilder<PerfumeRating>(
            stream: _ratingStream,
            builder: (context, ratingSnap) {
              if (ratingSnap.hasError) {
                // En la consola sale el motivo (p. ej. permission-denied si
                // las reglas de /ratings aún no están desplegadas).
                debugPrint('Error al leer la valoración: ${ratingSnap.error}');
                return _buildError();
              }
              if (!ratingSnap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              return StreamBuilder<int?>(
                stream: _myVoteStream,
                builder: (context, voteSnap) =>
                    _buildContent(ratingSnap.data!, voteSnap.data),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildContent(PerfumeRating rating, int? myVote) {
    final Color starColor = context.colors.tertiary;
    // Con menos de minVotesToShow votos no se enseña ni la media ni el
    // número (2 o 3 votos no son una media fiable).
    final String summary = rating.hasEnoughVotes
        // Coma decimal, como se escribe en español
        ? '${rating.average.toStringAsFixed(1).replaceAll('.', ',')} de 5 · '
            '${rating.count} votos'
        : 'Aún hay pocas valoraciones. La media se mostrará cuando haya '
            'al menos ${PerfumeRating.minVotesToShow}.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(summary, style: context.text.bodyMedium),
        const SizedBox(height: 4),
        Row(
          children: [
            for (int i = 1; i <= 5; i++)
              IconButton(
                tooltip: i == myVote
                    ? 'Quitar mi valoración'
                    : 'Valorar con $i ${i == 1 ? 'estrella' : 'estrellas'}',
                onPressed: _isSending ? null : () => _onStarTap(i, myVote),
                icon: Icon(
                  myVote != null && i <= myVote ? Icons.star : Icons.star_border,
                  color: _isSending ? context.colors.outline : starColor,
                ),
              ),
            if (_isSending)
              const Padding(
                padding: EdgeInsets.only(left: 8),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
          ],
        ),
        if (myVote != null)
          Text(
            'Tu voto: $myVote. Toca la misma estrella para quitarlo.',
            style: context.text.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _buildError() {
    return Row(
      children: [
        Expanded(
          child: Text(
            'No se pudieron cargar las valoraciones.',
            style: TextStyle(color: context.colors.error),
          ),
        ),
        TextButton(
          onPressed: () => setState(_listen),
          child: const Text('Reintentar'),
        ),
      ],
    );
  }
}
