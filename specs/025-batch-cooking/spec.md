# Spec 025 : batch cooking qui suit la semaine

## Contexte
Spec 001 FR-014 : réglage « batch cooking », 1 à 2 sessions avec étapes et durée. Constat au 2026-11-28 :
- étapes de session écrites dans l'appel semaine, avant l'ajustement des portions : quantités fausses ;
- jours régénérés après coup (hors cible, trop chers) : liens repas ↔ session effacés, plats sans rapport ;
- recettes des repas préparés écrites comme des repas cuisinés de zéro ;
- page « Batch cooking » : texte générique, rien sur les repas couverts, les quantités ni la conservation.
Objectif : semaine pensée pour le batch cooking (composition, périssables), page calculée depuis les repas
réels, sans aucun réglage de plus (app « sans prise de tête »).

## Exigences
- FR-2501 Composition (consignes de l'appel semaine) : plats qui se gardent et se réchauffent sans perte
  (mijotés, currys, chilis, gratins, boulettes, poulet rôti, légumes rôtis, féculents et légumineuses cuits,
  soupes, sauces) ; composants partagés entre repas d'une même session (une base, plusieurs plats) ; éléments
  qui se dégradent (crudités assaisonnées, salade verte, avocat, croustillant, œufs au plat, poisson poêlé)
  préparés le jour même, hors session ; petit-déjeuner et collations hors session sauf s'ils se gardent.
- FR-2502 Conservation : repas d'une session mangés au plus 3 jours après la session (session jour D :
  jours D à D + 3). Au-delà : deuxième session. Période de 5 jours ou plus : 2 sessions ; 4 jours ou moins :
  1 session. Repères : « consommez [...] dans les 3 jours les restes des repas faits maison » ; « ne pas
  laisser refroidir plus de 2 h à température ambiante » ; « répartir en petites quantités peu épaisses »
  (Santé publique France, Manger Bouger, sante.fr, 2022).
- FR-2503 Réparation sans appel de plus : repas lié à une session absente, mangé avant elle ou plus de
  3 jours après : lien retiré ; session avec moins de 2 repas liés : retirée (repas gardés, sans lien).
- FR-2504 Régénérations : jours avec des repas de session jamais régénérés pour la cible ou le budget
  (comme les jours avec une recette sauvegardée) ; portions ajustées comme les autres jours.
- FR-2505 Déroulé écrit après les portions finales : un appel par session (tâche « prep_session »), avec
  les ingrédients finaux des repas liés multipliés par les portions du foyer : étapes ordonnées et menées en
  parallèle (four et plaques en même temps), quantités exactes, refroidissement et mise en boîtes ; pour
  chaque repas lié, 2 à 5 étapes du jour J (réchauffer, assembler, finir le frais) qui remplacent sa
  recette. Repas liés exclus de la rédaction de recette. Déroulé réécrit quand les repas liés changent
  (remplacement, régénération du jour). Appels par semaine : 1 par session (au plus 2), en échange des
  appels de recette des repas liés (au moins 2 par session) : jamais plus d'appels qu'avant.
  Correctif du 2026-12-20 (iOS) : empreinte du déroulé calculée par `Hasher`, graine différente à chaque lancement :
  déroulé réécrit (appel IA) et progression des étapes perdue à chaque ouverture de l'app. Remplacée par FNV-1a 64 bits
  stable (`BatchPlan.StableHash`). Android déjà stable. Déroulés existants réécrits une fois après la mise à jour.
- FR-2506 Page d'une session, calculée depuis le planning :
  - jour, durée, nombre de repas, jours couverts, « à manger d'ici le <jour> » ;
  - à préparer : ingrédients des repas liés additionnés par produit, quantités du foyer ;
  - déroulé à cocher (coches gardées sur l'appareil), avancement ;
  - repas préparés, par jour, ouvrables ;
  - conservation : 2 h maximum avant le frigo, petites boîtes peu épaisses, 0 à 4 °C, 3 jours.
- FR-2507 Détail d'un repas lié : « Préparé pendant <session> », étapes du jour J.
- FR-2508 Contrat IA : schéma `PrepSessionResponse`, tâche `prep_session`, recopiés côté backend
  (spec 023 : schéma admis pour le ticket recette, clés d'entrée). Sessions stockées en JSON
  (`prepSessionsData`) : champs nouveaux facultatifs à la lecture, aucun modèle SwiftData modifié.

## Hors champ
- Congélation des repas au-delà de 3 jours (décongélation, rappels la veille).
- Choix du jour de batch par l'utilisateur (réglage supplémentaire).

## Vérification
- Core : réparation (FR-2503), contenu calculé de la page (FR-2506), fixtures d'export.
- App : génération simulée avec batch (liens gardés, jours protégés, déroulé écrit).
- Qualité : une génération réelle (facturée) avec batch, après accord de l'utilisateur.
