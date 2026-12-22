import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/providers.dart';
import 'ui/home_shell.dart';
import 'ui/theme.dart';
import 'ui/welcome_screen.dart';

void main() {
  runApp(const ProviderScope(child: LineDrillApp()));
}

class LineDrillApp extends StatelessWidget {
  const LineDrillApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LineDrill',
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: const _Home(),
    );
  }
}

/// Écran de bienvenue tant qu'aucune partie n'est stockée, accueil ensuite.
class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final games = ref.watch(gamesProvider);
    return games.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Erreur : $e'))),
      data: (state) => state.games.isEmpty
          ? WelcomeScreen(initialUsername: state.username)
          : const HomeShell(),
    );
  }
}
