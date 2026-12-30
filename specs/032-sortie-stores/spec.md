# Spec 032 : sortie sur l'App Store et Google Play

Statut : en cours (2026-12-11). Audit de préparation du 2026-12-10 (iOS, Android, serveur, site). Suite des specs
017, 028, 029, 030. Rassemble ce qui reste avant la soumission, par priorité ; le détail des exigences reste dans
les specs d'origine.

## Problème
Apps, serveur et site prêts sur le fond (tests verts : 384 Swift, 99 + 24 Kotlin, 101 Rust ; builds Release iOS
et AAB Android). Restent la conformité des boutiques, les données de l'éditeur, des garde-fous de build et
l'exploitation du serveur. Compte Apple Developer gratuit, Play Console non ouverte : ce qui en dépend est séparé
(constitution, contraintes techniques : exigence bloquée, pas abandonnée).

## Fait (2026-12-10, 2026-12-11)
- Android : cible API 36, Billing 8.3.0, AGP 8.13.2, Gradle 8.14.9, Kotlin 2.3.21, Room 2.8.4 ; signature
  release optionnelle (`release.*`, `SHREDDISH_UPLOAD_*`) ; release refusée sans `backend.url` (spec 030).
- iOS : icône de l'app Watch ; manifeste de confidentialité (horodatage C617.1, UserDefaults, identifiant
  d'appareil, historique d'achats, interactions, données envoyées à l'IA) (spec 017).
- Serveur : `/certs` monté en lecture seule ; médiateur configurable (`SITE_MEDIATOR_*`) ; purge des
  installations inactives (24 mois), des invitations (25 mois après leur fin) et du journal (25 mois) (spec 028).
- Textes juridiques (site, iOS, Android, 5 langues) : Apple et Google Play, données réellement gardées,
  invitations, durées de conservation, rétractation renvoyée à la boutique (spec 029).

## QA du 2026-12-14
Corrigé sur iOS et Android (5 langues) :
- Données envoyées à OpenAI : consentement, pied des Réglages, confidentialité de l'app et du site alignés sur
  `PromptBuilder` (cibles, préférences, noms des plats et des ingrédients avec leurs quantités, stock, recettes
  enregistrées, envies) ; jamais envoyés : âge, sexe, taille, poids, journal, mesures, photos, prénoms du foyer.
- Noms d'aliments, de compléments et d'équipements traduits à l'affichage (suggestions, catalogue de prix,
  astuces, stock) ; valeurs enregistrées en français. Noms Ciqual et ingrédients de l'IA laissés tels quels
  (table Ciqual en français seulement dans l'app, texte libre).
- « D'où vient ta cible » : lignes arrondies dont la somme tombe sur chaque total (`TargetLadder`).
- Pluriels à deux nombres : substitutions du catalogue iOS, `<plurals>` Android générés.
- Foyer : genre, date de naissance, activité hors sport et entraînement comme à l'accueil (activité codée dans
  le champ existant, ancien niveau toujours lu).
- Petits défauts : très grandes tailles (kcal, cartes du profil, segments, « Ausgelassen », « Schritte »,
  bande des jours, « Peser », pesée, onglets de la fiche repas),
  barre des feuilles, hauteur des feuilles presque vides, bilan de la semaine vide, plage de dates unique
  (« 12–18 déc. »), « Peser » qui ouvre la pesée, nouveau repas montré après « Autre idée », export en un geste.

Décisions :
- Sauvegarde iCloud gardée sur iOS : les textes disent que les données peuvent figurer dans la sauvegarde iCloud
  si elle est activée. Android : `allowBackup=false`, pas de sauvegarde Google (transfert d'appareil à appareil
  possible).
- Terminologie : « Courses », « plafond » (budget plus marge), « courses estimées » (le « ticket » est le ticket
  réel), « Ton stock » (« pantry » en anglais), « Planifier une semaine », « Code promo App Store » ou « Code
  promo Google Play », « Politique de confidentialité » pour le texte juridique.
- Barre des feuilles iOS : « Annuler » ou « Fermer » en texte à gauche, titre centré réduit plutôt que coupé,
  action en texte à droite. Android garde croix et coche (règle constante dans l'app Android).
  Note du 2026-12-14 (suite) : écart levé, Android aligné sur iOS (texte « Annuler »/« Fermer », titre centré,
  action en texte).
- Économie de l'abonnement annuel arrondie à l'inférieur (−47 %), jamais au-dessus de l'économie réelle.

Note du 2026-12-14 (dernière passe) :
- Corrigé : tuiles de macros (Semaine, Journal, bilan, Profil) côte à côte ou empilées selon la place, titre réduit
  de 30 % au plus en taille normale, jamais coupé (`testAccessibilityAudit` vert) ; lignes de « D'où vient ta
  cible » avec le détail sous le titre quand la ligne ne tient pas ; compteurs « min de préparation », « repas par
  jour », « min max par repas » avec le libellé au-dessus en très grande taille.
- Corrigé : après un remplacement, fiche du nouveau repas ouverte à la fin de la fermeture (feuille, puis fiche),
  plus de délai fixe (iOS ; Android déjà enchaîné sur le résultat).
- Corrigé : activité d'un membre du foyer réécrite seulement si elle change ; un ancien niveau ré-enregistré
  garde exactement ses kcal et sa portion (iOS et Android, tests).
- Corrigé : titres de feuille écrits en littéral restés en français dans les autres langues (« Régénérer la
  journée », « Ajouter au journal », « Écart », « Aliment »…) ; titre sur deux lignes au plus avant réduction.
- Corrigé (Android) : barres de feuille en texte, très grandes polices (bande des jours, « Peser », tuiles du
  profil, kcal du jour, cible), bandeau des repas bannis affiché sans relancer l'app, écran du code d'invitation
  aligné sur iOS ; astuce allemande « zerlege es in Stücke » (impératif comme le reste de la phrase).
- Parcourus (fr clair, fr sombre, de) : batch cooking, stock, historique, repas bannis, « Des ingrédients à
  écouler ? », « Réduire le coût », foyer et journal d'un membre, code d'invitation (sans serveur : « Connexion
  impossible »), suppression des données, confidentialité et conditions.
- Laissé : bilan de la semaine rempli non vu en test (journée close à 21 h seulement) ; captures iOS en très
  grande taille après correctifs non refaites (Xcode mis à jour pendant la passe, simulateur inutilisable sans
  installation des composants par un administrateur).
- À décider : « Réduire le coût » qui laisse les courses au-dessus du budget mais sous le plafond affiche toujours
  un bandeau rouge d'alerte ; ton et couleur d'information plutôt qu'avertissement ?
- À décider : plafond des courses inchangé avec un foyer de plusieurs personnes (« 130,21 €, au-dessus du plafond
  de 66,00 € » à deux) ; le budget doit-il suivre le nombre de portions ?
- Laissé : correction d'un article du stock en dialogue sur Android, en feuille sur iOS (avant cette passe).

Note du 2026-12-15 (décisions sur le budget, iOS et Android, 5 langues ; détail : spec 027, FR-2726 et FR-2727) :
- Décidé : budget saisi par semaine et par portion (une portion : ce que mange une personne adulte du foyer).
  Budget et plafond de la semaine = montant saisi × portions du foyer (1 + portions des membres), au prorata des
  jours. Montant déjà enregistré gardé et lu par portion (pas de migration). Constat levé : à deux portions,
  60 € donnent 120 € de budget et 132 € de plafond ; 130,21 € de courses passent sous le plafond.
- Décidé : courses au-dessus du budget mais sous le plafond (après « Réduire le coût » ou à l'ouverture) :
  bandeau d'information neutre (fond bleu clair, icône d'information), effaçable ; au-dessus du plafond : alerte
  tomate avec « Réduire le coût », effaçable aussi. Effacé pour un planning, il reste caché tant que la position
  des courses (sous le plafond, au-dessus, au-dessus par le seul stock) ne change pas ; gardé au redémarrage.

Note du 2026-12-22 (iPad, spec 021 FR-2117) :
- Décidé : app iPhone et iPad dès la V1. Cible `1,2` écrite dans la cible de l'app (avant : `1` au projet, mais `1,2`
  par le préréglage de XcodeGen, en portrait seul : refus probable à l'envoi), quatre orientations sur iPad
  (`UISupportedInterfaceOrientations~ipad`), pas de `UIRequiresFullScreen`. Watch inchangée.
- Textes « ton iPhone » remplacés par « ton appareil » (5 langues, politique de confidentialité comprise) ; clés du
  catalogue inchangées, aucun de ces textes n'est utilisé sur Android. Site inchangé.
- À faire pour la fiche App Store : captures iPad 13 pouces, obligatoires dès que l'app accepte l'iPad.

## P0 : bloquant, faisable sans compte
- S-01 Domaine choisi ; `SITE_URL`, Caddy et liens des apps à jour (spec 017 « À décider », spec 029).
- S-02 Mentions légales et contact : éditeur, directeur de publication, hébergeur, adresse de support dans le
  `.env` de production (pages « à compléter » sinon).
- S-03 Médiateur de la consommation choisi, adhésion faite, `SITE_MEDIATOR_NAME` et `SITE_MEDIATOR_URL`.
- S-04 Textes juridiques relus par un juriste (rétractation renvoyée à la boutique, conservation).
- S-05 Garde de build Release iOS : clé OpenAI vide et `BACKEND_URL` en https obligatoires (comme Android).
  Fait le 2026-12-11 : script « Clé ou serveur » (`ios/project.yml`) refuse un build Release avec clé ou sans
  `BACKEND_URL` en https ; `BundledKeyStore` ignore la clé hors Debug. Debug inchangé.
- S-06 Clé d'upload Android créée et sauvegardée hors du dépôt (`android/README.md`).
- S-07 Déploiement de `main` : migration `m20261211_000010_install_last_seen`, dossier `certs`, purges en service
  avant la publication des textes (spec 029 « À vérifier »).

## P1 : avant soumission, recommandé fort
- S-10 « Supprimer toutes mes données » complet : jeton d'installation et transaction envoyée effacés (iOS
  Keychain, Android préférences `backend` et `subscription`), route serveur de suppression de l'installation.
  Fait le 2026-12-11 : `DELETE /v1/installs/me` (jeton d'installation, seau `app`), 204 même si déjà supprimée ;
  appelée au mieux par les deux apps (hors réseau : effacement local seul, purge à 24 mois côté serveur). iOS :
  jeton retiré du trousseau, `backendLastSentTransaction`, `appAccountToken`, `serverAccessUntil` effacés.
  Android : préférences `backend` et `subscription` vidées. Effacement local avant l'appel ; abonnement en cours
  renvoyé ensuite (nouvelle installation abonnée, pas de 402). Conservation : spec 028, note du 2026-12-11 (S-10).
- S-11 Drapeaux `-uitest` (iOS) et `-demo` (Watch) sous `#if DEBUG`, transport IA simulé hors du binaire Release.
  Fait le 2026-12-11 : `-uitest` (`AppModel.live`), `-demo` et la journée de démo (`WatchStore`),
  `UITestAITransport` sous `#if DEBUG` ; symbole absent du binaire Release (vérifié `nm`). UI tests en Debug.
- S-12 Android : icône adaptative (`mipmap-anydpi-v26`) et icône 512 px ; `dataExtractionRules` excluant
  `backend` et `subscription` ; alarmes exactes : renvoi vers le réglage ou permission retirée.
  Fait le 2026-12-11 : icône adaptative (avant, fond, monochrome) et petite icône des notifications tirées de
  l'icône iOS (`tools/identity` depuis la spec 040), `android/store/icon-512.png` ; règles de sauvegarde et de
  transfert excluant `backend` et `subscription` ; réglage « Alarmes et rappels » proposé dans Réglages →
  Notifications, rappels reprogrammés à l'autorisation (spec 030). Non vérifié sur appareil.
- S-13 iOS : `NSPhotoLibraryAddUsageDescription` (5 langues) ; plus de `fatalError` si la base ne s'ouvre pas
  (écran d'erreur, export possible) ; sources des formules visibles (règle 1.4.1).
  Fait le 2026-12-11 : texte Photos (cartes de partage, 5 langues) ; `StoreErrorView` si la base ne s'ouvre pas
  (réessayer, export du fichier brut, réinitialiser après confirmation) ; carte « Sources » sous le calcul des
  cibles : Mifflin-St Jeor 1990, Compendium 2011 (MET), ISSN 2017 (protéines), Ciqual 2025 ; facteurs
  d'activité, lipides et planchers présentés comme choix de l'app.
- S-14 Quotas de production arrêtés (spec 022, 023 ; spec 017 « À décider »).
  Proposition du 2026-12-20 (valeurs inchangées, décision à prendre). Actuel (`backend/.env.example`) : quota par
  jour `week` 3, `day` 10, `meal` 30, `recipe` 120 ; tickets `week` 150 appels, `day` 15, `meal` 8, `recipe` 1,
  15 min. Coûts (spec 017) : semaine + 28 recettes ≈ 0,013 $, jour ≈ 0,002 $, repas ≈ 0,001 $ ; recette seule
  ≈ 0,0005 $ (estimation). Les ≈ 6,4 appels par semaine générée (régénérations de jours, remplacements de
  variété, spec 033) passent dans le ticket `week` (schémas `DayPlanResponse` admis) : aucune unité `day` ni
  `meal` consommée, semaine réelle ≈ 0,013 + 5,4 × 0,002 ≈ 0,024 $.
  | type | quota/jour proposé | ticket proposé | coût max/jour (usage normal) |
  |---|---|---|---|
  | `week` | 3 (inchangé) | 40 appels (au lieu de 150 : 6 fois la moyenne, foodMatch compris) | 3 × 0,024 = 0,07 $ |
  | `day` | 10 | 10 appels | 10 × 0,002 = 0,02 $ |
  | `meal` | 20 | 4 appels | 20 × 0,001 = 0,02 $ |
  | `recipe` | 120 | 1 | 120 × 0,0005 = 0,06 $ |
  Abonné moyen (1 semaine par semaine, quelques remplacements, recettes ouvertes) ≈ 0,03 $ / semaine, ≈ 0,13 $ /
  mois. Pire usage normal, tous les quotas atteints chaque jour : ≈ 0,17 $ / jour, ≈ 5 $ / mois, au-dessus
  du net par abonné (≈ 4 € au mensuel, 2,20 € à l'annuel) : cas extrême et rare, tolérable. Pire abus (app
  modifiée, tickets épuisés) : actuel ≈ 3 × 150 × 0,002 + 10 × 15 × 0,002 + 30 × 8 × 0,001 + 0,06 ≈ 1,5 $ / jour ;
  proposé ≈ 3 × 40 × 0,002 + 10 × 10 × 0,002 + 20 × 4 × 0,001 + 0,06 ≈ 0,5 $ / jour. À mesurer avant de
  baisser le ticket `week` : appels réels par semaine au 99e centile (traces du proxy, foodMatch compris).
  Fait le 2026-12-20 (code, non déployé) : valeurs proposées retenues, par défaut dans le code et
  `backend/.env.example` (quota `week` 3, `day` 10, `meal` 20, `recipe` 120 ; tickets 40, 10, 4, 1). Garde-fous
  contre une app modifiée : plafond par abonnement, toutes installations liées confondues, compté par abonnement
  (gardé si une installation est supprimée puis recréée) : 2× une installation (6, 20, 40, 240) ; débit du proxy
  IA par installation 120 / min et 300 / h (pic normal ≈ 50 / min : semaine puis 28 à 35 recettes, 4 en
  parallèle ; heure chargée ≈ 110), 429 et `Retry-After` ; tokens réels lus dans `usage` d'OpenAI (flux compris,
  estimés si le client coupe le flux), coût estimé (gpt-6-luna 0,10 $ / 0,01 $ en cache / 0,50 $ par million,
  grille publique à confirmer), plafond 0,30 $ par jour et par abonnement ou installation sans abonnement
  (moyenne ≈ 0,03 $ / semaine, pire usage normal ≈ 0,17 $ / jour), refus `quota_exceeded` jusqu'à minuit UTC ;
  coupe-circuit 20 $ par jour pour le serveur (503, « ALERTE IA » une fois par jour dans les journaux) ;
  installation signalée après 5 minutes distinctes de refus du proxy (débit, coût) en une heure, IA coupée 24 h,
  visible et levable dans `/admin/ai` avec le coût du jour par installation. Tout réglable par `.env`. Apps
  inchangées : `quota_exceeded`, `rate_limited` et 503 déjà traduits, sans nouvel essai automatique.
  Appel compté même si le client raccroche (sortie maximale estimée sans réponse reçue). Pire abus par abonnement
  et par jour : ≈ 0,30 $ plus les appels déjà partis quand le plafond est franchi (au lieu de ≈ 0,5 $ par
  installation, × 5 installations). Limite : signalement, débit IA et refus récents liés à l'installation ;
  supprimée puis recréée, elle repart sans signalement (coût toujours plafonné par abonnement).
  À faire au déploiement : le `.env` du VPS fixe sans doute encore les anciennes valeurs (`QUOTA_MEAL=30`,
  `TICKET_CALLS_*` 150 / 15 / 8) : les retirer ou les recopier depuis `.env.example`.
  App Attest (iOS) : fait le 2026-12-30 (spec 038), contrôle à activer en production.
  À faire avec les comptes : Play Integrity (Android), même contrôle sur les actions IA ; limite mensuelle stricte (hard limit) du
  projet dans le tableau de bord OpenAI, et alerte d'usage.
- S-15 Essais sur appareil : retour prédictif et bord à bord (API 36), R8 et Room 2.8.4 à l'exécution, migration
  Room 1 → 2, parcours d'achat avec le fichier StoreKit.
- S-16 Prix Espagne, Italie, Allemagne, Royaume-Uni (spec 024 « À faire avant la sortie »).

## P2 : après soumission ou en parallèle
- S-20 Serveur : sauvegardes copiées hors de la machine, supervision et alertes, arrêt propre sur SIGTERM, échec
  de `pg_dump` signalé, plages Cloudflare tenues à jour.
  Fait le 2026-12-20 (code, non déployé) : arrêt propre sur SIGTERM (axum, délai de grâce de 30 s dans
  `compose.prod.yaml`) ; échec de `pg_dump` signalé (« ÉCHEC sauvegarde » dans les journaux, fichier
  `last-failure`, conteneur `shreddish-backup` « unhealthy » sans succès depuis 26 h, anciennes sauvegardes
  gardées, dump écrit en temporaire puis renommé) ; `backend/deploy/check-cloudflare-ips.sh` (code 1 et ligne à
  recopier si les plages changent), plages vérifiées à jour. `compose.prod.yaml` part sur le VPS au prochain
  déploiement de `main`.
  Proposition, à choisir : copie hors machine par restic chaque nuit après le dump, vers un stockage objet
  européen (Backblaze B2 région EU, Scaleway Object Storage ou Hetzner Storage Box), dépôt chiffré par une clé
  gardée hors du VPS, rétention 7 jours, 4 semaines, 6 mois, restauration essayée chaque trimestre (quelques
  centimes par mois). Supervision : healthchecks.io (gratuit) pingé par le conteneur de sauvegarde après chaque
  succès, alerte par e-mail après 26 h sans ping ; sonde de `GET /health` toutes les 5 min (Uptime Kuma ou le
  même service) ; script Cloudflare chaque semaine en cron, alerte s'il rend 1.
- S-21 Notifications Google Play (RTDN) authentifiées par jeton OIDC signé, plus seulement par jeton d'URL.
  Fait le 2026-12-20 : jeton OIDC signé par Google exigé (`Authorization: Bearer`, RS256) : émetteur
  `accounts.google.com` (avec ou sans `https://`), audience `GOOGLE_PLAY_PUSH_AUDIENCE`, adresse
  `GOOGLE_PLAY_PUSH_SERVICE_ACCOUNT` vérifiée, expiration ; clés de Google gardées le temps de leur `max-age`,
  relues au plus une fois par minute pour une clé inconnue, injoignables : 503 (Pub/Sub réessaie). Secret d'URL
  `GOOGLE_PLAY_PUSH_TOKEN` en repli seulement s'il est configuré ; aucun des deux : 404. Testé avec des jetons
  signés localement. Restent l'abonnement Pub/Sub en push authentifié et les valeurs de prod (compte Play).
- S-22 Site en anglais (au moins confidentialité, conditions, aide).
- S-23 Accessibilité : libellés des icônes, tailles de police fixes réduites.
  Fait le 2026-12-20 : libellés déjà presque complets (boutons à icône seule) ; ajoutés : photo de progrès
  Android (« Photo du … », appui long annoncé), onglets Android annoncés comme onglets sélectionnés ou non.
  Tailles fixes : titres de navigation iOS et libellés des contrôles segmentés iOS agrandis avec la taille de
  texte (plafonnés) ; Android : libellés segmentés, montants du budget, poids du profil réduits sur une ligne
  plutôt que coupés en plein mot, champ du budget à la largeur mesurée, valeur « 0 / 160 g » du journal et
  en-tête des courses qui passent à la ligne proprement. Vérifié au simulateur (texte XXXL et AX5) et à
  l'émulateur (police × 2) ; icônes décoratives à taille fixe gardées (dans des cadres fixes).
- S-24 iOS : `Shreddish.storekit` hors du bundle Release, `NSAllowsLocalNetworking` en Debug seulement, écran de
  lancement coloré, version marketing.
  Fait le 2026-12-11 (en partie) : `Shreddish.storekit` exclu en Release (`EXCLUDED_SOURCE_FILE_NAMES`),
  `NSAppTransportSecurity` retiré de l'Info.plist Release (script « ATS Release »). Restent écran de lancement
  et version marketing.
  Fait le 2026-12-20 : écran de lancement à la couleur « papier » du thème (`LaunchBackground`, F5F1E8 clair,
  131514 sombre, `UILaunchScreen.UIColorName`) ; version 1.0.0 (build 1) pour l'app et la Watch (réglage commun
  de `ios/project.yml`), Android `versionName` 1.0.0, `versionCode` 1. Build à incrémenter à chaque envoi.
- S-25 Spec 017 non implémentées hors compte : widgets (FR-1710), complication Watch (FR-1711), partage par lien
  (FR-1706).

- S-26 (2026-12-22) Environnements dev et prod. iOS : dev = Debug, serveur `BACKEND_URL_DEV` facultatif (vide : celui de
  prod) ; prod = Release, `BACKEND_URL` seul.
- S-27 (2026-12-22) « Signaler ce repas » (contenus générés, Google Play ; iOS à parité) : `POST /v1/ai/reports`, motif
  fermé, contenu 4 000 caractères au plus, commentaire 500, 20 par heure et par installation ; lus et traités dans
  `/admin/ai` ; effacés après 12 mois ou avec l'installation.
- S-28 (2026-12-22) Retour arrière du serveur : une image précédente démarre sur une base migrée par une plus récente
  (migrations en ajout seulement ; suppression ou renommage en deux déploiements). À déployer avant la migration 000012.
  Script de déploiement : tout échec remet image et pile précédentes.

Note du 2026-12-22 (Android) :
- Environnements séparés : dev (debug, perf : `backend.url.dev`, sinon `backend.url`) et prod (release :
  `backend.url`). Voir `android/README.md` et spec 031.
- « Signaler ce repas » (règle Google Play sur le contenu généré par IA) : menu du détail d'un repas, en mode serveur ;
  motif, commentaire facultatif (500 caractères), contenu du repas (4 000 au plus) envoyés à `POST /v1/ai/reports`.
- Confidentialité (5 langues) : repas signalés (12 mois ou jusqu'à la suppression), Cloudflare sous-traitant,
  diagnostics des bibliothèques Google Play ; invitations retirées.

## Revue avant soumission (2026-12-30, iOS)
- Consentement : recettes et déroulés de session vérifient l'accord à chaque envoi ; « Réessayer » le redemande.
- Installation enregistrée au serveur à la première action IA, plus au lancement.
- Écran d'abonnement : action demandée relancée après l'achat, conditions et confidentialité sous le prix, prix des courses
  dits « estimés », achat en attente d'approbation et échec de restauration expliqués. Abonné d'après Apple mais refusé par
  le serveur : service indisponible, jamais l'écran d'achat.
- App quittée pendant une génération : une reprise au retour, sur le même ticket (13 min au plus).
- Cible : alertes de sécurité à l'accueil, dans le profil et les macros ; calcul et sources ouverts depuis la première cible.
- Allergie saisie librement : nom gardé tel quel ; hors des 14 familles, limite de la reconnaissance affichée.
- « Supprimer toutes mes données » : export temporaire, rappels affichés, magasin et gamme compris. Apple Santé non touchée.
- Santé : pesée supprimée jamais réimportée, total d'un jour vidé retiré, type refusé ignoré. Mesures jamais envoyées ;
  seule la cible calorique, ajustée d'après elles, part à OpenAI (textes alignés : app, site, fiche App Store).
- Étiquettes de confidentialité : santé et forme déclarées « liées », la requête portant le jeton d'installation.
- Données : pesée du profil notée au suivi, pesée de la montre gardée à son jour, une fiche de mensurations par jour, ticket
  de caisse comparé à tous les repas de la semaine, jour de cuisine remplacé avant d'avoir eu lieu : recettes réécrites.

## Bloqué par les comptes
- Apple payant : produits et offre de lancement dans App Store Connect, iCloud (spec 039 : conteneur, essai à deux appareils, schéma en production), TestFlight, vérification
  réelle des achats et notifications (spec 028 « Points à vérifier »), contrat de licence (EULA) dans la fiche.
- Play Console : produits `app.shreddish.monthly` et `.yearly` avec essai de 7 jours, Play App Signing, compte de
  service et RTDN, formulaire Data safety (dont interactions), déclaration santé, classification, test fermé
  (compte personnel : environ 12 testeurs pendant 14 jours, règle à vérifier).
- Fiches des deux boutiques : captures (données de démo présentables, spec 029), textes, URL de confidentialité et
  de support (après S-01, S-02).
