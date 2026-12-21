# Spec 033 : féculents rigides (riz, pain) et portions qui se cuisinent

Statut : en cours (2026-12-15 ; restes de riz dans les courses et la session, œufs entiers : 2026-12-20). Suite des specs 010 (FR-1005, portions ajustées), 012 (courses par produit),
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
  cooking, rappel le jour même, paires de plus de deux repas, autres féculents cuits d'avance. (2026-12-20 : liste de
  courses et session faites, FR-3312 et FR-3313 ; le reste toujours hors champ.)
- FR-3308 Liste de courses : ligne de pain (produit `pain de mie`, `pain complet`, `baguette`, ou nom de pain
  rigide) dont le reste après la semaine fait au moins une tranche, ou dont les jours d'utilisation s'étendent
  au-delà de sa conservation entamée (FR-2723) : astuce « Congèle le reste : les tranches passent directement du
  congélateur au grille-pain. » (baguette : « Congèle le reste en morceaux : 5 min au four chaud, elle redevient
  croustillante. »). 5 langues, tutoiement.
- FR-3309 Parité : mêmes classifications et mêmes quantités sur iOS et Android (`shared/fixtures/starch_cases.json`,
  écrit à la main, joué par les deux suites ; `shared/golden/pipeline.json` régénéré).
- FR-3310 (2026-12-20) Tests UI des identifiants d'accessibilité : `riceLeftover` (fiche du repas), `breadFreezeTip` et
  `riceLeftoverShopping` (liste de courses), `sessionRice` (session de batch cooking). iOS : `Shreddish-UITests`
  (`testRiceLeftoversAndBreadFreezeTip`, `testBatchCookingSession`) ; IA simulée avec du pain de mie au premier
  petit-déjeuner (`UITestAITransport`, `StubAI` Android). Android sans test UI des écrans (androidTest : base de données
  seulement) : logique couverte par les cas partagés (`StarchCasesTest`).
- FR-3311 (2026-12-20) Œufs entiers dans le solveur (`WholeEgg`, `PortionAdjuster`, `Portions.kt`) :
  - œuf entier : produit `oeuf` par le code Ciqual, sinon nom (Ciqual, à défaut celui de l'IA) commençant par « œuf »,
    sauf blanc, jaune, poudre, au lait, caille, œufs de poisson (lompe, lump, cabillaud, truite, saumon) ; omelette et
    pâtes aux œufs hors champ (le nom ne commence pas par « œuf ») ; blanc d'œuf : levier protéines, inchangé ;
  - posés comme les féculents rigides, dans le même calcul : 1) facteur des lipides calculé œufs compris ; 2) œufs à
    l'œuf entier le plus proche de « nombre × facteur » (facteur borné à 0,6–1,6 comme les autres leviers, un œuf au
    moins), puis fixes pendant que les élastiques sont recalculés autour d'eux ; macros et prix recalculés depuis les
    quantités finales ;
  - en pièces : nombre d'œufs ; en g (sans poids de pièce) : multiples de 60 g (pièce du produit `oeuf`, exemple des
    consignes « Œuf | 2 piece (60 g) ») ;
  - levier lipides : 63 à 66 % de l'énergie d'un œuf vient des lipides (Ciqual 22000, 22011, 22014 ; 60 % pour l'œuf
    dur 22010, que la règle de la part d'énergie mettait dans les protéines : un même œuf changeait de levier selon le
    rapprochement) ; l'écart mesuré est d'abord sur les lipides (+ 43 à 54 %). Comparaison sur les jours des cas
    partagés (`egg_adjust`, P / G / L après ajustement) : prise de masse, 3 œufs midi et soir (lipides de l'IA + 50 %) :
    levier lipides comme levier protéines 2 + 2 œufs, + 1 / - 6 / + 11 % (œufs fixes : + 2 / - 12 / + 30 %, régénéré) ;
    cas mesuré, 4 œufs midi et soir, poulet, fromage blanc deux fois : les deux leviers 2 + 2, + 8 / - 15 / + 14 % (œufs
    fixes : + 25 / - 29 / + 52 %, régénéré) ; sèche, 2 œufs au petit-déjeuner, lipides bas : levier lipides 3 œufs, kcal
    + 8,5 % ; levier protéines 2 œufs, kcal + 12 %, régénéré. Les deux leviers se valent quand les lipides et les
    protéines débordent ensemble ; seul le levier lipides ajoute un œuf quand les lipides manquent. Colonne à part pour
    les œufs : 3 œufs en sèche, kcal + 10,0 %, un levier de plus dans le solveur : écartée. Plancher des œufs à 0,4 au
    lieu de 0,6 : aucun changement sur ces jours (4 × 0,6 = 2,4, soit 2 œufs) : écarté ;
  - retour chiffré (`ProteinLoad`) : œuf entier compté comme source dense (consignes : « viande, poisson, œufs… »).
- FR-3312 (2026-12-20) Liste de courses, ligne de riz (produit `riz blanc` ou `riz complet`, sinon nom de riz rigide)
  dont un repas fait partie d'une paire de restes prévus (FR-3307) : « Restes prévus : cuis le riz une fois pour deux
  repas qui se suivent. Refroidis le surplus en moins d'1 h, garde-le au réfrigérateur et mange-le dans les 24 h,
  réchauffé une seule fois. », puis une ligne par paire : « Lundi soir et mardi midi : 140 g cru en une fois » (riz cru
  des deux repas, quantités du foyer). Quantités achetées inchangées. Identifiant `riceLeftoverShopping`.
- FR-3313 (2026-12-20) Session de batch cooking, repas liés avec du riz rigide (section Conservation) : la session est
  comptée à l'heure du premier repas lié du jour de la session, sinon à l'heure habituelle du dîner ce jour-là ; riz des
  repas liés mangés au plus 24 h après : « Riz : cuis-en <total> cru en une fois pour <repas>. Refroidis le surplus en
  moins d'1 h, garde-le au réfrigérateur et mange-le dans les 24 h, réchauffé une seule fois. » ; au-delà (repas liés
  jusqu'à 3 jours après la session, spec 025) : « Riz de <repas> : cuis-le le jour même, le riz cuit ne se garde pas
  plus de 24 h. » Jamais la règle des 24 h à côté d'un repas à J+2 ou J+3. Quantités du foyer. Déroulé écrit par l'IA
  et liste « À préparer » inchangés. Identifiant `sessionRice`. Paires de FR-3307 toujours hors repas liés.
  - Note (2026-12-20, décision produit) : le riz des repas liés mangés plus de 24 h après la session n'est plus cuit
    pendant la session (remplace « Déroulé écrit par l'IA et liste « À préparer » inchangés » pour ce riz) : retiré de
    « À préparer » (`RigidStarch.sessionPrep`, même heure de session que ci-dessus), le reste du repas (protéine, sauce,
    légumes) toujours préparé. IA (`prep_session`) : ce riz passe de `ingredients` à `cook_same_day` du repas, consigne
    « jamais pendant la session ni dans ses quantités ; étapes du jour J commencent par cette cuisson ». Clé admise par le
    serveur (`input_keys.json`) : déployer le serveur avant les apps. Fiche du repas (`riceLeftover`) : « Cuis le riz le
    jour même, pas pendant la session : le riz cuit ne se garde pas plus de 24 h. » Empreinte du déroulé : repas
    concernés inclus (déroulés déjà écrits réécrits une fois). Cas partagés `session_prep` (`starch_cases.json`).
    Banc réel (`batch_on`, 3 semaines, déroulés écrits) : 5 sessions sur 6 avec du riz exclu, aucune ne le cuit, chaque
    repas concerné commence par « Cuire <quantité> de riz basmati cru » au jour J ; « À préparer » = riz des 24 h
    seulement. Écart moyen aux cibles 3,40 / 3,28 / 2,23 % (moyenne 2,97 %, référence batch ≈ 3,0 %) ; appels par
    semaine inchangés (1 semaine, 1 choix Ciqual, 0 reprise ; + 1 `prep_session` par session, comme dans l'app).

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
  repas liés (riz des repas liés : FR-3313).
- Œuf écrit en pièce sans poids : repas non rapproché (FR-1003), œufs non ajustés. Œuf en g non multiple de 60 g : ramené
  au multiple le plus proche (un œuf au moins).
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

## Notes du 2026-12-16 : prise de masse robuste à une composition riche en protéines
Cause (rejeu sans appel des semaines enregistrées ; transport du banc corrigé : réponses « jour » rendues par
`day_offset` et dans l'ordre d'arrivée enregistré, sinon les rapprochements Ciqual du second appel groupé se mélangent) :
- Semaine 2 (P 18,8 / G 17,9, pire jour 29) : jours 1, 4 et 6 déjà régénérés (glucides à plus de 25 %) ; les reprises
  étaient bonnes (protéines 125 à 129 g, glucides 513 à 528 g) mais celles des jours 1 et 4 écartées : chacune ajoutait
  une répétition (bœuf + pâtes une 3e fois, poulet au-delà du plafond), et une reprise de cible ne devait ajouter aucune
  répétition. L'IA ne connaissait pas les compositions des autres jours.
- Jours 0, 2, 3 et 5 (protéines + 16 à + 21 %, glucides - 14 à - 18 %) jamais régénérés : pas de seuil haut sur les
  protéines. Composition en cause : féculents porteurs de protéines (59 à 74 g par jour : flocons, pâtes et pain
  complets, lentilles) et 5 sources denses par jour (fromage blanc 3 fois, whey 2 fois, viande) ; le levier protéines
  au plancher (viande à 60 g) ne pouvait plus rien retirer sans couper les féculents.

Correctifs (iOS, Android, prompt serveur régénéré) :
- Prompt `system` : règle « glucides élevés » (targets.carbs_g au moins 3,5 fois targets.protein_g : seule la prise de
  masse du banc, 4,4 ; budget serré 3,4 non concerné) : protéines déjà apportées par les féculents chiffrées, 3 sources
  denses par jour au plus, whey et fromage blanc ou skyr une fois par jour chacun, collations glucidiques, féculents
  surtout riz, pâtes, semoule, pommes de terre, légumineuses dans 2 repas de la période au plus ; prime sur les consignes
  de budget_guide sur la protéine de chaque repas, les laitages aux collations et les légumineuses. Aucune clé
  d'entrée ni champ de réponse nouveau.
- Régénération (spec 010, FR-1005) : jour aux protéines au-dessus de 120 % de la cible après ajustement = hors cible
  (`Totals.proteinExcessRatio`). Toujours une seule régénération par jour, en parallèle, sans appel de plus que ceux des
  jours concernés.
- Retour chiffré (`previous_attempt_feedback`) : au-delà de 110 % de protéines, d'où elles viennent (`ProteinLoad` :
  protéines des féculents, 4 sources denses les plus chargées avec repas et grammes, légumineuses à remplacer par riz,
  pâtes, semoule ou pommes de terre, glucides manquants) ; pour tout jour régénéré, compositions et protéines principales
  déjà au maximum sur les autres jours (`PromptBuilder.dayVarietyFeedback`).
- Acceptation : un jour régénéré qui ne serait plus à régénérer et se rapproche des cibles est gardé même avec une
  répétition de plus (nutrition avant variété), jamais avec du poisson en conserve en trop. Sinon règle inchangée.
- Cas partagés : `shared/fixtures/protein_excess_cases.json` (seuil 120 %, retour chiffré exact, rappel de variété),
  joués par `ProteinExcessTests` (iOS) et `ProteinExcessCasesTest` (Android). Goldens inchangés (aucun cas au-delà
  de 120 %), `backend/prompts/system.txt` régénéré.

Variantes écartées (rejeu des semaines « finales » 1 à 3, même code sinon) :
- Plancher du levier protéines abaissé quand les protéines dépassent la cible de plus de 10 % : 0,4 → semaine 2
  P 14,3 / G 16,4, pire jour 23,8 ; 0,3 → P 12,1 / G 15,3, pire 20,6 ; semaine 1 6,42 → 4,48. Mais viande à 30-45 g
  par repas pour une prise de masse (60 g au plancher actuel) : portions absurdes, et la semaine 2 reste hors critères.
- Seuil de régénération à 115 % : + 1 jour régénéré en semaine 1, + 4 en semaine 2 (contre 0 et + 1 à 120 %) ; sur la
  2e semaine exploratoire, P 7,4 / G 7,0 à 115 % contre 9,0 / 10,4 à 120 % : gain réel mais 2 appels de plus, pour une
  semaine déjà dans les critères. 120 % rejoint le critère « pire jour ≤ 20 % ».
- Sans l'acceptation assouplie (règle seule de variété), semaine 2 rejouée inchangée (18,8 / 17,9 / pire 29,4) ;
  avec : P 10,9 / G 11,4 / pire 21,4 (le jour 3, désormais régénéré, n'a pas de réponse enregistrée : jour gardé tel
  quel dans le rejeu).

Mesure (banc réel, mode clé, 11 semaines au total pour cette passe dont 2 exploratoires ; écarts moyens kcal / P / G / L
en %, moyenne des 4, pire jour) :

| Semaine | Avant (1a39f9a) | Maintenant |
|---|---|---|
| prise de masse 1 | 1,2 / 11,2 / 12,2 / 1,0 = 6,42 (15,9) | 0,6 / 1,7 / 4,9 / 1,8 = 2,25 (9,6) |
| prise de masse 2 | 3,8 / 18,8 / 17,9 / 4,3 = 11,22 (29,4) | 0,5 / 4,0 / 6,2 / 1,3 = 2,97 (7,4) |
| prise de masse 3 | 0,8 / 4,1 / 8,7 / 2,0 = 3,91 (10,5) | 1,0 / 1,7 / 4,9 / 0,8 = 2,07 (6,9) |
| prise de masse 4 | | 1,5 / 4,7 / 6,6 / 3,3 = 4,02 (9,2) |
| sèche homme | 2,36 (6,9) | 2,66 (7,8) |
| maintien femme | 2,64 (7,3) | 2,83 (6,8) |
| foyer de 2 | 2,89 (7,4) | 2,75 (7,3) |
| budget serré | 3,50 (13,0) | 2,51 (6,6) |
| batch cooking | 2,79 (8,3) | 3,04 (7,8) |
| 6 profils (1re semaine) | 3,43 | 2,67 |

- Semaines exploratoires (prise de masse, avant la version finale) : règle de prompt moins directive et seuil 115 % :
  3,55 (pire 14,3, 2 jours régénérés, gardés) ; règle finale et seuil 115 % : 4,26 (pire 11,1, 2 jours régénérés, gardés).
- Composition proposée par l'IA (prise de masse, version finale) : fromage blanc ou skyr 0 à 7 fois par semaine (14 à
  21 avant), whey 7 (7 à 14), légumineuses 0 (0 à 3). Protéines déclarées encore 132 à 171 g : l'IA garde un excès
  déclaré, mais porté par des sources que le solveur ajuste.
- Acquis : 0 riz sous 40 g cru (min 40, médiane 160 g sur 44 repas), pain en unités entières (53/53 lignes), aucun pain
  orphelin sans astuce (7 sans compter l'astuce), aucun jour sans féculent souple, whey toujours à 15 ou 30 g.
- Appels par semaine (avant → maintenant) : prise de masse 3,3 → 6,5, autres profils 6,6 → 6,4 ; sur 4 prises de masse
  et 5 autres profils, 5,15 → 6,44 (+ 1,3). Le seuil des protéines n'a déclenché aucune régénération dans les 9
  semaines finales (2 par semaine exploratoire) ; la hausse vient des remplacements de variété des prises de masse (0, 0
  et 0 repas avant ; 3, 1, 4 et 6 maintenant) : moins de sources de protéines par jour, l'IA concentre les déjeuners et
  dîners sur poulet et dinde (6 à 8 repas de poulet sur 14). Piste non mesurée : borner la préséance de la règle
  « glucides élevés » sur budget_guide aux trois consignes citées en rappelant que main_protein_max_meals et la variété
  restent dues. Durée d'une semaine : 21 à 36 s avant, 31 à 41 s maintenant (prise de masse).


## Notes du 2026-12-20 : restes de riz dans les courses et la session, œufs entiers
Problème mesuré avant (prise de masse) : œufs comptés en pièces, fixes pour le solveur ; l'IA en met au déjeuner et au
dîner, jours à lipides + 43 à 54 %, glucides - 25 à - 39 %, protéines + 25 à 39 %, régénérés. Correctif : FR-3311.
Restes de riz : FR-3312 (courses), FR-3313 (session) ; tests UI : FR-3310.

Cas partagés (`starch_cases.json`, `egg_adjust`), même jour avant et après (autres pièces, banane, toujours fixes) :
- prise de masse, 3 œufs au déjeuner et au dîner : avant, P / G / L 129 / 489 / 73 g pour 126 / 553 / 56 (lipides + 30 %,
  régénéré) ; après, 2 + 2 œufs, 127 / 518 / 62 g, dans les cibles ;
- prise de masse, cas mesuré (4 œufs midi et soir, poulet, fromage blanc deux fois ; proposé : P + 41 %, G - 42 %,
  L + 80 %) : avant, P + 25 %, G - 29 %, L + 52 %, régénéré ; après, 2 + 2 œufs, P + 8 %, G - 15 %, L + 14 %, gardé ;
  sources denses du retour chiffré : poulet, fromage blanc, œuf ;
- sèche, 2 œufs au petit-déjeuner : avant, kcal + 12 % (régénéré) ; après, 3 œufs, kcal + 8,5 %.

Banc réel (`LiveStarchBenchTests`, mode clé, 6 profils, une semaine chacun, 6 semaines facturées). Réponses et script de
résumé des passes précédentes introuvables : réécrits, réponses de cette passe enregistrées puis rejouées sans appel
avec le solveur d'avant (3204afa) et celui-ci. Écart d'un jour : |total - cible| / cible ; « pire » : plus grand écart
d'une macro sur un jour, en points.

| Profil | kcal / P / G / L = moyenne des 4 (pire) |
|---|---|
| sèche homme | 1,14 / 0,54 / 5,53 / 3,12 = 2,58 (7,3) |
| maintien femme | 0,95 / 0,12 / 5,87 / 3,87 = 2,70 (8,3) |
| prise de masse | 0,53 / 0,79 / 4,47 / 2,04 = 1,96 (8,9) |
| foyer de 2 | 1,82 / 0,39 / 5,59 / 1,47 = 2,32 (6,9) |
| budget serré | 0,57 / 0,71 / 2,81 / 1,43 = 1,38 (6,6) |
| batch cooking | 2,03 / 0,78 / 4,32 / 2,38 = 2,37 (7,4) |
| 6 profils | 2,22 (avant, 2026-12-16 : 2,67) |

- Rejeu des mêmes réponses : solveur d'avant 2,26, celui-ci 2,23 ; seul le foyer de 2 change (2,35 → 2,18 : un
  petit-déjeuner passe de 1 à 2 œufs, lipides 2,31 → 1,26 %). Œufs proposés : 7 lignes sur 3 profils (petits-déjeuners,
  un déjeuner, deux dîners) ; aucun au déjeuner et au dîner de la prise de masse cette semaine : le cas mesuré avant
  n'est couvert que par les cas partagés.
- Acquis tenus : riz min 40 g cru (médiane 70 g, 28 repas), pain en unités entières (27 lignes), whey à 15 g (prise de
  masse), aucun jour régénéré.
- Appels par semaine (hors rapprochements Ciqual) : 6,67 (1 appel semaine, 0 à 9 remplacements de repas pour la
  variété) ; identiques en rejeu avec le solveur d'avant (aucune réponse manquante) : les œufs n'ajoutent aucun appel.
  2026-12-16 : 6,44 ; l'écart vient des remplacements de variété proposés par l'IA, pas du solveur.
