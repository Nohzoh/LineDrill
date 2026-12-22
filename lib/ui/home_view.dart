import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/board_style.dart';
import '../app/drill_controller.dart';
import '../app/providers.dart';
import '../core/drill.dart';
import '../core/reminders.dart';
import 'builder_screen.dart';
import 'drill_screen.dart';
import 'format.dart';

String _colorName(Side color) => color == Side.white ? 'Blancs' : 'Noirs';

/// Accueil : quoi faire maintenant, mon point faible, où j'en suis.
class HomeView extends ConsumerWidget {
  const HomeView({super.key, required this.onOpenTree, required this.onPlay});

  /// Appelé après avoir placé l'arbre sur une ligne.
  final VoidCallback onOpenTree;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(trainingStatusProvider);
    if (status == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        if (ref.watch(exampleProvider)) const _ExampleBanner(),
        _NextStep(status: status, onPlay: onPlay),
        _WorstLineCard(onOpenTree: onOpenTree),
        const _ResultsCard(),
        if (status.total > 0) _ProgressCard(status: status),
      ],
    );
  }
}

class _ExampleBanner extends ConsumerWidget {
  const _ExampleBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 0, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Exemple avec des parties fictives',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          TextButton(
            onPressed: ref.read(exampleProvider.notifier).close,
            child: const Text('Utiliser mes parties'),
          ),
        ],
      ),
    );
  }
}

/// La seule chose à faire maintenant, avec son bouton.
class _NextStep extends ConsumerWidget {
  const _NextStep({required this.status, required this.onPlay});

  final TrainingStatus status;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final due = status.dueTotal;

    void train(Side color) {
      ref.read(filterProvider.notifier).setColor(color);
      openDrill(context, ref, DrillMode.learning);
    }

    final String title;
    final String text;
    final List<Widget> actions;
    if (status.total == 0) {
      title = 'Prépare ton répertoire';
      text = 'LineDrill reprend les coups que tu joues le plus, Stockfish corrige les erreurs, '
          'et tu révises le résultat. Compte une à deux minutes.';
      actions = [
        FilledButton(
          onPressed: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BuilderScreen())),
          child: const Text('Préparer mon répertoire'),
        ),
      ];
    } else if (due > 0) {
      title = due == 1 ? '1 coup à revoir' : '$due coups à revoir';
      final colors = [for (final c in Side.values) if (status.due[c]! > 0) c]
        ..sort((a, b) => status.due[b]!.compareTo(status.due[a]!));
      // Une séance se fait avec une seule couleur : la durée est celle de la plus longue.
      text = 'Environ ${sessionMinutes(status.due[colors.first]!)} min par séance. '
          'Ceux que tu rates reviennent plus souvent.';
      actions = [
        for (final (i, color) in colors.indexed)
          (i == 0 ? FilledButton.new : FilledButton.tonal)(
            onPressed: () => train(color),
            child: Text('${_colorName(color)} · ${status.due[color]}'),
          ),
      ];
    } else {
      title = 'Tout est à jour';
      final next = status.next;
      text = [
        if (next != null)
          'Prochaine révision ${relativeDay(next.toLocal(), ref.watch(clockProvider)())}.',
        'D\'ici là, teste tes ouvertures contre Stockfish.',
      ].join(' ');
      actions = [FilledButton(onPressed: onPlay, child: const Text('Jouer une partie corrigée'))];
    }

    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(text, style: TextStyle(color: scheme.onPrimaryContainer)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _WorstLineCard extends ConsumerWidget {
  const _WorstLineCard({required this.onOpenTree});

  final VoidCallback onOpenTree;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final worst = ref.watch(worstLineProvider);
    final theme = Theme.of(context);
    if (worst == null) {
      return const _Section(
        title: 'Ton point faible',
        child: Text('Pas encore assez de parties pour en trouver un : il faut au moins 10 parties '
            'dans une même ligne. Importe plus de mois avec le bouton en haut de l\'écran.'),
      );
    }
    final (:color, :line, :tree) = worst;
    final style = ref.watch(boardStyleProvider).value ?? const BoardStyle();
    final stats = line.stats;
    return _Section(
      title: 'Ton point faible',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: StaticChessboard(
                  size: 112,
                  orientation: color,
                  fen: tree.follow(line.line)!.position.fen,
                  lastMove: stats.move,
                  settings: style.thumbnailSettings,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(lineLabel(line.line), style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Text(
                      percent(stats.score),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: scoreColor(context, stats.score),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'sur ${stats.count} parties, contre ${percent(tree.score)} '
                      'en moyenne avec les ${_colorName(color)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                ref.read(filterProvider.notifier).setColor(color);
                ref.read(lineProvider.notifier).set(line.line);
                onOpenTree();
              },
              child: const Text('Voir la position'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultsCard extends ConsumerWidget {
  const _ResultsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Section(
      title: 'Tes résultats',
      child: Column(
        children: [
          for (final color in Side.values)
            if (ref.watch(fullTreeProvider(color)) case final tree? when tree.games.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    SizedBox(width: 60, child: Text(_colorName(color))),
                    Expanded(child: _Bar(value: tree.score, color: scoreColor(context, tree.score))),
                    SizedBox(
                      width: 52,
                      child: Text(
                        percent(tree.score),
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    SizedBox(
                      width: 88,
                      child: Text(
                        '${tree.games.length} parties',
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.status});

  final TrainingStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Section(
      title: 'Ta progression',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Bar(value: status.mastered / status.total, color: scheme.primary),
          const SizedBox(height: 8),
          Text('${status.mastered} ${status.mastered > 1 ? 'coups acquis' : 'coup acquis'} sur ${status.total}'),
          Text(
            'Un coup est acquis quand tu n\'as plus besoin de le revoir avant une semaine.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: value,
        minHeight: 8,
        borderRadius: BorderRadius.circular(4),
        color: color,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      );
}
