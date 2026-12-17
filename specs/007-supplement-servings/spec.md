# Feature Specification: Protéines par dose des compléments

**Feature Branch**: `007-supplement-servings`

**Created**: 2026-11-12

**Status**: Draft

**Input**: User description: « Pour la whey, pouvoir préciser le nombre de g de protéines par scoop : la mienne
c'est 24 g, il y en a de plus élevées, de plus faibles. »

Suite : « Il manque glucides, lipides et kcal pour la whey ; pour la créatine, "protéines par dose" n'a pas de
sens : adapter à chaque complément. »

## Requirements *(mandatory)*

- **FR-601**: Chaque complément a une nature : « apporte des macros » (whey, caséine, gainer, barres) ou « dose
  simple » (créatine, vitamines, oméga-3…), déduite du nom et modifiable.
- **FR-602**: Macros : taille de dose (g), kcal, protéines, glucides, lipides par dose. Dose simple : quantité
  par prise, unité (g, mg, µg, ml, gélule, comprimé, sachet), prises par jour. Résumé sous le nom.
- **FR-604**: `owned_supplements` envoyé en objets `{name, kind, serving_g?, kcal_per_serving?,
  protein_g_per_serving?, carbs_g_per_serving?, fat_g_per_serving?, dose?, doses_per_day?}` ; macros calculées
  au prorata de la dose ; dose simple sans macro, prise placée dans les étapes d'un repas.
- **FR-603**: Détail stocké par nom normalisé (`supplementInfoData`), effacé quand vide ; migration légère
  V5 → V6 (`Preferences` V5 figées).
- **FR-605** (2026-12-15) : complément « apporte des macros » toujours en g dans un repas. L'IA écrivait parfois le
  nombre de doses (« Whey | 1 g », « 1,25 g (1,25 g) », « 1.5 g (45 g) ») ou des pièces (« 0.5 piece (15 g) ») :
  1 g de whey comptait 0,8 g de protéines au lieu de 24. Consigne : quantité = nombre de doses × serving_g
  (« Whey | 30 g » pour une dose, « Whey | 15 g » pour une demi-dose ; sans serving_g, une dose = 30 g), jamais le
  nombre de doses ; « 1 scoop de 30 g » reste réservé aux étapes de la recette. Normalisation par l'application au
  rapprochement (`NutritionResolver`, iOS et Android) : en g ou ml, quantité ≤ 4 et sous le quart d'une dose → nombre
  de doses × taille de dose ; en pièces → pièces × taille de dose saisie (sinon poids de la pièce, sinon 30 g) ;
  arrondi au gramme. Quantité plausible (5 g et plus, ou dès le quart d'une dose) et complément « dose simple » :
  inchangés. Macros calculées sur la quantité normalisée.
- **FR-606** (2026-12-15) : ajustement des portions (spec 010, FR-1005) : complément à macros avec taille de dose
  saisie posé par demi-dose (une demi-dose au moins), dans le levier protéines, avant les autres ingrédients et
  comme les féculents rigides (spec 033, FR-3303) ; plus jamais fixe à la quantité de l'IA. Macros recalculées.
  Cas partagés iOS / Android : `shared/fixtures/supplement_cases.json`.
