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
- FR-2703 Courses au-dessus du plafond après génération : les repas les plus chers (assez pour combler l'écart
  au budget en divisant leur coût par deux, 6 au plus ; recettes sauvegardées et repas de session exclus)
  renvoyés à l'IA en parallèle, avec le total des courses, le budget, le coût du repas et ses ingrédients
  chers, un plafond pour le remplaçant et les ingrédients déjà achetés pour la semaine (à réutiliser).
  Remplaçant gardé si la semaine coûte moins, sans s'écarter des cibles du jour ni répéter un plat. Visée :
  le budget, pas le plafond. Jamais la semaine entière.
- FR-2703b Encore au-dessus du plafond : l'avertissement (pleine largeur) propose « Réduire le coût », même
  reprise sur le planning enregistré, repas mangés ou sautés gardés.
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

## Statut au 2026-11-29
Implémenté : `BudgetBasis`, `Cut`, `SmartBuy`, `SmartBuyChoices` (ShreddishCore, testés), réglage, barre,
proposition et ligne de courses.
