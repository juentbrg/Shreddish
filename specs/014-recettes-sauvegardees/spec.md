# Spec 014 : recettes sauvegardées, replacées dans une semaine suivante

Rédigée a posteriori le 2026-11-27 d'après le code.

## Problème
Un repas qui a plu disparaît avec son planning ; impossible de le redemander à l'IA la semaine suivante.

## Exigences
- FR-1401 : signet dans la fiche d'un repas : « Sauvegarder la recette » / « Retirer des recettes » ; désactivé
  tant que la recette n'est pas rédigée. Rapprochement par nom normalisé (singulier).
- FR-1402 : recette sauvegardée = copie du repas (`SavedRecipe`, SchemaV8, migration légère depuis V7) : type,
  nom, ingrédients, étapes, temps, coût, macros, date ; survit à la suppression du planning.
- FR-1403 : onglet Recettes : grille triée de la plus récente à la plus ancienne, recherche par nom, filtre
  Toutes / Matin / Midi, soir / Collations ; carte : kcal, prix, macros P · G · L.
- FR-1404 : fiche d'une recette : ingrédients, étapes, interrupteur « Pour la semaine prochaine » (`isQueued`,
  badge « Semaine pro. » sur la carte, compteur en tête de liste) ; retrait avec confirmation, ou par menu contextuel.
  - 2026-12-08 : retrait par menu contextuel (appui long dans la grille) confirmé aussi, iOS et Android.
- FR-1405 : feuille « Planifier » : section « Recettes à replacer » si au moins une recette sauvegardée ;
  cochées par défaut celles mises en attente, sélection modifiable.
- FR-1406 : `recipes_to_include` envoyé à l'IA : type, nom, ingrédients (nom, quantité, unité), sans étapes.
  Règle du prompt : chacune placée une fois, à son type de repas, même nom et mêmes ingrédients, quantités
  ajustées aux cibles seulement si besoin.
- FR-1407 : repli jour par jour : la n-ième recette envoyée au jour n mod 7.
- FR-1408 : étapes de la recette reprises si le repas généré porte le même nom et les mêmes ingrédients
  (même unité, quantités à ±10 %) ; sinon rédigées pour les nouvelles quantités.
- FR-1409 : génération réussie : recettes replacées retirées de l'attente ; échec : attente conservée.
- FR-1410 (2026-12-01) : « Remplacer ce repas » ouvre « Une envie particulière ? » : envies (FR-1411) puis
  « Autre idée, au hasard » / « Trouver une idée » (IA), ou « Ou une de tes recettes » (si au moins une). Recette
  choisie placée sans IA : type et heure de la case gardés, portions ajustées aux macros restantes du jour, coût
  recalculé, étapes gardées si les quantités restent à ±10 %, sinon réécrites ; annulable comme un remplacement.
  Recettes proposées : même moment d'abord, sans allergie du foyer, régime enfreint ni aliment banni.
- FR-1411 (2026-12-01) : envies tirées d'une liste fermée de 32 valeurs (`Craving` : épicé, rapide, asiatique,
  poisson…) par autocomplétion (nom contenant le texte tapé, accents ignorés, 5 suggestions, 3 envies au plus) ;
  envies contraires à un régime ou à un aliment banni jamais proposées. Envoyées à l'IA comme identifiants
  (`cravings`, task `replace_meal`), jamais le texte tapé ; règle du prompt : à suivre au mieux, sans passer avant
  les autres contraintes. Gardées avec l'action hors ligne. Serveur : valeurs hors liste refusées (spec 023, FR-2312).

## Hors champ
- Création et modification d'une recette à la main (spec 017).
