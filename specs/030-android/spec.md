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
- Android 8.0 (API 26) au minimum, cible API 36 ; téléphones seulement en V1.
  - 2026-12-10 : cible et compilation API 36 (exigence Google Play) : AGP 8.13.2, Gradle 8.14.9 (JDK 17 à 24),
    Kotlin 2.3.21, KSP 2.3.15 (KSP2), Room 2.8.4 (Room 2.6.1 ne passe pas KSP2 ; schémas inchangés). Bord à bord
    déjà en place (`enableEdgeToEdge`) ; retour prédictif actif par défaut en API 36, retours gérés par
    `BackHandler` (aucun `onBackPressed`). Google Play Billing 8.3.0 : reconnexion automatique du service,
    seuls les produits trouvés sont proposés. Release : signée par la clé d'envoi de `local.properties`
    (`release.*`) ou des variables `SHREDDISH_UPLOAD_*` si présente, sinon non signée ; refusée sans
    `backend.url` (debug et perf inchangés). Non vérifié sur appareil : retour prédictif, achat réel et reconnexion, release R8,
    Room 2.8.4 (tests de migration compilés, non lancés).
- Dossier `android/` à la racine du dépôt ; Gradle Kotlin DSL.
- Données et règles partagées lues dans le dépôt (voir « Règles partagées »), jamais recopiées à la main.

## Périmètre : à porter à l'identique
- Accueil, profil, avertissement médical, calcul des cibles (Mifflin-St Jeor, activité détaillée, entraînement)
  et réglage des macros (001, 002).
- Calibration par pesées et journal (002) ; dépense active : voir « Équivalents Android ».
- Préférences : budget, tolérance, magasin, région et devise, allergies, aliments bannis et aimés,
  équipement, compléments et doses, régimes, jeûne intermittent, structure de la journée
  (003, 004, 007, 015, 024, 026, 027). « Base du budget » retirée par la FR-2701 (texte corrigé le 2026-12-08).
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
  - 2026-12-08 : règles de texte communes. Français : espace insécable U+00A0 avant « : ; ? ! », dans
    « … » et entre un nombre et « h » ou « min » (jamais U+202F, absente de DM Sans), portée par une valeur `fr`
    explicite des xcstrings, clé inchangée ; Android lit cette valeur pour `values/`. Pluriels : variations
    `plural` des xcstrings, `<plurals>` générés côté Android, jamais de « (s) » à l'écran. Vocabulaire : « repas »
    (pas « plat »), « écart » (pas « extra »), « réserve » pour le surplus des paquets entiers (« stock » = ce que
    tu as chez toi), « Remplacer ce repas », « Régénérer la journée », un seul état vide « Pas de
    planning ». Allergènes et équipements suggérés affichés traduits, valeur enregistrée en français.
- Abonnement : mêmes formules et prix, essai de 7 jours une fois par compte, codes d'offre, écran d'achat à la
  première action IA (017 FR-1715) ; voir « Équivalents Android ».

## Équivalents Android
- Achats : Google Play Billing (abonnement mensuel et annuel, offre d'essai 7 jours, codes promo Play).
  Identifiant d'installation transmis à l'achat (`obfuscatedAccountId`), comme `appAccountToken` sur iOS.
  Jeton d'achat envoyé au serveur (spec 028, adaptée : voir « Serveur »).
  - 2026-12-08 : envoi branché, comme `EntitlementSync` iOS : `POST /v1/entitlements/verify`
    `{"store": "google_play", "purchase_token"}` après chaque achat et à chaque relecture des achats (lancement,
    retour dans l'app, « Restaurer »), une fois par couple (installation, jeton d'achat), réessayé au prochain
    retour en cas d'échec ; jeton révoqué (401) : installation réenregistrée une fois. Sans serveur au build :
    rien n'est envoyé. Sans cet envoi, le serveur répondait 402 et l'écran d'abonnement revenait en boucle.
  - 2026-12-22 : un renouvellement garde le même jeton d'achat, donc n'était jamais renvoyé. Preuve renvoyée aussi
    quand la fin d'accès connue est passée, quand la relecture du lancement ne donne aucun accès, et quand le serveur
    répond 402 alors que Google Play donne un abonnement en cours : l'action est alors relancée une seule fois, puis
    écran d'abonnement. Erreur de Google Play à la relecture des achats : état précédent gardé (avant : « pas
    d'abonnement »).
  - 2026-12-08 : bouton d'achat de l'écran d'abonnement (feuille) : l'activité est retrouvée derrière le contexte
    de la feuille ; avant, l'achat ne partait pas.
  - 2026-12-08 : bouton d'achat « en cours » (indicateur) jusqu'à la réponse de Google Play ; « Restaurer mes
    achats » ferme l'écran si un abonnement est retrouvé, sinon « Aucun abonnement à restaurer. ».
  - Limite (2026-12-08) : Google Play Billing donne à l'app la date d'achat et le renouvellement automatique,
    ni la date de fin ou de renouvellement, ni la phase d'essai (connues du serveur seulement). Réglages →
    Abonnement montre : formule ; « Essai en cours » et « Premier paiement » (ou « Fin de l'accès » si résilié)
    = achat + durée de la phase gratuite lue dans l'offre, seulement pour un achat trouvé dans l'heure qui suit
    le lancement de l'offre d'essai sur cet appareil (horloge de l'appareil ; autre appareil ou réinstallation :
    pas d'essai affiché) ; sinon « Abonné depuis le » (date d'achat) ; « Renouvellement automatique » activé ou désactivé (résilié : accès jusqu'à la
    fin de la période). Aucune date de renouvellement calculée. Réglages : « Essai en cours » ou « Actif »,
    comme iOS. À reprendre quand l'app lira l'état d'abonnement vérifié par le serveur.
- Code-barres : CameraX + ML Kit (lecture sur l'appareil, rien d'envoyé hors Open Food Facts).
  - 2026-12-14 : le code utilise le lecteur Google Play services (`GmsBarcodeScanning`, ML Kit
    `code-scanner`, `ui/journal/QuickAdd.kt`) et non CameraX : écran de visée fourni par Google Play
    services, sans permission caméra dans l'app ; lecture toujours sur l'appareil, seul le code lu part vers
    Open Food Facts. Demande Google Play services sur l'appareil (module téléchargé au premier usage).
- Rappels : notifications locales planifiées (AlarmManager exact si autorisé, sinon WorkManager), canal par
  type de rappel, actions « Mangé » comme sur iOS.
  - 2026-12-08 (FR-1611) : rappel de repas avec « Mangé » et « Sauté » : repas mis à jour sans ouvrir l'app,
    notification retirée, rappels reprogrammés. Alarme exacte quand Android le permet (« Alarmes et rappels »,
    `canScheduleExactAlarms`), sinon alarme ordinaire (quelques minutes de décalage possibles). Un canal par
    type de rappel (Repas, Pesée, Suite du planning, Batch cooking, Courses, Bilan) ; l'ancien canal unique
    est supprimé. Autorisation des notifications demandée une fois, après la création du profil (plus au
    premier lancement), comme iOS.
  - 2026-12-08 : rappels reprogrammés aussi au changement de fuseau ou d'heure, app fermée (comme au
    redémarrage). Un rappel touché n'est lu qu'une fois (plus rejoué à la rotation de l'écran). « Bilan » ouvre
    le bilan du planning qui se termine ce jour-là, même archivé depuis, et plus le planning le plus récent.
  - 2026-12-08 : « Réinitialiser l'ajustement » garde la date du jour comme dernier ajustement : l'ajustement
    automatique ne revient pas au retour dans l'app, mais 7 jours plus tard (FR-108). Saisies gardées :
    profil de l'accueil au « Retour » depuis les courses et à la rotation ; « Modifier mon profil » reprend le
    poids de « Recalculer mes cibles » au lieu de le remettre à l'ancien à l'enregistrement.
  - 2026-12-11 (spec 032 S-12) : sans « Alarmes et rappels » (Android 12+), Réglages → Notifications montre
    « Rappels à l'heure exacte » (décalage de quelques minutes possible) et ouvre le réglage de l'app ; état relu
    au retour dans l'écran. Autorisation accordée : rappels reprogrammés (diffusion
    `SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED`, app fermée comprise). Jamais `USE_EXACT_ALARM`. Petite icône
    des notifications : silhouette blanche dédiée (plus l'icône de l'app).
    Corrigé le 2026-12-22 : sans l'autorisation, le décalage va jusqu'à une heure (fenêtre d'une alarme ordinaire) ;
    texte de l'écran aligné. `setWindow` écarté : fenêtre plus courte, mais retenue en veille profonde.
  - 2026-12-22 : reprogrammations faites une à la fois (deux passages mêlés laissaient une alarme en double).
    « Notifications » des réglages : « Désactivées » si Android les refuse, relu au retour ; même avertissement dans
    Hydratation. Health Connect refusé : expliqué, lien vers ses réglages (Android ne montre plus la demande après
    deux refus). « Supprimer toutes mes données » efface aussi l'eau écrite par l'app dans Health Connect, au mieux.
  - 2026-12-22 : saisies gardées à la rotation (repas, ajout rapide, mensurations, membres, stock, envies, ticket de
    caisse, ingrédients à écouler, code d'invitation). Accueil : « Retour » depuis « Ton profil » revient à
    l'avertissement, saisie gardée. Bande des jours du journal : hauteur libre (date coupée à 200 %).
  - 2026-12-11 : `lintDebug` vert : notification affichée seulement si `POST_NOTIFICATIONS` est accordée
    (Android 13+) ; textes sans mot à traduire (« %@ · %@ », « € », « 0 ») générés `translatable="false"`.
- Stockage du jeton d'installation : Keystore, jamais sauvegardé dans le cloud.
  - 2026-12-11 (spec 032 S-12) : jeton chiffré (AES-GCM, clé Keystore non exportable) dans les préférences
    `backend`, pas EncryptedSharedPreferences. Sauvegarde cloud désactivée (`allowBackup="false"`) ;
    `dataExtractionRules` (Android 12+) et `fullBackupContent` (avant) excluent `backend` et `subscription` de la
    sauvegarde et du transfert d'appareil à appareil, qui ignore `allowBackup` sur Android 12+. Le transfert
    emporte encore la base Room, les photos et les autres préférences (choix : données de l'utilisateur).
- Demande de note : Play In-App Review, mêmes conditions (5 jours suivis, 4 mois entre deux demandes).
- Partage : image générée de la carte, feuille de partage Android.
- Icône : adaptative (`mipmap-anydpi-v26`, avant, fond en dégradé, monochrome pour les icônes à thème),
  tirée de l'icône iOS par `tools/icon/draw_android.py` (2026-12-11) ; icône Play 512 px dans `android/store/`.
  `tools/icon/draw_icon.py` trace encore l'ancienne icône verte.
- Clé OpenAI de développement : fournie au build comme sur iOS (spec 009), jusqu'au branchement du serveur.
  Mis à jour le 2026-12-11 : serveur branché le 2026-12-04 (spec 031) ; release refusée sans `backend.url`, clé
  jamais embarquée en release.

## Hors champ (propre à Apple)
- Apple Watch et complication ; Apple Santé. Health Connect (équivalent Android : poids, dépense active,
  apports) : à décider, absent de la V1 sauf décision contraire.
  Mis à jour le 2026-12-21 (spec 034) : Health Connect utilisé pour l'eau bue seulement (lecture et écriture,
  désactivé par défaut) ; poids, dépense active et apports toujours absents.
- iCloud (non implémenté sur iOS non plus).
- « Envoyer vers Rappels » de la liste de courses (app Rappels d'Apple, 2026-12-08) : sur Android, « Partager la
  liste » envoie la liste en texte par le menu de partage (Google Keep, Tasks, messagerie…), sans autre écran.

## Parité corrigée (2026-12-08)
- Ordre des repas du jour : heure prévue, sinon heure habituelle du moment, rang d'origine à égalité
  (`MealOrder`, cas partagés `shared/fixtures/meal_order.json`) : affichage, planning envoyé à l'IA,
  compléments, rangs de « Réduire le coût ». Android triait par rang.
- Structure de la journée lue triée par heure (vide : automatique) ; enregistrée dans l'ordre d'édition pour
  que les lignes ne sautent pas pendant la saisie, comme iOS.
- Ingrédients non mangés arrondis comme `rounded()` Swift (0,5 au-dessus) ; batch cooking : planning
  historique ouvert, retour si le planning a disparu, message si plus aucune session ; astuces acceptées
  appliquées à « À préparer ».
- Planning en cours ouvert depuis l'historique : modifiable comme dans l'onglet Semaine.
- Export RGPD : stock en `manualStock` (liste : produit, quantité, jour d'ajout, estimé, surgelé) et
  `stockRemovals`, jours comptés comme iOS (numéro de jour julien) ; allergènes et traces des aliments rapides.
- Normalisation du texte : espaces insécables reconnus autour des tirets, classe `[\s\p{Z}]` (comme `\s` ICU côté
  Swift) ; pas `(?U)`, refusé par les expressions régulières d'Android à l'exécution (les tests JVM l'acceptent).
  Cas ajoutés au jeu partagé.
- Base Room version 2 : allergènes et traces des aliments rapides, migration explicite 1 → 2 et test de
  migration (`MigrationTest`, appareil ou émulateur).
- Interface : « Plus tard » du recalcul des cibles gardé sur l'appareil ; « Activer » (code d'invitation) à
  12 caractères ; échec du lecteur de code-barres signalé ; « Prix : estimation France » aux mêmes conditions
  qu'iOS (hors France et Monaco, sans ticket enregistré), aussi sur la fiche du repas ; « Profil incomplet »
  dans l'onglet Profil ; case vide de la grille des recettes ; budget de l'accueil gardé à la rotation.

## Règles partagées
Une seule source par règle ; l'app Android lit les fichiers du dépôt au build (copiés dans ses ressources par
Gradle). Côté iOS, un test vérifie que chaque fichier exporté correspond au code Swift.
- `shared/rules/allergens.json` : 14 familles (synonymes 5 langues, aliments, mentions permises,
  qualificatifs, mots ambigus dans les étapes, étiquettes Open Food Facts).
- `shared/rules/diets.json` : régimes (mots interdits, mentions permises, qualificatifs, règle casher).
- `shared/fixtures/allergy_cases.json`, `shared/fixtures/diet_cases.json` : cas attendus, joués par les tests
  des deux apps.
  - 2026-12-08 : sur Android, le contrôle des allergies lit toujours le produit acheté (catalogue de prix),
    comme sur iOS, et plus seulement dans le validateur : planning, fiche repas, édition, recettes, réduction de
    coût. Cas partagé « Sauce de soja » (gluten signalé par le produit acheté « Sauce soja »).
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
  Mis à jour le 2026-12-21 : décidé pour l'eau (spec 034) ; le reste reste à décider.
- Tablettes et pliables : mise en page adaptée en V1 ou plus tard.
