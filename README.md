# LineDrill

Appli Android (Flutter) pour travailler ses ouvertures d'échecs à partir de ses propres parties Chess.com.

LineDrill importe tes parties, construit l'arbre de tes ouvertures avec ton score ligne par ligne, repère les lignes où tu perds des points, puis t'entraîne dessus en répétition espacée jusqu'à les jouer par réflexe.

## Fonctionnalités prévues (MVP)

1. **Import** des parties Chess.com par pseudo, mois par mois, stockées en local.
2. **Arbre et points faibles** : score par position, filtres couleur / cadence / période, classement des lignes les plus coûteuses.
3. **Répertoire** : un coup de référence par position, aide de l'explorateur Lichess (base maîtres), détection des déviations.
4. **Entraînement** : répétition espacée, mode apprentissage (sans chrono) et mode réflexe (chrono par coup).

Au premier lancement, un exemple avec des parties fictives permet d'essayer sans compte. L'accueil montre ensuite quoi faire maintenant, le point faible le plus coûteux et la progression.

Des rappels d'entraînement existent, désactivés par défaut : seulement après une absence, seulement s'il y a des coups à revoir, et trois au plus. Tout se passe sur le téléphone.

Les réglages permettent de sauvegarder parties, répertoire et révisions dans un fichier, et de les reprendre sur un autre téléphone.

## Stack

Flutter · `chessground` · `dartchess` · `multistockfish` (Stockfish 19) · `fsrs` · `flutter_local_notifications` · `file_picker` · `http` · Riverpod · stockage local en fichiers.

## Statut

Jalons 1 à 3 en place : import Chess.com, arbre navigable avec filtres, lignes faibles, répertoire avec explorateur Lichess et détection des déviations. Jalon 4 : partie corrigée (répertoire puis Stockfish, correction coup par coup) et révisions en répétition espacée (FSRS), en mode apprentissage ou réflexe chronométré.

L'APK est compilé par GitHub Actions à chaque push sur `main` et publié dans les [releases](https://github.com/Nohzoh/LineDrill/releases/latest).

## Lancer

```sh
flutter pub get
flutter test
flutter run
```

## Licence

L'appli embarque [Stockfish](https://stockfishchess.org), sous licence GPLv3, via [multistockfish](https://github.com/lichess-org/dart-multistockfish). Distribuer l'APK implique de distribuer le code de LineDrill sous GPLv3.
