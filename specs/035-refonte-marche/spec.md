# Spec 035 : refonte « Marché » (iOS et Android)

Maquettes validées le 2026-12-29 (193 planches, canvas privé). Même direction artistique (papier, tomate devenue radis avec la spec 040, Bricolage Grotesque
et DM Sans), nouvelle interface : aucune fonction retirée, aucun modèle de données, règle, requête ou texte légal modifié.

## Décisions

- **FR-3501** Quatre onglets (Repas, Courses, Recettes, Suivi), barre flottante, pastille qui glisse ; onglet déjà ouvert touché : haut de page.
- **FR-3502** Bouton rond « + » partout : pesée, verre d'eau, écart, planifier, recette.
- **FR-3503** Profil et réglages derrière l'avatar, en haut à droite de chaque onglet (plus d'onglet Profil).
- **FR-3504** Repas : assiette du jour, une part par repas (taille selon les kcal, 34° au moins), à faire tourner ; repas servi en bas,
  « Mangé », « Moitié », « Sauté » dessous. Un glissement vertical défile, un glissement sur les jours change de semaine.
- **FR-3505** Messages (budget, aliments bannis, cible ajustée, avertissements) en une pastille « Voir » et une feuille « À regarder ».
- **FR-3506** Aliments illustrés (`shared/illustrations`), choisis par nom d'ingrédient (`shared/rules/illustrations.json`, même règle sur
  les deux apps) ; dessins décoratifs, jamais lus.
- **FR-3507** Confirmations : une seule forme de feuille (dessin, question, conséquence, deux boutons).
- **FR-3508** Mouvements coupés par « Réduire les animations » ; textes agrandis sans coupure ; grande fenêtre : barre latérale, deux colonnes.
- **FR-3509** iPad et tablettes : barre latérale dès 700 × 620 points.

### Écarts aux planches, demandés après essai sur iPhone (2026-12-29)

- **FR-3510** Barre du bas flottante, comme sur les planches ; onglets en dessins (bol, panier, casserole, balance), pastille de la
  couleur de la page sous l'onglet choisi, « + » radis (spec 040). Derrière la barre et le panier, le contenu se fond dans le papier : rien ne se
  lit autour. Comptoir plein collé au bas de l'écran essayé puis refusé.
- **FR-3511** Courses : panier noir au-dessus de la barre, inchangé. Ligne : dessin, nom, « quantité · prix », rond à droite, sans filet ;
  denrée fragile « Reste à finir sous N jours » ; autres conseils au chevron. Un achat malin à la fois, replié. Stock et ticket en deux
  petites cartes. « Réduire le coût » dans la carte du total.
- **FR-3513** Jour à 50 kcal près de la cible, au-dessus ou en dessous : centre de l'assiette « Dans la cible » et kcal mangées ; ni reste
  ni dépassement.
- **FR-3512** Macros du jour : même disposition pour les trois, choisie sur la cible atteinte. Riz des restes : une note, en haut de la fiche.

### Fluidité (2026-12-29)

- **FR-3514** Changer d'onglet ne recalcule que la page qui arrive : pages déjà ouvertes gardées prêtes, bas de page construit juste après
  l'affichage, listes et stock comptés hors de l'animation. Aucune animation retirée.
- **FR-3515** Barre du bas, vague d'eau et aiguille animées par le moteur d'affichage (iOS) ou au dessin seul (Android), sans recomposer la
  page. Dessins d'aliments tracés une fois, gardés en image ; ombre posée sur le fond des cartes, jamais sur leur contenu.
- Mesure iOS : lancer l'app Debug avec `-mesure onglets,menu,defile,repas` (`FrameProbe`). Android : profil de démarrage
  (`baseline-prof.txt`) dans l'APK ; après une installation par câble, `cmd package compile -m speed-profile -f app.shreddish`.

## Suivi des écrans

État : `x` fait et comparé à la maquette, `~` écrit, à vérifier. Colonnes iOS, Android.

| Écran | iOS | Android |
|---|---|---|
| Composants, dessins, barre, « + », feuilles | x | x |
| Repas (jour, à venir, passé, vide, alertes, options, part, eau, écarts) | x | ~ |
| Pesée | x | x |
| Historique, bilan, planifier, régénérer, génération, occupé | x | x |
| Ajouter un écart, portion, saisie libre, scanner | x | ~ |
| Fiche repas, mode cuisine, remplacer, modifier, signaler, bannir | x | ~ |
| Batch cooking | x | x |
| Courses, ticket, stock, partage, rappels | x | ~ |
| Recettes, fiche, création | x | x |
| Suivi, poids, cible, macros, calibration, mensurations | x | x |
| Profil, modifier, préférences, foyer, eau, notifications, Santé, abonnement, confidentialité, code | x | ~ |
| Arrivée, accord IA, offre, erreur de base | x | ~ |
| Cartes à partager | x | ~ |
| iPad, tablette, montre | x | ~ |
| Nuit, grand texte, 5 langues, « Réduire les animations » | x | x |

Reste à voir sur Android (`~`) : messages de calibration et de cible ajustée ; échec du scanner ; bannir jusqu'au bout ; stock vide ou à
corriger ; hydratation coupée, rappels refusés, foyer d'une personne, membre calculé ; prix réels, essai et résiliation (produits Play) ;
cartes avec photos ; tablette : Courses sur 2 colonnes au lieu de 3, couleur d'en-tête à droite de la barre latérale (sauf Repas), liste
cochée ou validée pas vue.
