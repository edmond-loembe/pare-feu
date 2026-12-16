# Pare-feu : journal de développement

Jeu navigateur mobile, thème IA et sécurité. Godot 4.7.2, EffekseerForGodot4 1.80.5.1.
Toutes les heures sont celles de Paris, le 16 décembre 2026.

## Chronologie

| Heure | Étape | Durée |
| --- | --- | --- |
| 18:02 | Série 1 de 3 concepts (Coupe-circuit, Évasion, Écoute). Verdict d'Edmond : « bof, pas ouf ». | 10 min |
| 18:07 | Série 2 (Kill Switch, Honeypot, Essaim). Edmond trouve « 4 jours » beaucoup trop long : estimations refaites en heures. | 3 min |
| 18:09 | Edmond : « couper des câbles c'est répétitif, l'effet wow est où ? » Ajout d'un moment wow par concept. | 2 min |
| 18:11 | Edmond : « j'ai en tête un jeu à la Plants vs. Zombies ». Concept Pare-feu : défense en couloirs, ennemis = failles réelles OWASP. Validé à 18:14. | 3 min |
| 18:15 | Installation de Godot 4.7.2, des modèles d'export web et d'Effekseer. | 5 min |
| 18:19 | Test d'export web à vide avec Effekseer : ça tourne dans Chrome du premier coup. | 3 min |
| 18:22 | Écriture du jeu complet (un seul script, tout dessiné en code) et des 12 sons. | 10 min |
| 18:28 | Tests automatisés dans Chrome, corrections. | 8 min |
| 18:31 | Bot d'équilibrage qui joue tout seul, 6 parties par réglage. | 7 min |

## Les grandes étapes, avec captures

1. **Test d'export à vide** (`captures/01-test-export-vide.png`) : une grille, l'œil, des points rouges et deux effets Effekseer au toucher. Résultat : Godot 4.7.2 et Effekseer fonctionnent ensemble dans le navigateur. Le moteur annonce « single-threaded, GDExtension support ».
2. **Menu** (`captures/02-menu.png`) : l'œil de l'IA, le titre, un gros bouton lecture.
3. **Première vague** (`captures/03-vague1.png`) : un générateur, une tourelle, les premiers agents rouges.
4. **Le scan de l'IA** (`captures/04-scan-ia.png`) : avant chaque vague, un rayon rouge balaie la grille et les colonnes visées s'allument.
5. **Défense pleine** (`captures/05-defense-pleine.png`) : toutes les défenses posées.
6. **Le moment wow** (`captures/06-wow-colonne-retournee.png`) : l'IA mère vise la colonne la plus forte et toutes ses défenses passent au rouge.
7. **Défaite** (`captures/07-intrusion.png`) : l'œil grossit jusqu'à remplir l'écran.

## Bugs et galères, les plus absurdes d'abord

- **14 écrans « INTRUSION » d'affilée** (`captures/bug-fast-mode.png`). Pour tester vite, j'ai passé le jeu en vitesse x4. Mais mon script mettait 8 secondes réelles à poser les défenses, soit 32 secondes de jeu. La première vague avait déjà traversé le cœur avant que la moindre tourelle soit posée. Le jeu n'avait aucun bug : c'est le testeur qui jouait trop lentement.
- **Le bot le plus doué perdait plus que le bot moyen.** Avec plus d'énergie, il construisait des murs à l'avant avant de couvrir les couloirs du bord, et l'IA passait justement par les bords vides. Exactement le comportement voulu : l'IA cherche la faille.
- **Trop facile au premier réglage** : le bot gagnait 18 parties sur 18, même en ramassant 4 paquets d'énergie sur 10. Le boss a pris des points de vie, les vagues sont plus grosses, les sondes ne purgent plus qu'une défense à la fois.
- **Trop dur au début ensuite** : en vague 1, les agents visaient déjà les couloirs vides, et un débutant perdait en 30 secondes. La vague 1 vise maintenant le couloir du milieu, celui que montre le tutoriel.
- **La carte « leurre » brillait comme si on pouvait la payer**, alors qu'on n'avait que 24 d'énergie. Sa couleur dorée écrasait la transparence censée la griser.
- **Je n'ai pas le droit de créer un dépôt GitHub.** Mon environnement bloque la création de dépôt : Edmond a dû le créer lui-même pour l'hébergement.
- **L'API GitHub refusait de me lister les versions d'Effekseer.** J'ai dû passer par la page web des versions pour trouver le bon nom de fichier.
- **La toute première glissade d'un test automatique était perdue**, le temps que la page donne le focus au jeu.

## Ce que j'ai simplifié par rapport au concept, et pourquoi

- **2D au lieu de 3D.** Une grille vue de dessus n'a pas besoin de 3D, et la 2D est plus légère et plus stable sur iPhone.
- **Pas de NavigationAgent3D ni de Terrain3D.** Les ennemis suivent des couloirs droits, et il n'y a pas de paysage.
- **Effets Effekseer de démonstration.** J'utilise deux effets d'exemple fournis avec le plugin (licence MIT) au lieu d'effets créés sur mesure : créer des effets demande l'éditeur Effekseer, qui ne tourne pas dans mon environnement.
- **Pas de musique**, seulement 12 bruitages synthétisés en code (292 Ko au total).
- **Le nom des ennemis n'apparaît pas dans le jeu.** Le joueur les reconnaît à leur forme et à leur couleur, et les noms (Injecteur, Gouffre…) servent pour la vidéo.

## Chiffres

- Poids : 51,9 Mo bruts, **12,2 Mo compressés** (gzip). Le moteur Godot avec support des extensions représente 10,5 Mo compressés, Effekseer 0,6 Mo, le jeu lui-même 0,16 Mo.
- Durée d'une partie gagnée : 3 min 20 à 3 min 40 selon le bot. Une défaite arrive entre 1 et 3 minutes.

## Plans à filmer sur le téléphone

1. **L'accroche** : le menu, l'œil qui suit, puis le premier glisser d'une tourelle sur la grille.
2. **Le scan** : le rayon rouge qui balaie ta grille avant une vague, en plan serré.
3. **Un Injecteur qui retourne une tourelle**, qui se met à tirer sur ses voisines. Puis le tap qui la purge.
4. **Le moment wow** : à la vague 5, toute une colonne passe du bleu au rouge, avec l'écran qui tremble. C'est le meilleur plan du jeu.
5. **La victoire** : l'œil se ferme, flash bleu.
6. **Le avant/après le plus impressionnant** : la capture du test à vide (`01`) puis la capture du moment wow (`06`).
7. **Le bug le plus drôle** : la planche des 14 écrans « INTRUSION » (`bug-fast-mode.png`), avec l'explication du testeur trop lent.
