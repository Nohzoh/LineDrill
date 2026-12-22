import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/board_style.dart';
import '../app/providers.dart';
import '../app/reminders.dart';
import '../core/reminders.dart';
import 'backup_actions.dart';
import 'drill_screen.dart';
import 'format.dart';

/// Page de création d'un jeton Lichess, sans permission cochée.
final _tokenUrl = Uri.parse('https://lichess.org/account/oauth/token/create?description=LineDrill');

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _token = TextEditingController();
  bool _loaded = false;
  bool _obscure = true;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await ref.read(lichessTokenProvider.notifier).set(_token.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_token.text.trim().isEmpty ? 'Jeton supprimé' : 'Jeton enregistré')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final token = ref.watch(lichessTokenProvider);
    if (!_loaded && token.hasValue) {
      _token.text = token.value ?? '';
      _loaded = true;
    }
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (!ref.watch(exampleProvider)) ...[
            const _RemindersSection(),
            const SizedBox(height: 32),
          ],
          const _BoardSection(),
          const SizedBox(height: 32),
          Text('Explorateur Lichess', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'L\'explorateur d\'ouvertures Lichess demande un jeton personnel. '
            'Crée-le sur lichess.org sans cocher aucune permission, puis colle-le ici. '
            'Il reste stocké sur ton téléphone.',
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(_tokenUrl, mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Créer un jeton sur lichess.org'),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _token,
            obscureText: _obscure,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Jeton Lichess',
              hintText: 'lip_…',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Afficher' : 'Masquer',
                icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Enregistrer')),
          if (!ref.watch(exampleProvider)) ...[
            const SizedBox(height: 32),
            const _BackupSection(),
          ],
        ],
      ),
    );
  }
}

/// Rappels d'entraînement : activés ou non, délai et heure.
class _RemindersSection extends ConsumerWidget {
  const _RemindersSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(remindersProvider).value ?? const ReminderSettings();
    final notifier = ref.read(remindersProvider.notifier);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Rappels d\'entraînement', style: theme.textTheme.titleMedium),
          subtitle: const Text('Quand tu n\'es pas venu depuis un moment et que des coups sont à revoir. '
              'Trois au plus, puis plus rien jusqu\'à ton retour.'),
          value: settings.enabled,
          onChanged: (on) => on ? enableReminders(context, ref) : notifier.disable(),
        ),
        if (settings.enabled) ...[
          const SizedBox(height: 8),
          SegmentedButton<ReminderPace>(
            segments: [
              for (final p in ReminderPace.values) ButtonSegment(value: p, label: Text(p.label)),
            ],
            selected: {settings.pace},
            onSelectionChanged: (s) => notifier.setPace(s.first),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Heure'),
            subtitle: const Text('À quelques minutes près'),
            trailing: Text(hourLabel(settings.minuteOfDay), style: theme.textTheme.titleMedium),
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: settings.minuteOfDay ~/ 60, minute: settings.minuteOfDay % 60),
              );
              if (picked != null) await notifier.setMinuteOfDay(picked.hour * 60 + picked.minute);
            },
          ),
        ],
      ],
    );
  }
}

/// Sauvegarde dans un fichier, et reprise d'une sauvegarde.
class _BackupSection extends ConsumerWidget {
  const _BackupSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sauvegarde', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          'Un fichier avec tes parties, ton répertoire, tes révisions et tes réglages, '
          'pour changer de téléphone sans rien perdre. Le jeton Lichess n\'y est pas.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            FilledButton.tonal(
              onPressed: () => saveBackup(context, ref),
              child: const Text('Sauvegarder'),
            ),
            OutlinedButton(
              onPressed: () => restoreBackup(context, ref),
              child: const Text('Restaurer'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Choix des couleurs de l'échiquier et des pièces, avec un aperçu.
class _BoardSection extends ConsumerWidget {
  const _BoardSection();

  // Position d'aperçu : 1.e4 e5 2.Nf3 Nc6 3.d4.
  static const _fen = 'r1bqkbnr/pppp1ppp/2n5/4p3/3PP3/5N2/PPP2PPP/RNBQKB1R b KQkq - 0 3';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(boardStyleProvider).value ?? const BoardStyle();
    final notifier = ref.read(boardStyleProvider.notifier);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Échiquier', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        Center(
          child: StaticChessboard(
            size: 240,
            orientation: Side.white,
            fen: _fen,
            lastMove: NormalMove.fromUci('d2d4'),
            settings: style.settings,
          ),
        ),
        const SizedBox(height: 16),
        Text('Couleurs', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final t in BoardTheme.values)
              ChoiceChip(
                label: Text(t.label),
                selected: style.theme == t,
                onSelected: (_) => notifier.set(style.copyWith(theme: t)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Pièces', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final p in PieceStyle.values)
              ChoiceChip(
                label: Text(p.label),
                selected: style.pieces == p,
                onSelected: (_) => notifier.set(style.copyWith(pieces: p)),
              ),
          ],
        ),
      ],
    );
  }
}
