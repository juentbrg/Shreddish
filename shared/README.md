# Règles et données partagées iOS / Android (spec 030)

Une seule source par règle. L'app Android lit ces fichiers au build ; l'app iOS les vérifie par ses tests.

| Fichier | Source | Vérification |
|---|---|---|
| `rules/allergens.json` | `Allergen.swift` | `SharedRulesTests` (`SHREDDISH_WRITE_SHARED=1 swift test --filter SharedRules` pour réécrire) |
| `rules/diets.json` | `Diet.swift` | idem |
| `fixtures/allergy_cases.json` | écrit à la main | joué par les tests iOS et Android |
| `fixtures/diet_cases.json` | écrit à la main | idem (régimes, normalisation du texte) |
| `fixtures/meal_order.json` | écrit à la main | idem (ordre des repas du jour) |

Données de référence lues telles quelles, hors de ce dossier :
- `ios/Packages/ShreddishCore/Sources/ShreddishCore/Resources/ciqual.json` : table Ciqual 2025 (ANSES).
- `ios/Packages/ShreddishCore/Sources/ShreddishCore/Resources/prices.json` : prix et formats.
- `backend/prompts/` : consignes de l'IA et clés d'entrée (`PromptExportTests`).

Une règle modifiée : changer le code Swift, réécrire les fichiers, ajouter un cas dans `fixtures/`, puis porter
le changement en Kotlin (mêmes cas verts des deux côtés).
