import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/drill_controller.dart';
import '../app/providers.dart';
import '../app/reminders.dart';
import '../core/game_record.dart';
import 'home_view.dart';
import 'import_screen.dart';
import 'play_view.dart';
import 'repertoire_view.dart';
import 'settings_screen.dart';
import 'tree_view.dart';
import 'weak_lines_view.dart';

/// Onglets de l'écran principal.
enum HomeTab { home, tree, weakLines, repertoire, play }

/// Écran principal : onglets Accueil, Arbre, Points faibles, Répertoire, Jouer.
///
/// Les filtres couleur et cadence sont communs aux trois onglets du milieu.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  HomeTab _tab = HomeTab.home;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        // L'appli a pu rester ouverte plusieurs jours : ce qui est à revoir a changé.
        ref.invalidate(dueProvider);
        ref.invalidate(trainingStatusProvider);
      },
      onHide: _updateReminders,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateReminders());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Un rappel manqué n'est jamais une raison de gêner l'utilisateur.
  Future<void> _updateReminders() async {
    try {
      await ref.read(remindersProvider.notifier).reschedule();
    } catch (e) {
      debugPrint('Rappels non programmés : $e');
    }
  }

  void _open(HomeTab tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    final gamesState = ref.watch(gamesProvider).value;
    final line = ref.watch(lineProvider);

    return PopScope(
      canPop: _tab == HomeTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tab == HomeTab.tree && line.isNotEmpty) {
          ref.read(lineProvider.notifier).set(line.sublist(0, line.length - 1));
        } else {
          _open(HomeTab.home);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('LineDrill'),
          actions: [
            if (!ref.watch(exampleProvider))
              IconButton(
                tooltip: 'Importer',
                icon: const Icon(Icons.sync),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ImportScreen(initialUsername: gamesState?.username),
                )),
              ),
            IconButton(
              tooltip: 'Réglages',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_tab != HomeTab.home && _tab != HomeTab.play) const _Filters(),
            Expanded(
              child: IndexedStack(
                index: _tab.index,
                children: [
                  HomeView(
                    onOpenTree: () => _open(HomeTab.tree),
                    onPlay: () => _open(HomeTab.play),
                  ),
                  const TreeView(),
                  WeakLinesView(onOpenInTree: () => _open(HomeTab.tree)),
                  RepertoireView(onOpenInTree: () => _open(HomeTab.tree)),
                  const PlayView(),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab.index,
          onDestinationSelected: (i) => _open(HomeTab.values[i]),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Accueil'),
            NavigationDestination(icon: Icon(Icons.account_tree_outlined), label: 'Arbre'),
            NavigationDestination(icon: Icon(Icons.trending_down), label: 'Points faibles'),
            NavigationDestination(icon: Icon(Icons.star_outline), label: 'Répertoire'),
            NavigationDestination(icon: Icon(Icons.sports_esports_outlined), label: 'Jouer'),
          ],
        ),
      ),
    );
  }
}

class _Filters extends ConsumerWidget {
  const _Filters();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(filterProvider);
    final games = ref.watch(gamesProvider).value?.games ?? const [];
    final classes = {for (final g in games) g.timeClass}.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final notifier = ref.read(filterProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<Side>(
              segments: const [
                ButtonSegment(value: Side.white, label: Text('Blancs')),
                ButtonSegment(value: Side.black, label: Text('Noirs')),
              ],
              selected: {filter.color},
              onSelectionChanged: (s) => notifier.setColor(s.first),
            ),
            if (classes.length > 1)
              for (final TimeClass c in classes)
                FilterChip(
                  label: Text(c.label),
                  selected: filter.timeClasses.contains(c),
                  onSelected: (_) => notifier.toggleTimeClass(c),
                ),
          ],
        ),
      ),
    );
  }
}
