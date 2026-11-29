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
- FR-2703 Reprise des jours trop chers : déclenchée au-dessus du plafond (budget + tolérance), sans appel de
  plus qu'avant ; visée sur le budget, pas le plafond. Un jour régénéré n'est gardé que si la semaine coûte
  moins (un jour moins cher à manger peut ouvrir des paquets).
- FR-2704 Barre du budget : zone de tolérance du budget au plafond, repère entre les deux ; plein = mangé
  cette semaine, clair jusqu'au ticket = stock pour la suite ; couleur selon le montant comparé (vert dans
  le budget, ambre dans la tolérance, rouge au-delà).
- FR-2705 Achats malins (`prices.json`, `swaps`, produits par `tools/prices/foods.json`, clé `smart_buy`) :
  produit cher acheté sous la forme d'un équivalent moins cher, même viande, préparation simple. Prix des
  repas, ligne de courses et ticket au prix de l'équivalent, quantité ramenée à la part gardée après parage.
  La recette garde son nom ; la ligne de courses affiche l'équivalent et le conseil de préparation.
  Premier cas : filet mignon → rôti de porc, 85 % gardés (hypothèse : gras et parures), « dégraisse,
  détaille en portions et congèle dès les courses ».

## Hors champ
- Consigne à l'IA sur le ticket (partage d'ingrédients entre jours) : la règle « finis le paquet » existe déjà.
- Étape de parage dans la session de batch cooking.

## Statut au 2026-11-29
Implémenté : `BudgetBasis`, `SmartBuy` (ShreddishCore, testés), réglage, barre, ligne de courses.
