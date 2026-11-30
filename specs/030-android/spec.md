# Spec 030 : app Android, portage complet

Statut : brouillon (2026-11-30). Sortie prévue en même temps que l'app iOS.

## Objectif
App Android native, fonctionnellement identique à l'app iOS dans son état au 2026-11-30 (specs 001 à 029),
hors fonctionnalités propres à Apple. Mêmes règles, mêmes données de référence, même serveur. Aucune
divergence de comportement tolérée sur les règles métier : elles sont partagées et testées des deux côtés.

## Choix techniques
- Kotlin, Jetpack Compose, Material 3 habillé aux couleurs et polices de l'app (DM Sans, Bricolage Grotesque),
  thème clair et sombre.
- Base locale Room (équivalent de SwiftData), migrations versionnées et testées dès la première version.
- Coroutines et Flow ; architecture par écran (ViewModel) ; injection manuelle.
- Android 8.0 (API 26) au minimum, cible API 35 ; téléphones seulement en V1.
- Dossier `android/` à la racine du dépôt ; Gradle Kotlin DSL.
- Données et règles partagées lues dans le dépôt (voir « Règles partagées »), jamais recopiées à la main.

## Périmètre : à porter à l'identique
- Accueil, profil, avertissement médical, calcul des cibles (Mifflin-St Jeor, activité détaillée, entraînement)
  et réglage des macros (001, 002).
- Calibration par pesées et journal (002) ; dépense active : voir « Équivalents Android ».
- Préférences : budget, tolérance, magasin, région et devise, allergies, aliments bannis et aimés,
  équipement, compléments et doses, régimes, jeûne intermittent, structure de la journée, base du budget
  (003, 004, 007, 015, 024, 026, 027).
- Génération : semaine, période choisie, jour régénéré, repas remplacé, courses allégées, ingrédients à
  écouler, recettes sauvegardées replacées, batch cooking, flux en direct, écran « semaine prête »
  (001, 006, 010, 013, 014, 021, 025, 017 FR-1717).
- Validation locale des réponses de l'IA : garde-fous (quantités, prix, répétitions), régimes et casher,
  allergies (familles d'allergènes, foyer, étapes, produit acheté, aliment Ciqual), coûts, heures (010, 017).
- Pipeline Ciqual : rapprochement, macros recalculées, portions ajustées, huile ajoutée, recettes rédigées en
  arrière-plan (010).
- Courses : liste par produit acheté, rayons, formats et prix, pièces entières, achats malins, report des
  restes, validation, ticket réel, export et partage, prix par région calibrés sur les tickets
  (005, 008, 011, 012, 013, 018, 019, 020, 024, 027).
- Journal : repas mangés (entier ou en partie), extras, journal rapide (Ciqual, code-barres Open Food Facts
  avec allergènes et traces, favoris, récents), bilan de la semaine (017 FR-1716).
- Poids, mensurations, photos de progrès, carte progrès (courbe sans kilos par défaut) (017).
- Foyer : membres, portions, profils, pesées, allergies, journal par membre (017 FR-1704).
- Recettes sauvegardées et recettes perso, modification d'un repas (014, 017 FR-1705).
- Cartes partageables (semaine, courses, progrès) au format story (017 FR-1718).
- Rappels locaux (016), file des actions IA hors ligne (017 FR-1702).
- Confidentialité : accord avant le premier envoi à l'IA, export RGPD, suppression totale, textes légaux
  identiques au site (017 FR-1714, 029).
- Interface en 5 langues (fr, en, es, de, it), mêmes textes que l'app iOS.
- Abonnement : mêmes formules et prix, essai de 7 jours une fois par compte, codes d'offre, écran d'achat à la
  première action IA (017 FR-1715) ; voir « Équivalents Android ».

## Équivalents Android
- Achats : Google Play Billing (abonnement mensuel et annuel, offre d'essai 7 jours, codes promo Play).
  Identifiant d'installation transmis à l'achat (`obfuscatedAccountId`), comme `appAccountToken` sur iOS.
  Jeton d'achat envoyé au serveur (spec 028, adaptée : voir « Serveur »).
- Code-barres : CameraX + ML Kit (lecture sur l'appareil, rien d'envoyé hors Open Food Facts).
- Rappels : notifications locales planifiées (AlarmManager exact si autorisé, sinon WorkManager), canal par
  type de rappel, actions « Mangé » comme sur iOS.
- Stockage du jeton d'installation : Keystore (EncryptedSharedPreferences), jamais sauvegardé dans le cloud.
- Demande de note : Play In-App Review, mêmes conditions (5 jours suivis, 4 mois entre deux demandes).
- Partage : image générée de la carte, feuille de partage Android.
- Clé OpenAI de développement : fournie au build comme sur iOS (spec 009), jusqu'au branchement du serveur.

## Hors champ (propre à Apple)
- Apple Watch et complication ; Apple Santé. Health Connect (équivalent Android : poids, dépense active,
  apports) : à décider, absent de la V1 sauf décision contraire.
- iCloud (non implémenté sur iOS non plus).

## Règles partagées
Une seule source par règle ; l'app Android lit les fichiers du dépôt au build (copiés dans ses ressources par
Gradle). Côté iOS, un test vérifie que chaque fichier exporté correspond au code Swift.
- `shared/rules/allergens.json` : 14 familles (synonymes 5 langues, aliments, mentions permises,
  qualificatifs, mots ambigus dans les étapes, étiquettes Open Food Facts).
- `shared/rules/diets.json` : régimes (mots interdits, mentions permises, qualificatifs, règle casher).
- `shared/fixtures/allergy_cases.json`, `shared/fixtures/diet_cases.json` : cas attendus, joués par les tests
  des deux apps.
- Données de référence existantes, lues telles quelles : table Ciqual (`ciqual.json`), prix et formats
  (`prices.json`), consignes de l'IA et clés d'entrée (`backend/prompts/`).
- Toute règle encore écrite seulement en Swift (validateur, calculs nutritionnels, budget, courses) est portée
  en Kotlin avec ses tests : mêmes cas, mêmes valeurs attendues.

## Serveur
- Installation : plateforme déclarée à l'enregistrement (`ios` ou `android`), affichée dans le back-office
  (pastille) et séparée dans les statistiques.
- Preuve d'achat Google Play : jeton vérifié auprès de Google (API Android Publisher, compte de service),
  notifications temps réel (RTDN, Pub/Sub en push) ; même modèle d'abonnement que pour Apple.
- Branchement des deux apps au serveur : après la mise en production (domaine), pas avant.

## Critères de succès
- SC-3001 : chaque écran iOS a son équivalent Android, hors liste « Hors champ ».
- SC-3002 : cas partagés (allergènes, régimes) verts sur les deux plateformes.
- SC-3003 : une même réponse de l'IA donne le même planning (plats, quantités, macros, coûts) sur les deux
  apps.
- SC-3004 : migrations Room testées depuis la première version publiée.

## À décider
- Health Connect en V1 ou plus tard.
- Tablettes et pliables : mise en page adaptée en V1 ou plus tard.
