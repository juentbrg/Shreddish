# Spec 040 : identité « radis »

Statut : en cours (2026-12-30, branche feat/identite-radis). iPhone, Apple Watch, widgets et site ; Android ensuite.

## Demande
Radis choisi parmi cinq directions (planches « Logo et identité », page Prototype du canvas) : « Le radis c'est un banger absolu,
pars là-dessus ! Et hésite pas à réadapter toutes les pages / vues pour intégrer l'identité visuelle. »

## L'idée
Shreddish, *shred* + *radish* : une journée se mange tranche par tranche. Le radis tranché est le logo, la mascotte, l'attente
et la jauge du jour.

## Exigences
- FR-4001 Un seul dessin, tracé dans `ios/Shared/RadishArt.swift` : app, widgets, montre, icônes et site en sortent
  (`tools/identity`). Aucune copie retouchée à la main.
- FR-4002 Icônes : iPhone (claire, sombre, teintée), Apple Watch, site, Android (adaptative, à thème, notifications, Google Play).
  Radis centré dans les deux sens, regard au milieu ; sur l'icône seule, fanes réduites à 82 % pour garder le visage grand. PNG sans transparence pour la claire et la teintée.
  Fond jaune aussi en thème sombre, comme en clair (décision du 2026-12-30, essai d'une icône de nuit abandonné).
  Radis souriant : tranche du milieu plus haute et visage plus grand que dans l'app, lisible en petit. Racine coupée par le bord
  sur l'icône ; radis entier sur la montre et au lancement.
- FR-4003 Couleur de marque : rose radis. Rose vif `E23F4F` pour les dessins et bordures seulement ; boutons, liens et textes en rose
  plus foncé (`CB2C41`, `FF8A94` la nuit), contraste 4,5 au moins, vérifié par `ThemeContrastTests`. Protéines et collation passent
  à l'orange, pour rester distinctes. Vert toujours réservé au réussi. Champ doré derrière la mascotte.
- FR-4004 Repas : l'assiette devient une rondelle de radis (peau rose, fanes). Gestes, parts, chiffres et lecture d'écran inchangés
  (FR-3504). « Au menu » : petit radis, une tranche par repas, vidée depuis la pointe à chaque repas noté ; décoratif, le
  « 2 sur 4 » voisin dit la même chose.
- FR-4005 Attentes : radis qu'on tranche (génération, remplacement, recherche, batch, App Store). « Je tranche ton menu… ».
- FR-4006 Humeurs : endormi quand rien n'est prévu, étonné quand rien n'est trouvé ou en cas d'erreur, souriant quand c'est réussi
  (semaine prête, bilan à 80 % ou plus, accueil, abonnement).
- FR-4007 Nom dessiné : accueil, cartes à partager, site. Lu « Shreddish ». Site : nom seul en haut et en bas de page,
  radis souriant réservé à l'onglet et à l'image de partage (décision du 2027-01-01).
- FR-4008 Écran de lancement : radis sur champ doré, clair et sombre.
- FR-4009 Écran verrouillé et cadrans : silhouette d'une seule couleur. Ligne unique de l'écran verrouillé : symbole système, seul
  accepté par iOS.
- FR-4010 Animations : tranches dessinées une fois puis déplacées (FR-3515). « Réduire les animations » : radis tranché, immobile.

## Suivi
- [x] iPhone, widgets, montre
- [x] Site : nom, couleurs, icônes, image de partage
- [x] Site : téléphones de l'accueil, captures réelles de l'app, claires et sombres (`tools/identity/README.md`)
- [x] Android : icônes, notifications comprises (2026-12-30)
- [ ] Android : couleurs, composants (iOS d'abord)
