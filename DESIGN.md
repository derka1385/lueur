# Lueur

Lueur est une machine à écrire de nuit pour Mac. Une petite lampe glisse sur un rail sous le curseur et éclaire seulement la ligne qu'on écrit ; le reste du devoir attend dans le noir. Derrière ce calme vivent une bibliothèque rangée par matière, le surlignage, la relecture du devoir entier et l'export, que l'on fait apparaître au clavier.

Tout ce système sort de l'app telle qu'elle est construite (SwiftUI, `Light.swift`, `Markup.swift`, `Panels.swift`). Les valeurs sont celles du code.

## Le principe : une seule chose éclairée

1. **Une seule lumière à la fois.** Le cône de la lampe est la seule zone pleinement lisible en mode écriture. Les passages surlignés gardent leur propre lueur, et c'est tout.
2. **Rien d'affiché qu'on n'a pas demandé.** L'interface se montre par raccourci et se referme avec Esc. Seuls restent visibles le compteur de mots (en bas à gauche) et la poignée ⌘K (en bas au centre).
3. **Le papier ne bouge pas, la lumière bouge.** La ligne en cours est toujours posée sur le rail ; c'est le texte qui remonte, comme le chariot d'une machine.

## Voix

Français, tutoiement, phrases courtes. Les commandes disent ce qu'elles font, les vides expliquent comment les remplir.

| Situation | Texte de l'app |
| --- | --- |
| Accueil | « Ici, une seule chose est éclairée : la ligne que tu écris. » |
| Commande | « Agrandir la lumière », sous-titre « voir plus haut sans quitter la nuit » |
| Matière vide | « Vide. Commencer un devoir ici » |
| Plan vide | « Rien de surligné. Sélectionne un passage, puis ⌘⇧H. » |
| Erreur | « non enregistré » en `braise`, en bas à droite |
| Destruction | « Vider la corbeille ? Cette action est irréversible. » |

Pas d'exclamation, pas d'emoji, pas de « super ». Le ton est celui d'une lampe de bureau : présent, discret.

## Fondations visuelles

### Le noir

`nuit` (#000) est le fond. Hors du cône, le texte est recouvert d'un noir à `obscurite` 0.965 : le mélange se fait en espace linéaire, donc 0.9 laisserait le texte nettement visible. C'est justement ce que fait la **grande lampe** (⌘L une fois) : le cône grandit de `portee-grande` (×2,7) et le noir descend à `obscurite-grande` 0.9, si bien qu'on devine tout le devoir sans quitter la nuit. ⌘L une deuxième fois : plein jour, le noir disparaît. Une troisième : retour à la lampe. Les panneaux (`panneau`) et les cartes (`carte`) ne sont qu'à peine plus clairs que le noir : on les distingue par un `filet` de 1 px, pas par une ombre.

### L'encre

Une seule famille, `machine` (Courier), partout : dans le texte, les panneaux, la palette, l'export. C'est l'objet du monde de l'app (la machine à écrire), pas un costume « technique ». À l'écran le corps fait 17 px sur un interligne fixe de 34 px, et chaque glyphe reçoit un léger contour (-1.4) pour lire comme une frappe et non comme un trait de plume. Titres et gras passent en Courier Bold ; l'italique en Courier Oblique.

### La lampe

Une pilule de 30 × 11 px en dégradé `lampe-claire` vers `lampe`, avec un point sombre au centre et une petite potence en T. Elle est posée sur le `rail` (1 px, blanc à 20 %, fondu aux deux bouts), placé à `rail-hauteur` (62 %) de la fenêtre. Du sommet de la potence part un cône de `cone-largeur` × `cone-hauteur`, flouté, qui découpe le noir ; par-dessus, le même cône en `halo` à 27 % en mélange additif donne la brume bleue. Une `flaque` de 170 px déborde sur la ligne en cours, autour du curseur.

### Le surlignage

`==passage==` : le texte passe en `eclaire` et sa bande de glyphes est découpée dans le noir (à 82 %, floutée) puis éclairée comme un tube néon : une bande serrée à 17 % et un halo large à 13 %, en mélange additif, dans la couleur du néon. Six néons : `neon-bleu` (celui de la lampe, `==texte==`), `neon-rouge` (`=={r}texte==`), `neon-orange` (`{o}`), `neon-jaune` (`{j}`), `neon-vert` (`{v}`), `neon-magenta` (`{m}`). Le texte passe en blanc teinté de 18 % de son néon. Dans le plan, chaque surlignage s'affiche dans sa couleur.

On les pose avec la **barre de sélection** : un double-clic ou un clic à deux doigts sur une sélection fait apparaître, au-dessus de la première ligne, une carte (`carte`, coins de 11 px) avec G, I, les six pastilles néon qui rayonnent, et une gomme. Relancer le même néon retire le surlignage, un autre néon le recolore.

### Le balisage fantôme

`# titre`, `## sous-titre`, `==surligné==`, `=={r}néon==`, `**gras**`, `_italique_`. Les signes restent dans le texte, en `fantome` (blanc à 17 %) : on sait qu'ils sont là, on ne les lit pas. À l'export PDF et Word, ils disparaissent.

### Mise en page

- Colonne de texte centrée, `colonne` 660 px au plus, marges d'au moins 48 px.
- La bibliothèque (292 px) et le plan (280 px) **poussent** la page au lieu de la recouvrir : la colonne se recentre dans l'espace qui reste.
- Le compteur de mots et la poignée sont à `gouttiere` (22 px) des bords.
- Les boutons de fenêtre disparaissent dès qu'on tape et reviennent au moindre mouvement de souris.

### Mouvement

| Moment | Courbe | Pourquoi |
| --- | --- | --- |
| La lampe suit le curseur | ressort, réponse 0.26 s, amortissement 0.88 | le chariot : continu, interruptible, jamais en retard |
| Le texte remonte d'une ligne | 0.2 s, cubic-bezier(0.23, 1, 0.32, 1) | le retour chariot, sec |
| Bibliothèque, plan | ressort, réponse 0.3 s, amortissement 1 | ils entrent et sortent par leur bord |
| Lampe, grande lampe, plein jour | ressort, réponse 0.6 s, amortissement 1 ; le cône grandit depuis son sommet, la lampe descend de 12 px en plein jour | un moment rare, on peut le savourer |
| La barre de sélection | aucune animation | elle répond au geste, elle doit être déjà là |
| Le titre d'un morceau | une lettre toutes les 32 ms | il se tape, comme le reste |
| Palette ⌘K, raccourcis ⌘/ | aucune animation | utilisées sans arrêt, elles doivent être instantanées |

Avec « Réduire les animations », la lampe saute à sa place et les panneaux apparaissent en fondu.

### Son

Quatre ambiances générées en direct, sans boucle : **pluie** (par défaut : un fond rose adouci, un léger sifflement aigu et environ 45 gouttes par seconde et par oreille, tirées au hasard, avec des rafales lentes), **blanc doux** (bruit blanc passé deux fois dans un filtre doux, un souffle), **brun** (grave et continu), **houle** (bruit brun qui enfle toutes les dix secondes). Aucune n'écrête : un test vérifie la crête et le niveau de chacune. Entrée en fondu sur 1,6 s, sortie sur 0,9 s. ⌘⇧B active, ⌥⌘= et ⌥⌘− règlent le volume. Le son ne démarre jamais tout seul.

## La musique

Quand Spotify ou Musique joue, Lueur le sait sans rien demander (les deux apps annoncent leurs morceaux à tout le système). Le morceau ne prend pas de place : son titre se tape lettre par lettre en bas à droite, en `meta`, à côté de l'ambiance ; un anneau de 7 px avance sur le `rail` au rythme du morceau, et la partie déjà jouée du rail s'éclaire un peu. En pause, tout s'estompe à moitié. Au survol du titre, trois boutons apparaissent (précédent, lecture/pause, suivant) ; la première fois, macOS demande l'autorisation de piloter le lecteur. En plein jour, l'anneau disparaît avec le rail.

## L'interface cachée

| Raccourci | Ce qui apparaît |
| --- | --- |
| ⌘K | la palette : devoirs récents, recherche plein texte, toutes les commandes |
| ⌘B | la bibliothèque : Brouillons, une section par matière, Corbeille |
| ⌘L | grande lampe, puis plein jour, puis la lampe |
| ⌘⇧L | le plan : titres et surlignages, à droite |
| ⌘N / ⌘⇧N | nouveau devoir (dans la matière en cours) / nouvelle matière |
| double-clic, clic à deux doigts | la barre de sélection : gras, italique, six néons, gomme |
| ⌘⇧H, ⌥⌘B, ⌘I | surligner en bleu, gras, italique (relancer retire le balisage) |
| ⌥⌘1 / ⌥⌘2 | titre / sous-titre |
| ⌘E | exporter : PDF, Word, Markdown, texte brut |
| ⌘/ | la carte des raccourcis |
| Esc | referme ce qui est ouvert, du plus haut au plus bas |

## Iconographie

SF Symbols uniquement, en poids régulier, 12–13 pt, blanc à 45 % (88 % au survol), `lampe-claire` dans une rangée sélectionnée. Symboles utilisés : `square.and.pencil`, `folder.badge.plus`, `sidebar.left`, `lightbulb`, `list.bullet.indent`, `highlighter`, `eraser`, `waveform`, `music.note`, `backward.fill`, `play.fill`, `pause.fill`, `forward.fill`, `square.and.arrow.up`, `doc.text`, `keyboard`, `magnifyingglass`, `chevron.right`, `plus`. Les raccourcis sont choisis pour un clavier AZERTY : que des lettres, pas de barre oblique inversée. Les touches (⌘, ⇧, ⌥) s'écrivent en texte Courier. Jamais d'emoji. Le seul logo est l'icône de l'app (groupe Logos).

## Le papier

Ce qui sort de Lueur doit pouvoir être rendu tel quel. PDF : A4, marges de 2,5 cm, `corps-imprime` (Courier 12, interligne 1.35), titres en `titre-imprime`, encre noire sur `feuille`, surlignages en pastel de leur néon (`surligneur-imprime` pour le bleu), balisage retiré. Word : la même mise en forme, modifiable. Markdown : le texte brut avec son balisage, pour Notion ou Obsidian ; les couleurs de néon y deviennent de simples `==surlignages==`.

## À ne pas faire

- Allumer deux lumières : pas de cône secondaire, pas de texte en `papier` hors du cône sauf en mode lumière.
- Mettre `lampe` en aplat derrière du texte : c'est une source de lumière, pas une couleur de fond.
- Une ombre ailleurs que sous la palette et la carte des raccourcis.
- Une deuxième police, ou une police d'interface « plus propre » pour les panneaux.
- Animer ce qui s'ouvre au clavier plusieurs fois par heure.
- `discret` pour une information dont on a besoin (contraste d'environ 3:1).
