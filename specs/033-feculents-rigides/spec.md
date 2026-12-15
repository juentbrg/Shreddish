# Spec 033 : féculents rigides (riz, pain) et portions qui se cuisinent

Statut : en cours (2026-12-15). Suite des specs 010 (FR-1005, portions ajustées), 012 (courses par produit),
025 (batch cooking), 027 (conservation, FR-2723).

## Problème
L'ajustement des portions (spec 010, FR-1005) multiplie par un même facteur (0,6 à 1,6) tous les ingrédients
d'un levier (protéines, glucides, lipides) de la journée, puis arrondit au gramme sous 20 g et aux 5 g au-delà.
Avec plusieurs féculents dans la journée, chacun devient petit. Résultats absurdes à cuisiner ou à acheter :
- 20 g de riz : riz rincé, cuit par absorption (à la péruvienne), pénible sous ~40 g cru ;
- une tranche de pain de mie par repas, ou 37 g de baguette : pain périssable, acheté par paquet ou à l'unité,
  reste perdu.
Pâtes, légumineuses, flocons, pommes de terre, semoule : petites quantités sans gêne, laissées libres.

## Décisions de l'utilisateur (2026-12-15)
1. Deux familles :
   - rigides : riz (toutes variétés), quantité crue d'au moins 40 g par cuisson ; pain (pain de mie, baguette,
     pain complet…), en tranches ou morceaux entiers, périssable ;
   - élastiques : tout le reste ajustable aujourd'hui (pâtes, légumineuses, flocons, pommes de terre, semoule,
     quinoa, protéines, huile…).
   L'ajustement ne fait varier que les élastiques ; les rigides sont posés à des quantités pratiques. Le plancher
   fait partie du calcul (contrainte du solveur), pas une retouche après coup.
2. Macros exactes : toujours recalculées depuis les quantités finales (Ciqual) ; écart à la cible pas
   notablement pire qu'avant. L'IA met au moins un féculent élastique par jour.
3. Semaine : 2 ou 3 féculents de base, réutilisés. Pain : revient assez souvent pour finir l'unité achetée dans
   sa durée de conservation, sinon astuce de congélation dans la liste de courses.
4. Riz sans batch cooking : « restes prévus », cuit une fois pour deux repas qui se suivent (24 h au plus), avec
   la mention de sécurité alimentaire.

Choix faits ici :
- Quinoa : élastique. Il se rince et se cuit aussi bien à grande eau, égoutté comme les pâtes ; la gêne du riz
  par absorption ne s'y applique pas.
- Plancher du riz par portion (quantité d'un repas de l'utilisateur), donc par cuisson quelle que soit la taille
  du foyer (portion × portions du foyer ≥ 40 g). Plus strict, plus simple, et une assiette à 20 g de riz n'a pas
  de sens non plus.
- Pain en grammes, multiple d'une tranche ou d'un morceau, jamais converti en pièces : une pièce déclarée compte
  pour une pièce du produit dans les courses (spec 012, FR-1203 : « 2 pièces » de baguette = 2 baguettes).
- Restes de riz : chaque repas garde sa quantité mangée (macros exactes, y compris pour les apps déjà
  installées) ; « cuis pour les deux » est une mention calculée par l'app, jamais une quantité doublée.

## Exigences
- FR-3301 Classification (ShreddishCore, Android core) d'un ingrédient rapproché :
  - riz rigide : produit acheté `riz blanc` ou `riz complet` (prices.json), sinon nom (Ciqual, à défaut celui de
    l'IA) normalisé commençant par le mot « riz », sauf riz soufflé, au lait, cantonais, galette, farine,
    nouilles, vermicelles, vinaigre, crème, boisson ;
  - pain rigide : produit `pain de mie`, `pain complet` ou `baguette`, sinon nom commençant par « pain » ou
    « baguette », sauf pain d'épices, grillé, azyme, au lait, au chocolat, aux raisins, perdu, brioché, bagel,
    pita, panini, burger, hot dog, sandwich ou croque (pièces comptées, plats tout faits, viennoiseries ou longue
    conservation) ; produit retenu seulement par le code Ciqual (le rapprochement par nom est trop large :
    « Sandwich baguette… ») ;
  - le reste : élastique s'il était ajustable avant (spec 010).
- FR-3302 Quantités pratiques, posées avant le calcul des facteurs :
  - riz : quantité crue au moins 40 g, par pas de 10 g (au plus proche) ; riz cuit converti en cru par la part
    mangée du catalogue (riz cuit : 2,5 g mangés par g cru, soit 100 g cuit au moins, par pas de 25 g) ;
  - pain : tranches ou morceaux entiers, au moins un ; pain de mie 25 g la tranche, baguette et pain blanc 50 g
    le morceau (un cinquième de baguette de 250 g), autres pains 40 g la tranche ; pain écrit en pièces :
    converti en grammes (poids de la pièce s'il est donné, sinon une tranche par pièce).
- FR-3303 Solveur (`PortionAdjuster`), en deux temps dans le même calcul (plancher intégré, pas de correction
  après coup) : 1) facteur glucides calculé avec riz et pain dans le levier glucides (mêmes leviers, bornes et
  poids qu'avant) ; 2) riz et pain posés à la quantité pratique la plus proche de « quantité × facteur »
  (FR-3302 : 40 g cru au moins, pas de 10 g ; tranches ou morceaux entiers), puis gardés fixes pendant que les
  élastiques sont recalculés autour d'eux. Macros du repas recalculées depuis les quantités finales, comme avant.
  (Première version mesurée, rigides fixes à la quantité de l'IA : écart kcal moyen 1,94 → 2,85 % en rejeu,
  abandonnée.)
- FR-3304 Jour sans féculent élastique : le solveur pose les rigides comme en FR-3303 (quantités pratiques
  suivant le facteur glucides) et compense par les leviers restants (protéines, lipides, huile). Jour encore hors cible : régénération existante
  (FR-1005), retour chiffré complété par « aucun féculent ajustable : ajoute pâtes, pommes de terre, semoule,
  boulgour, quinoa, légumineuses ou flocons d'avoine ; riz et pain ne sont pas ajustés ». Pas d'appel de plus :
  la régénération d'un jour hors cible existe déjà et reste unique.
- FR-3305 Consignes de l'IA (appel semaine, jour, remplacement ; prompt servi par le serveur, compatible avec les
  apps installées, aucune clé d'entrée ni champ de réponse nouveau) :
  - riz cru au moins 40 g par repas, un minimum et pas une cible : la portion suit les glucides du jour
    (2026-12-15) ;
  - pain en tranches ou morceaux entiers (pain de mie 25 g la tranche, baguette 50 g le morceau) ;
  - chaque jour, au moins un repas avec un féculent ajustable (pâtes, pommes de terre, semoule, boulgour,
    quinoa, légumineuses, flocons d'avoine) : l'app ajuste ceux-là, jamais le riz ni le pain ;
  - 2 ou 3 féculents de base sur la période, réutilisés (règle existante précisée) ;
  - pain seulement s'il revient sur des jours proches pour finir l'unité (paquet de pain de mie : 5 jours ;
    pain complet : 3 jours ; baguette : le jour même) ;
  - riz de préférence sur deux repas qui se suivent (dîner puis déjeuner du lendemain, ou déjeuner puis dîner),
    cuit une fois pour les deux.
- FR-3306 Recette (prompt `recipe`) : pain cité en tranches ou morceaux, avec le poids (« 2 tranches de pain de
  mie (50 g) »). La conservation du riz cuit en plus est dite par la fiche du repas (FR-3307), pas par la recette.
- FR-3307 Restes prévus (calculés, jamais enregistrés) : deux repas qui se suivent dans le planning, tous deux
  avec du riz rigide, le second au plus 24 h après le premier (jour et heure du repas), hors repas liés à une
  session de batch cooking ; chaque repas dans une paire au plus. Fiche du premier repas : « Restes prévus :
  cuis aussi le riz de <repas> (<n> g cru, <total> g en tout). Refroidis le surplus en moins d'1 h, au
  réfrigérateur, à manger dans les 24 h. » ; fiche du second : « Riz cuit en plus <repas> ? Réchauffe-le bien
  chaud à cœur, une seule fois, au lieu d'en cuire. » Quantités du foyer (portion × portions). Texte exact :
  `Localizable.xcstrings` (refroidi en moins d'1 h, 24 h, réchauffé une seule fois).
  Pas fait (version complète, hors champ) : restes de riz dans la liste de courses ou la session de batch
  cooking, rappel le jour même, paires de plus de deux repas, autres féculents cuits d'avance.
- FR-3308 Liste de courses : ligne de pain (produit `pain de mie`, `pain complet`, `baguette`, ou nom de pain
  rigide) dont le reste après la semaine fait au moins une tranche, ou dont les jours d'utilisation s'étendent
  au-delà de sa conservation entamée (FR-2723) : astuce « Congèle le reste : les tranches passent directement du
  congélateur au grille-pain. » (baguette : « Congèle le reste en morceaux : 5 min au four chaud, elle redevient
  croustillante. »). 5 langues, tutoiement.
- FR-3309 Parité : mêmes classifications et mêmes quantités sur iOS et Android (`shared/fixtures/starch_cases.json`,
  écrit à la main, joué par les deux suites ; `shared/golden/pipeline.json` régénéré).

## Critères de réussite (banc en génération réelle, mêmes profils avant et après)
- SC-3301 0 riz sous 40 g cru par cuisson.
- SC-3302 Pain toujours en unités entières (multiple d'une tranche ou d'un morceau).
- SC-3303 Aucun pain « orphelin » : unité finie dans sa conservation, sinon astuce de congélation affichée.
- SC-3304 Écart moyen aux cibles (kcal, P, G, L, par jour) pas pire qu'avant de plus de 2 points ; pas de hausse
  notable des régénérations.

## Cas limites
- Riz cuit nommé par l'IA (« Riz basmati cuit ») : plancher en équivalent cru (100 g cuit).
- Riz non rapproché de Ciqual : repas gardé avec les macros de l'IA (FR-1003), quantité tout de même posée.
- Riz dans une collation ou un petit-déjeuner (riz au lait exclu) : même plancher.
- Jour sans élastique (riz midi et soir, pain le matin) : FR-3304.
- Régimes sans gluten : pain exclu par l'IA ; riz seul rigide.
- Batch cooking : quantités par repas inchangées (la session cuit déjà le total) ; pas de restes prévus pour les
  repas liés.
- Remplacement d'un repas : mêmes règles sur le repas seul (cible = macros restantes).
- Tortillas, pains pita, bagels, buns : pièces comptées, déjà fixes ; hors champ de la cohérence à la semaine.

## Plan de test
- Core (Swift, Kotlin) : classification (variantes de riz, faux amis), quantités pratiques, solveur (riz au
  plancher, pain en tranches entières suivant le facteur, jour sans élastique, macros recalculées), restes prévus, astuce du pain ; cas partagés.
- Prompts : `PromptExportTests` (copie serveur), tests backend.
- Banc réel `ios/AppTests/LiveStarchBenchTests.swift` : 6 profils (sèche homme, maintien femme, prise de masse,
  foyer de 2, budget serré, batch cooking), plan final et réponses brutes en JSON ; rejeu sans appel pour comparer
  les solveurs sur les mêmes réponses.
- Non-régression : batch cooking, liste de courses, budget par portion, tests UI.

## Notes de mesure
Banc réel, 6 profils, une semaine chacun, mode clé (consignes de l'app = prompts serveur, `PromptExportTests`),
pas de serveur de prod. 25 générations de semaine en tout (avant 7, deux essais intermédiaires 12, après 6).

| Mesure | Avant | Rejeu des réponses « avant », solveur final | Après (réel) |
|---|---|---|---|
| Repas avec riz | 35 | 35 | 29 |
| Riz min / médiane (g cru) | 20 / 60 | 40 / 60 | 40 / 60 |
| Repas avec riz < 40 g | 4 | 0 | 0 |
| Lignes de pain en unités entières | 1/15 | 14/14 | 17/17 |
| Pains orphelins (avant : pas d'astuce ; rejeu et après : sans astuce affichée) | 2 | 0 | 0 (2 sans l'astuce) |
| Jours sans féculent souple | 0 | 0 | 0 |
| Écart moyen kcal / P / G / L (%) | 1,94 / 4,64 / 9,16 / 5,02 | 2,63 / 4,67 / 9,02 / 4,45 | 2,41 / 6,04 / 9,38 / 4,61 |
| Écart moyen des 4 (%) | 5,19 | 5,19 | 5,61 |

- Rejeu (mêmes réponses de l'IA) : écart moyen identique (5,19), kcal + 0,7 point, lipides − 0,6 : le plancher
  et les unités entières ne dégradent pas la précision.
- Réel : + 0,42 point, porté par la prise de masse. Écart moyen kcal / P / G / L de ce profil : avant 4,0 / 11,8 /
  13,2 / 6,4 ; rejeu 4,9 / 12,0 / 14,5 / 6,6 (solveur neutre) ; essais réels après 7,1 / 28,8 / 23,4 / 7,4,
  5,7 / 16,1 / 15,6 / 6,4 et 7,5 / 29,6 / 21,1 / 7,9. Deux semaines sur trois : protéines trop hautes, glucides
  trop bas (17 à 37 % sous la cible sur 6 jours). Probable régression due aux consignes (riz proposé plus
  petit, 70–130 g cru contre 95–200 g, pour un profil à 550 g de glucides ; facteur glucides borné à 1,6), pas au solveur. Hypothèse
  infirmée ensuite : voir les notes de la suite ci-dessous. Les 5 autres profils : 1,9 à 5,1 %.
- Défaut de l'IA déjà présent avant : whey de l'utilisateur écrite en mesures (« Whey | 1 g »), protéines
  faussées ; traité ensuite (spec 007, FR-605).
- Régénérations : avant 20 repas redemandés (remplacements de repas non vérifiés), après 13 repas et 2 jours.

## Notes du 2026-12-15 (suite) : régression de la prise de masse, whey
Cause vérifiée par rejeu des réponses enregistrées (aucun appel), solveur instrumenté :
- L'IA ne proposait pas moins de riz : 120 g cru dans les quatre semaines enregistrées (avant et après). Les 70 à
  130 g venaient du solveur.
- Le facteur glucides ne touchait jamais 1,6 (1,32 au plus) ; sur la plupart des jours « après », il était au plancher
  0,6. Le facteur protéines était à 0,6 tous les jours de toutes les semaines.
- Mécanisme : protéines proposées bien au-dessus de la cible (déclarées 163 à 216 g contre 135 avant, cible 126 ;
  consigne « protéines ≥ cible »), dont une part fixe pour le solveur (fromage blanc 0 % sous 60 kcal, whey, œufs en
  pièces : 88 à 149 g). Protéines pondérées 6 contre 1 pour les glucides : le solveur coupait les féculents pour
  retirer les protéines qu'ils portent (flocons, pâtes, lentilles : 13 à 25 %). Relever le plafond 1,6 n'aurait rien
  changé.
- Whey : l'IA écrivait le nombre de doses en g (« Whey | 1 g », « 1,25 g ») ; repas comptés avec ~1 g de protéines
  au lieu de 24 à 30. Corrigé (spec 007, FR-605), ce qui ajoute ces protéines au total : la correction du solveur
  devait en tenir compte.

Correctifs (iOS, Android, prompts serveur régénérés) :
- Prompt `system` : protéines entre la cible et 10 % de plus (et non plus « au moins ») ; ne pas compenser un manque
  de glucides par des protéines ; compter les protéines de tous les ingrédients (féculents, pain, laitages, œufs,
  compléments) ; repère « 100 g de pâtes, riz ou semoule crus ≈ 70 g de glucides, 100 g de pommes de terre ≈ 16 g » ;
  riz 40 g « un minimum, pas une cible » ; complément en g = doses × serving_g, jamais le nombre de doses.
- Solveur (`PortionAdjuster`, spec 010, FR-1005) : laitages maigres et blanc d'œuf (moins de 60 kcal, au moins 6 g de
  protéines pour 100 g, groupes Ciqual 4 et 5 ; jamais sauce soja ni légume) dans le levier protéines ; compléments à
  macros posés par demi-dose dans le levier protéines (spec 007, FR-606) ; protéines au-dessus de la cible pondérées 3
  au lieu de 6 (en dessous : 6, inchangé). Plafond 1,6 et bornes inchangés. Macros toujours recalculées depuis les
  quantités finales.
- Variantes écartées au rejeu : poids 1,5 ou 0,5 au-dessus de la cible (protéines de la prise de masse à 32-42 %).

Mesure (banc réel, mode clé, mêmes 6 profils ; écart moyen kcal / P / G / L en %, écart max en points) :

| Profil | Avant 1e11781 | Après 1e11781 | Maintenant |
|---|---|---|---|
| sèche homme | 3,80 (max 16) | 2,57 (11) | 2,36 (7) |
| maintien femme | 3,39 (8) | 3,18 (9) | 2,64 (7) |
| prise de masse, sem. 1 | 4,0 / 11,8 / 13,2 / 6,4 = 8,84 (18) | 7,5 / 29,6 / 21,1 / 7,9 = 16,52 (40) | 1,2 / 11,2 / 12,2 / 1,0 = 6,42 (16) |
| prise de masse, sem. 2 | | 7,1 / 28,8 / 23,4 / 7,4 = 16,67 (39) | 3,8 / 18,8 / 17,9 / 4,3 = 11,22 (29) |
| prise de masse, sem. 3 | | 5,7 / 16,1 / 15,6 / 6,4 = 10,95 (24) | 0,8 / 4,1 / 8,7 / 2,0 = 3,91 (10) |
| prise de masse, moyenne | 4,0 / 11,8 / 13,2 / 6,4 | 6,8 / 24,8 / 20,0 / 7,2 | 1,9 / 11,4 / 12,9 / 2,4 |
| foyer de 2 | 3,19 (12) | 2,33 (6) | 2,89 (7) |
| budget serré | 8,62 (18) | 5,30 (16) | 3,50 (13) |
| batch cooking | 3,29 (9) | 3,75 (9) | 2,79 (8) |
| Tous profils (1re semaine) | 1,94 / 4,64 / 9,16 / 5,02 = 5,19 | 2,41 / 6,04 / 9,38 / 4,61 = 5,61 | 1,30 / 2,77 / 7,28 / 2,37 = 3,43 |

- Maintenant : 0 riz sous 40 g (min 40, médiane 80 g cru), pain en unités entières (19/19 lignes), aucun pain
  orphelin sans astuce, aucune whey incohérente (toutes à 15 ou 30 g), aucun jour sans féculent souple.
  Régénérations : 19 repas redemandés et 0 jour sur les 6 profils (avant : 20 repas) ; 3 jours sur la semaine 2 de la
  prise de masse.
- Critères : tenus sur la moyenne des 3 semaines de prise de masse et sur tous les autres profils. Semaine 2 de la
  prise de masse hors critères (P 18,8 > 14, G 17,9 > 15, écart max 29 contre 18 avant, + 11 points) : l'IA y a
  ignoré le plafond de protéines (déclarées 160 à 171 g, fromage blanc trois fois par jour, lentilles comme
  féculent, whey deux fois) ; facteurs glucides 1,05 à 1,15, protéines au plancher 0,6 : composition de l'IA, pas le
  plafond du solveur. À suivre si cela se répète : retour chiffré plus directif sur les protéines en excès, ou
  plancher du levier protéines.
- Coût : 11 semaines réelles pour cette passe (3 essais intermédiaires de prise de masse avec le prompt corrigé sans
  le poids 3 : 8,6, 5,1 et 5,4 de moyenne ; puis 6 profils et 2 semaines de prise de masse avec la version finale).

