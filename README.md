# Lueur

Une machine à écrire de nuit pour Mac. Une petite lampe glisse sur un rail sous le curseur et n'éclaire que la ligne que tu écris ; le reste du devoir attend dans le noir.

**[Site et téléchargement](https://derka1385.github.io/lueur/)** · [Lueur.zip](https://derka1385.github.io/lueur/Lueur.zip) (macOS 15 ou plus, Apple silicon et Intel)

![Lueur en mode lampe : seule la ligne en cours est éclairée, les passages surlignés brillent en néon.](site/img/01-lampe.webp)

## Ce qu'il y a dedans

- **La lampe.** La ligne en cours reste sur le rail, le texte remonte comme un chariot. `⌘L` agrandit la lumière, puis plein jour, puis retour à la lampe.
- **Six néons.** Double-clic ou clic à deux doigts sur une sélection : gras, italique, et six couleurs de surlignage qui restent allumées dans le noir. Aucun signe de mise en forme à l'écran.
- **Une bibliothèque par matière.** `⌘B` la bibliothèque (brouillons, matières, corbeille), `⌘K` la recherche et toutes les commandes, `⌘⇧L` le plan du devoir.
- **Un fond sonore.** Pluie, blanc doux, brun ou houle, générés en direct. Quand Spotify ou Musique joue, le titre s'affiche en bas à droite, avance sur le rail, et le bruit de fond baisse (`⌘,` pour régler).
- **Prêt à rendre.** `⌘E` exporte en PDF A4, Word, Markdown ou texte brut.

## Installer

1. Télécharge [Lueur.zip](https://derka1385.github.io/lueur/Lueur.zip), ouvre-le, glisse **Lueur** dans Applications.
2. L'app n'est pas signée par Apple : au premier lancement, **Réglages Système › Confidentialité et sécurité › Ouvrir quand même**, ou dans le Terminal :

```bash
xattr -dr com.apple.quarantine /Applications/Lueur.app
```

## Compiler

Il suffit des Command Line Tools (Swift 6.2), pas besoin d'Xcode.

```bash
scripts/build.sh
```

Le script compile pour Apple silicon et Intel, lance l'auto-test (`Lueur --selftest` : balisage, exports, niveaux sonores), dessine l'icône avec l'app elle-même (`Lueur --icon`), et produit `build/Lueur.app` et `site/Lueur.zip`.

## Où sont les devoirs

Dans `~/Library/Application Support/Lueur/bibliotheque.json`, enregistré en continu, avec une copie `.bak` à chaque lancement. Le texte y est stocké en Markdown léger : `# titre`, `## sous-titre`, `**gras**`, `_italique_`, `==surligné==`, `=={r}néon rouge==` (`o` orange, `j` jaune, `v` vert, `m` magenta).

## Le reste

- `Sources/Lueur/` : l'app (SwiftUI + NSTextView).
- `site/` : la page publiée sur GitHub Pages.
- `DESIGN.md`, `design/tokens.json` : la direction artistique.
