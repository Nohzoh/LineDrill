# LineDrill — contexte pour Claude Code

## Projet

Appli Android Flutter d'entraînement aux ouvertures d'échecs, basée sur les parties Chess.com de l'utilisateur.
- Package Android : `io.nohzoh.linedrill`
- Tout en local : pas de serveur, pas de compte.
- UI en français.

## Stack

| Couche | Choix |
| --- | --- |
| Échiquier | `chessground` |
| Règles, PGN, FEN | `dartchess` |
| Stockage | Fichiers dans le dossier privé de l'appli : PGN mensuels bruts, `repertoire.json`, `drill.json`, `settings.json`, `lichess_token.txt`. Pas de SQLite tant que les volumes restent de quelques Ko (`drift` à reconsidérer si besoin) |
| Réseau | `http` |
| Répétition espacée | FSRS (paquet `fsrs`) |
| État | Riverpod |
| Choix de fichier | `file_picker` (sauvegarde) |
| Rappels | `flutter_local_notifications` 22 (la 23 exige le SDK Android 37), alarmes inexactes : pas de permission d'alarme exacte |

## Données Chess.com

- API publique, sans authentification. Envoyer un User-Agent identifiant l'appli (`LineDrill`), sans email.
- Liste des mois : `GET https://api.chess.com/pub/player/{pseudo}/games/archives`
- Parties d'un mois en PGN : `GET https://api.chess.com/pub/player/{pseudo}/games/{AAAA}/{MM}/pgn`
- Tags utiles : `White`, `Black`, `Result`, `TimeControl` (`60`, `180+2`…), `WhiteElo`, `BlackElo`, `Termination`, `ECOUrl`, `Link`, `UTCDate`.
- Ignorer les variantes non standard (tag `Variant`).
- Cadence : temps estimé = base + 40 × incrément ; < 180 s bullet, < 600 s blitz, sinon rapide.

## Explorateur Lichess

- `https://explorer.lichess.ovh/masters` (maîtres) et `/lichess` (bullet + blitz, tranches 1000 à 1600, soit 1000–1799 Elo).
- Exige un jeton personnel (`Authorization: Bearer`), créé sans permission sur https://lichess.org/account/oauth/token/create ; saisi dans Réglages.

## Moteur (partie corrigée)

- Stockfish 19 via `multistockfish` (Lichess), saveur `light` : réseau NNUE ~1 Mo embarqué, rien à télécharger. Android et iOS seulement.
- **Licence : Stockfish est sous GPLv3.** Distribuer l'APK oblige à distribuer le code de l'appli sous GPLv3.
- `lib/engine/chess_engine.dart` : interface `ChessEngine` + `UciEngine` (file d'analyses, MultiPV, mats convertis par `mateScore`). `stockfish_engine.dart` : branchement sur multistockfish.
- Roque : Stockfish parle `e1g1`, dartchess/chessground peuvent utiliser `e1h1` → toujours passer par `engineMove()` / `normalizeMove` et comparer les coups en SAN.
- Jugement d'un coup (`judgeMove`, `lib/core/training.dart`) : perte de chances de gain (courbe Lichess), seuils 0,1 imprécision, 0,2 erreur, 0,3 gaffe. Erreur et gaffe mettent la partie en pause (rejouer ou continuer).
- Explications (`lib/core/explain.dart`, `explainMove`) : à partir des lignes du moteur (`EngineLine.pv`), motifs reconnus — mat subi ou raté, bilan matériel au bout de la suite (échanges identiques annulés), pièce laissée en prise (« que tu viens de jouer » / « était attaquée »), fourchette, roque perdu — sinon évolution de l'évaluation. Une perte ou un gain de matériel n'est annoncé que si l'évaluation le confirme (sinon : échange coupé en plein milieu). UI : carte de correction (flèche rouge = réponse adverse, verte = meilleur coup) et « Pourquoi ? » sous le verdict pour les imprécisions.
- Partie (`lib/app/play_controller.dart`) : mes coups sont jugés contre mon répertoire tant qu'il couvre la position, puis par Stockfish ; l'adversaire joue les réponses de mes vraies parties tant que la position y figure, puis Stockfish à son niveau (`OpponentLevel` : profondeur + choix pondéré parmi les MultiPV).
- Tests avec un vrai Stockfish de bureau : `LINEDRILL_STOCKFISH=chemin/stockfish flutter test` (ignorés sinon). Pour le compiler depuis les sources du plugin : copier `multistockfish_light/ios/.../StockfishLight/src` et le `.nnue`, fournir `sfio::in()/out()` (std::cin/std::cout) et un `scripts/net.sh` vide, puis `make build ARCH=x86-64`.

## Règles de l'arbre

- Ne stocker que les 16 premiers demi-coups de chaque partie.
- Indexer les positions par FEN sans les compteurs de coups (4 premiers champs) pour fusionner les transpositions.
- Score du point de vue de l'utilisateur : 1 victoire, 0,5 nulle, 0 défaite.
- Ligne faible : coût = (score moyen de l'arbre filtré − score) × nombre de parties, minimum 10 parties. La référence est la moyenne et non 50 %, sinon 1.e4 (658 parties à 48 %) arrive en tête.
- Une suite quasi forcée est raccourcie (1.e4 g6 plutôt que 1.e4 g6 2.Nf3) ; une sous-ligne n'est gardée que si elle est au moins 5 points plus basse que sa ligne parente retenue (`lib/core/weak_lines.dart`).
- Rapport en console : `dart run tool/weak_lines_report.dart <pgn> <pseudo>`.

## Jalons

1. Import et arbre navigable avec scores, filtres couleur et cadence.
2. Lignes faibles classées + liens vers les parties.
3. Répertoire : coups de référence, explorateur Lichess, détection des déviations. Un coup de référence par position (FEN) et par couleur ; une partie compte comme « suivie » jusqu'à sa première déviation (`lib/core/repertoire.dart`).
4. Entraînement : partie corrigée (onglet Jouer) et révisions (onglet Répertoire).
   - Une carte FSRS (paquet `fsrs`) par coup de référence, stockée dans `drill.json` (`lib/core/drill.dart`). File du jour : en retard d'abord, puis nouvelles, les coups les plus souvent manqués dans mes parties en tête ; 20 par séance.
   - Apprentissage : pas de chrono, après une erreur il faut jouer le bon coup (sans nouvelle note). Réflexe : 3 s par coup ; dépassé = raté, moins de 1,5 s = « facile ».
   - Séance : `lib/app/drill_controller.dart`, écran `lib/ui/drill_screen.dart`.
5. Préparation automatique du répertoire (`lib/core/repertoire_builder.dart`, `lib/app/builder_controller.dart`, `lib/ui/builder_screen.dart`, bouton dans l'onglet Répertoire) : parcours en largeur de l'arbre filtré ; dans chaque position atteinte ≥ 3 fois où c'est à moi de jouer, mon coup le plus joué est jugé par `judgeMove` → gardé (bon), « à vérifier » (imprécision, ou erreur qui laisse encore ≥ +2), « corrigé » (erreur/gaffe → meilleur coup). Réponses adverses suivies si ≥ 3 parties ; profondeur max 14 demi-coups ; une ligne corrigée par un coup jamais joué s'arrête. Rien n'est enregistré sans validation ; les propositions qui diffèrent d'un coup de référence existant sont décochées par défaut. Rapport console : `dart run tool/build_repertoire_report.dart <pgn> <pseudo> <stockfish> [white|black]` (~30 s par couleur sur octobre).

## Accueil, exemple et rappels

- Premier lancement : `WelcomeScreen` (pseudo, ou exemple). Ensuite `HomeShell` s'ouvre sur l'onglet Accueil (`home_view`) : une seule action à faire (`trainingStatusProvider`), la ligne la plus coûteuse toutes couleurs confondues (`worstLineProvider`), les résultats, la part de coups acquis (`DrillDeck.isMastered` : 7 jours ou plus entre deux révisions).
- Mode exemple (`exampleProvider`) : parties fictives de `assets/example.pgn`, générées par `dart run tool/build_example.dart`. Il vit dans le sous-dossier `example/`, recréé à chaque ouverture. Tout stockage doit passer par `dataDirProvider`, jamais par `appDirProvider`, sinon l'exemple écrirait dans les vraies données.
- Rappels : `planReminders` (`lib/core/reminders.dart`, Dart pur) calcule à l'avance les rappels d'une absence, car les dates de révision sont déjà connues. `lib/app/reminders.dart` les programme. Recalculés à l'ouverture, à la mise en arrière-plan et à chaque changement de réglage (clé `reminders`).
- Règles à garder : désactivés par défaut, proposés une seule fois après une première séance, au moins 3 coups à revoir, 3 rappels au plus puis silence, jamais la réponse dans le texte, jamais en mode exemple. Pas de série de jours à ne pas casser ni de message culpabilisant.

## Sauvegarde

- Un seul fichier JSON (`Backup`, `lib/data/backup.dart`) : PGN bruts, répertoire, révisions, réglages. Jamais le jeton Lichess. Le champ `format` ne dépend pas du nom de l'appli : une sauvegarde se reprend dans une autre installation, même renommée. Monter `_version` si un champ change de sens.
- `Backup.decode` vérifie tout le fichier avant que `restore` ne remplace quoi que ce soit. Un nouveau fichier de données doit y être ajouté, sauf si c'est un cache.
- `lib/app/backup.dart` : choix du fichier (`file_picker`, à remplacer en test par `backupFilesProvider`) et rechargement. Les rappels repris redemandent l'autorisation Android. Accès : Réglages, et « Reprendre une sauvegarde » au premier lancement.

## Données de référence (octobre 2026, pseudo Lappeau)

Pour valider les jalons 1 et 2 : 1 322 parties, toutes en bullet 1+0, score global 50,6 % (Blancs 48,5 %, Noirs 52,6 %).
Lignes faibles attendues :

| Couleur | Ligne | Parties | Score |
| --- | --- | --- | --- |
| Blancs | 1.e4 g6 | 26 | 25 % |
| Blancs | 1.e4 d5 2.exd5 Qxd5 3.Nc3 Qe6+ / Qe5+ | 25 | 32 % |
| Blancs | 1.e4 d5 2.exd5 Qxd5 3.Nc3 Qd8 | 35 | 40 % |
| Blancs | 1.e4 c6 | 50 | 41 % |
| Blancs | 1.e4 e5 2.Nf3 Nc6 3.d4 Nf6 | 37 | 45 % |
| Noirs | 1.e4 d5 2.exd5 Qxd5 3.Nc3 Qa5 4.d4 c6 | 27 | 35 % |
| Noirs | 1.d4 d5 2.e3 | 21 | 38 % |

## Code

- `lib/core/` : modèle et logique pure (`game_record`, `pgn_import`, `opening_tree`, `weak_lines`, `repertoire`).
- `lib/data/` : client Chess.com, stockage des PGN, service d'import, client explorateur Lichess, stockage du répertoire et du jeton.
- `lib/app/providers.dart` : providers Riverpod. `lib/app/board_style.dart` : apparence de l'échiquier (par défaut vert + pièces Staunty, proche de Chess.com ; jeux de pièces libres de chessground uniquement, ne pas copier les pièces propriétaires de Chess.com), stockée dans `settings.json` (clé `board`). Couleur et niveau de la partie corrigée : `playSetupProvider`, clé `play`.
- `lib/ui/` : `welcome_screen` (premier lancement), `home_shell` (filtres + onglets Accueil / Arbre / Points faibles / Répertoire / Jouer), `home_view` (accueil), `theme`, `play_view` (partie corrigée), `builder_screen` (préparation automatique), `explanation_view` (explications partagées), `tree_view` (étoile = coup de référence), `weak_lines_view`, `repertoire_view`, `explorer_sheet`, `games_sheet` (parties d'une ligne, liens Chess.com), `import_screen`, `settings_screen`, `backup_actions` (sauvegarder, restaurer).
- Tests widget : remplacer `reminderSchedulerProvider` si le test active les rappels ; attendre avec des `pump` et non `pumpAndSettle` tant qu'un indicateur de chargement tourne (`test/welcome_test.dart`). Le dossier de l'appli est remplacé par un dossier temporaire (`appDirProvider`) ; laisser finir les entrées-sorties avec `tester.runAsync` avant `pumpAndSettle`. Ne pas attendre une méthode de notifier qui fait `await future` à l'intérieur de `runAsync` (blocage) : la lancer avec `unawaited` puis faire avancer les zones.
- Test sur données réelles : `LINEDRILL_REF_PGN=chemin/du/pgn flutter test` (ignoré sinon). L'arbre fusionne les transpositions, donc certains comptes dépassent ceux du tableau ci-dessus (ex. Noirs 4.d4 c6 : 30 parties, 42 %).

## Conventions

- Logique métier (import, parsing, arbre, planification) en Dart pur, testée avec `flutter test`, séparée de l'UI.
- Messages de commit en anglais.
- CI : Flutter figé sur 3.47.9 dans `.github/workflows/build-apk.yml` (même version qu’en local). Flutter 3.50 déclare `package:flutter/material.dart` obsolète au profit de `package:material_ui` : migration à faire en montant la version.
