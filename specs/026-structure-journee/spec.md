# Spec 026 : structure de la journée

## Contexte
Nombre de repas par jour seulement : l'IA choisit les moments et les heures (ex. déjeuner, collation,
collation, dîner pour quelqu'un qui mange déjeuner, collation, dîner, collation). Demande : choisir sa
structure (jeûne intermittent, « un repas, une collation »).

## Exigences
- FR-2601 Préférences repas → « Structure de la journée » : Automatique (défaut, comportement actuel) ou
  Manuel. Manuel : une ligne par repas, autant que le nombre de repas par jour, moment et heure ajustables ;
  départ calé sur le nombre de repas (sans jeûne : heures habituelles) et sur la fenêtre de jeûne (premier
  repas = déjeuner, heures réparties dans la fenêtre) ; recalé quand l'un ou l'autre change.
- FR-2602 Le nombre de repas par jour et le jeûne restent les réglages de référence (rien n'est grisé).
- FR-2603 Envoyée à l'IA (`day_structure` : type et heure, dans l'ordre) : chaque jour suit ces repas.
- FR-2604 Recalage sans appel de plus, pour chaque jour généré ou régénéré : le n-ième plat d'un moment
  (par heure annoncée) prend la n-ième case de ce moment ; plats restants sur les cases restantes dans
  l'ordre des heures ; moment et heure repris de la case. Prime sur la fenêtre de jeûne. Repas remplacé :
  garde l'heure de sa case.
- FR-2605 Gardée dans les réglages de l'appareil (UserDefaults) : un champ de plus dans les préférences
  enregistrées rend la base de l'iPhone illisible sans version de schéma figée (vérifié sur une copie, le
  2026-11-29). Exportée (RGPD), effacée par « Supprimer toutes mes données ».

## Statut au 2026-11-29
Implémenté : `DaySlot`, `DayStructure` (ShreddishCore, testés), section des préférences, test UI.
