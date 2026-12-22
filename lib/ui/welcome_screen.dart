import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/board_style.dart';
import '../app/providers.dart';
import 'backup_actions.dart';

/// Premier lancement : à quoi sert l'appli, puis le pseudo ou l'exemple.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key, this.initialUsername});

  final String? initialUsername;

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  late final _username = TextEditingController(text: widget.initialUsername);
  bool _busy = false;
  bool _importing = false;
  double? _progress;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = _importing = false);
    }
  }

  Future<void> _import() async {
    final name = _username.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Saisis ton pseudo Chess.com.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _importing = true);
    await _run(() async {
      await ref.read(gamesProvider.notifier).sync(
        name,
        onProgress: (done, total) {
          if (mounted) setState(() => _progress = total == 0 ? 1 : done / total);
        },
      );
      // S'il y a des parties, l'accueil a déjà remplacé cet écran.
      if (mounted && (ref.read(gamesProvider).value?.games.isEmpty ?? true)) {
        setState(() => _error = 'Aucune partie classique trouvée pour ce pseudo.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              children: [
                const _Preview(),
                const SizedBox(height: 28),
                Text(
                  'Travaille les ouvertures que tu joues vraiment',
                  style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.15),
                ),
                const SizedBox(height: 12),
                Text(
                  'LineDrill lit tes parties Chess.com, repère les débuts où tu perds des points, '
                  'puis te les fait réviser jusqu\'à les jouer sans hésiter.',
                  style: theme.textTheme.bodyLarge?.copyWith(color: muted),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _username,
                  enabled: !_busy,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _import(),
                  decoration: InputDecoration(
                    labelText: 'Ton pseudo Chess.com',
                    errorText: _error,
                    errorMaxLines: 3,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy ? null : _import,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: Text(_importing ? 'Lecture de tes parties…' : 'Trouver mes points faibles'),
                ),
                if (_busy)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(value: _progress),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton(
                      onPressed: () => _run(ref.read(exampleProvider.notifier).open),
                      child: const Text('Voir un exemple sans compte'),
                    ),
                  ),
                if (!_busy)
                  TextButton(
                    onPressed: () => restoreBackup(context, ref),
                    child: const Text('Reprendre une sauvegarde'),
                  ),
                const SizedBox(height: 16),
                Text(
                  'Pas de mot de passe : tes parties sont publiques, et elles restent sur ton téléphone. '
                  'LineDrill n\'est pas affilié à Chess.com.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ce que l'appli va montrer : une position et son score.
class _Preview extends StatelessWidget {
  const _Preview();

  // Position après 1.e4 c6 2.d4 d5 3.e5.
  static const _fen = 'rnbqkbnr/pp2pppp/2p5/3pP3/3P4/8/PPP2PPP/RNBQKBNR b KQkq - 0 3';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: StaticChessboard(
              size: 132,
              orientation: Side.white,
              fen: _fen,
              lastMove: NormalMove.fromUci('e4e5'),
              settings: const BoardStyle().thumbnailSettings,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Exemple', style: theme.textTheme.labelMedium),
                const SizedBox(height: 4),
                Text('1. e4 c6 2. d4 d5 3. e5', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                Text(
                  '27 %',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text('de réussite sur 11 parties', style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
