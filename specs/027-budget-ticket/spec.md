# Spec 027 : budget sur le ticket, achats malins

## Contexte
Panier à 109,70 € pour un budget de 80 € : la génération visait ce qui est mangé dans la semaine (ticket moins
le stock gardé, spec 013), pas ce qui est payé en caisse. Pour l'utilisateur, la tolérance doit absorber un
léger surcoût, pas servir de cible. Autre cas : filet mignon de porc (19 €/kg) acheté en rôti de porc
(environ 7 €/kg), dégraissé, détaillé et congelé à la maison ; réflexe que l'app doit avoir sans le demander
dans le prompt.

## Exigences
- FR-2701 Préférences → Budget courses → « Le budget couvre » : le ticket de caisse (défaut) ou ce que je
  mange (ticket moins le stock gardé). Réglage de l'appareil (UserDefaults, pas de champ de schéma), exporté
  (RGPD), effacé par « Supprimer toutes mes données ».
- FR-2702 Le montant comparé au budget suit le réglage partout : avertissements de génération, reprise des
  jours trop chers, pastille et barre de l'onglet Courses, carte de la semaine, carte de partage.
- FR-2703 Courses au-dessus du plafond après génération (amendé le 2026-11-30) : avertissement seulement, aucun
  appel de plus ; la reprise passe par « Réduire le coût » (FR-2703b). Reprise : 3 tours au plus, 6 repas au
  plus par tour. Chaque tour part des lignes de courses (paquets entiers) classées par coût par repas qui les
  utilise, la plus haute d'abord, et prend leurs repas du plus cher au moins cher jusqu'à couvrir l'écart au
  budget ; recettes sauvegardées, repas de session et repas verrouillés exclus. Chaque repas est renvoyé à l'IA
  en parallèle (brouillon sans étapes) avec le total des courses, le budget, son coût, les produits à retirer
  (« Sans : … ») et les ingrédients déjà achetés. Remplaçants d'une même ligne essayés ensemble, puis un par un ;
  gardés si la semaine coûte moins, sans s'écarter des cibles du jour (protéines : 5 g au plus sous la cible)
  ni répéter un plat. Arrêt sous le plafond ou quand un tour gagne moins de 1 €. Choix des repas partagé
  iOS / Android (`BudgetReduction`, `shared/golden/budget.json`).
- FR-2703b Encore au-dessus du plafond : l'avertissement (pleine largeur) propose « Réduire le coût », même
  reprise sur le planning enregistré, repas mangés ou sautés gardés.
- FR-2707 Repères de prix (`BudgetGuide`) tirés du catalogue : sources de protéines (au moins 7 g pour 100 g et
  un quart des kcal ; boissons et aides culinaires écartées) avec leur prix pour 100 g de protéines mangées,
  hors produits exclus, allergies et régimes ; coût minimum d'un jour pour les cibles (protéines par les 4
  sources les moins chères, reste des kcal par les 3 sources d'énergie les moins chères, 400 g de fruits et
  légumes au prix médian), × 1,3 sur le ticket (paquets entiers) ou × 1,1 sur ce qui est mangé.
- FR-2708 Dès la première demande (semaine, jour, remplacement), l'IA reçoit `budget_guide` : les sources
  chiffrées, un prix plafond des protéines tiré du budget (ce qui reste du budget du jour après féculents et
  légumes, réparti sur la cible de protéines, × 1,5, jamais sous les 4 moins chères) et le minimum de la tâche.
  Consigne : protéine principale sous ce plafond, les plus chères jamais ; peu de produits différents,
  réutilisés pour finir les paquets. Les listes de produits « bon marché » écrites en dur sont retirées.
- FR-2710 Génération rapide (2026-11-30) : réponse compacte de l'IA, ingrédient en une ligne « nom | quantité
  unité » (« Œuf | 2 piece (60 g) », motif imposé par le schéma, rayon déduit par l'application) ; plat répété
  jamais motif de rejet de la semaine : les déjeuners et dîners en trop (même composition plus de 2 fois)
  remplacés un par un par un repas brouillon sans étapes (`MealDraftResponse`), jours hors cible régénérés ;
  ingrédients ambigus de toutes les reprises demandés en un seul appel. Consigne de variété alignée sur la
  composition comptée par l'application. Raisonnement « low » (« none » mesuré : semaine rejetée, kcal +7 %,
  protéines sous la cible).
- FR-2709 Avant de générer : plafond de la période sous le minimum estimé (foyer et niveau de prix compris)
  → note « Budget sous le minimum estimé… » dans « Planifier » et sous le budget dans Préférences.
- FR-2704 Barre du budget : zone de tolérance du budget au plafond, repère entre les deux ; plein = mangé
  cette semaine, clair jusqu'au ticket = stock pour la suite ; couleur selon le montant comparé (vert dans
  le budget, ambre dans la tolérance, rouge au-delà).
- FR-2705 Achats malins calculés, jamais codés par paire : chaque viande du catalogue décrit son morceau
  (`tools/prices/foods.json`, clé `cut` : animal, forme, part gardée après préparation, préparation, aliment
  Ciqual paré de référence ; `prices.json`, `cuts`). Équivalent proposé pour un produit : même animal, même
  forme (un haché ne remplace jamais un morceau), protéines à ±15 % et au plus 5 g de lipides de plus pour
  100 g paré, au moins 30 % moins cher au kg paré ; le moins cher s'il y en a plusieurs. Ajouter un produit au
  catalogue suffit à étendre les propositions. Au 2026-11-29 : filet mignon → rôti ou côtes de porc (paré à
  90 %), filet de poulet → poulet entier (60 % gardés une fois découpé). Parts gardées : estimations.
- FR-2706 Proposition, jamais imposée : carte « Astuce pour payer moins cher » en tête de liste (avant
  validation des courses), équivalent, prix au kg préparé face à l'original, préparation ; « Oui, je prends »
  ou « Non merci ». Réponse gardée pour les semaines suivantes (UserDefaults, exportée, effacée avec les
  données). Accepté : ligne recalculée (libellé, quantité ramenée à la part gardée, paquets et prix de
  l'équivalent, coches gardées ; reste d'un produit frais congelé : stock gardé, pas perdu), note sous la ligne, appui long « Revenir à : … ». Le ticket et le budget
  (génération comprise) suivent. La recette garde son nom.

## Hors champ
- Consigne à l'IA sur le ticket (partage d'ingrédients entre jours) : la règle « finis le paquet » existe déjà.
- Étape de parage dans la session de batch cooking.

## Évaluation (2026-11-30)
Banc `android/core/src/test/kotlin/app/shreddish/core/BudgetEval.kt` (vraies générations, `SHREDDISH_EVAL=3`) :
sèche 2 172 kcal / 174 g de protéines, 4 repas, 20 min, budget 55 € sur le ticket, tolérance 10 % (plafond
60,50 €). Avant : tickets 81,06 / 96,11 / 91,39 €, 8 appels.
Après (FR-2703, FR-2707 à FR-2709) : tickets 69,99 / 49,38 / 68,98 € (moyenne 62,78 € contre 89,52 €, −30 %),
protéines 171 à 178 g chaque jour (premier essai sans sources maigres : jusqu'à 143 g, corrigé), 20 à 29 appels,
3,5 à 6 min. Minimum estimé pour ce profil : 64,61 € ; 55 € déclenche la note FR-2709. Lignes restantes : poulet
entier et fromage blanc (utilisés partout, inamovibles), huile d'olive (bouteille entière, 6,23 €).

Génération (mêmes conditions, 2026-11-30) : avant 118 s, 31 appels (semaine 56 s, réduction 3 tours 36 s,
reprises par jour) ; après FR-2710 : 32 à 37 s, 4 à 7 appels, 4 400 à 6 800 jetons en sortie, protéines 171 à
176 g, tickets 58,62 / 64,09 / 69,73 € sans reprise du coût. Budget par défaut : 60 € + 10 %, note « prix moyens
nationaux » sous le budget. Semaine jour par jour en parallèle mesurée : 33 s mais 13 à 16 appels et 1,5 fois
les jetons ; écartée.

## Statut au 2026-11-29
Implémenté : `BudgetBasis`, `Cut`, `SmartBuy`, `SmartBuyChoices` (ShreddishCore, testés), réglage, barre,
proposition et ligne de courses.
