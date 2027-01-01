# Spec 017 : version commercialisable

## Contexte
App perso fonctionnelle (planning IA, journal, courses, poids, recettes, jeûne, rappels). Cible : vente sur
l'App Store. Clé OpenAI externalisée côté serveur : traitée à part. Exigences ci-dessous obligatoires sauf
mention « option » ou « à décider ».

## Exigences

### Données
- FR-1701 (Remplacée par la spec 039 : sans journal, pesées ni aucune donnée de santé.) Sauvegarde et synchro iCloud (CloudKit privé) : planning, journal, pesées, recettes, préférences,
  réglages. Restauration automatique sur nouvel iPhone. Migration de la base locale existante sans perte.
  Contraintes CloudKit : attributs optionnels ou avec défaut, aucun `.unique`, relations optionnelles.
- FR-1702 Hors ligne : planning, recettes, journal, courses, pesées consultables et modifiables sans réseau.
  Génération IA en file d'attente, reprise au retour du réseau, sans perte d'une génération interrompue.

### Alimentation
- FR-1703 Régimes : omnivore, végétarien, vegan, pescétarien, halal, casher, sans gluten, sans lactose,
  cumulables. Envoyés à l'IA et vérifiés localement (ingrédients interdits par régime, comme les allergies).
- FR-1704 Foyer : plusieurs personnes, chacune avec profil et cibles (ou portion « invité » simple).
  Repas communs, portions par personne, courses cumulées. Journal et poids par personne.
- FR-1705 Modifier un repas soi-même : ingrédients, quantités, nom, étapes. Macros et coût recalculés
  (Ciqual, prix). Créer une recette perso de zéro, réutilisable comme les recettes sauvegardées.

### Courses
- FR-1706 Partage de la liste (texte, Rappels iOS, lien). Articles cochés reportés d'une semaine à l'autre
  (« déjà acheté »).

### Suivi
- FR-1708 Progrès : mensurations (taille, hanches, poitrine, bras, cuisses), photos privées (stockées sur
  l'appareil et iCloud, jamais envoyées à l'IA), bilan mensuel (poids, tendance, adhérence au plan).
- FR-1709 Apple Santé, **option désactivée par défaut** : lecture du poids et de la dépense active (pour la
  calibration), écriture des apports du journal. Autorisations demandées seulement à l'activation.
  Mis à jour le 2026-12-21 (spec 034) : eau bue (`dietaryWater`) lue et écrite quand l'hydratation est activée.

- FR-1716 Journal rapide : écart hors planning saisi en secondes. Scan de code-barres (Open Food Facts,
  macros pour 100 g, portion ajustable), recherche Ciqual pour le frais, favoris et récents en un toucher.
  Repas du plan mangé partiellement (½, ¾) ou modifié. Alimente bilan, calibration et rappels.

### Apple Watch et widgets
- FR-1710 Widgets écran d'accueil et verrouillé : prochain repas, kcal et protéines restantes du jour.
- FR-1711 App Apple Watch : repas du jour, cocher mangé / sauté, pesée rapide, complication prochain repas.
  Données partagées avec l'iPhone, utilisable sans iPhone à proximité pour la journée en cours.

### Langues et accessibilité
- FR-1712 Langues : français, anglais, espagnol, allemand, italien (interface, notifications, recettes et
  noms de plats générés dans la langue de l'appareil). Ciqual et prix : France seulement en V1 ; prix
  marqués « estimation France » hors France.
- FR-1713 Accessibilité : VoiceOver complet (libellés, regroupements, ordre), Dynamic Type jusqu'aux
  tailles d'accessibilité sans texte tronqué, contrastes AA, Réduire les animations respecté, cibles 44 pt.

### Juridique
- FR-1714 Politique de confidentialité RGPD et conditions d'utilisation, accessibles dans l'app et sur
  l'App Store. Consentement explicite avant le premier envoi à OpenAI (données envoyées listées), demandé en
  dernière étape du premier lancement (2026-12-02) ; refusé, redemandé à la première action IA, qui part dès
  l'accord sans la relancer. Export et
  suppression des données. Avertissement « pas un avis médical » conservé ; blocage ou alerte pour profils
  à risque (mineurs, IMC bas, grossesse). Conformité aux règles santé de l'App Store (5.1.1, 5.1.3, 1.4.1).
  - 2026-12-08 : « Tout supprimer » efface aussi les actions IA en attente (file hors ligne, action
    interrompue, action qui attend l'accord), les étapes cochées du batch cooking et, sur Android, les fichiers
    partagés en cache, la demande d'avis et l'astuce d'économie masquée ; rappels tous annulés (spec 016).
  - 2026-12-10 : textes juridiques des apps (iOS `LegalTexts`, Android `android_*_text`, 5 langues) alignés sur
    le site (spec 029) : données reçues de la boutique telles que stockées (plus de « pays de la boutique »),
    compteurs d'IA 90 jours, codes d'invitation (spec 031) ; conditions : projet de clause de rétractation,
    médiateur renvoyé aux mentions légales du site. À faire relire par un juriste.
  - 2026-12-11 : rétractation renvoyée à la boutique (iOS : Apple, reportaproblem.apple.com ; Android : Google,
    support.google.com/googleplay/answer/2479637), clause de renonciation (L221-28 13°) retirée, essai gratuit
    non facturé conservé. Confidentialité : installation et données liées effacées après 24 mois sans
    activité, sauf abonnement encore conservé (25 mois après sa fin) ou invitation active ; invitation effacée
    25 mois après sa fin (jamais activée : après sa création) ; effacement sur demande par e-mail inchangé.

### Abonnement
- FR-1715 Abonnement StoreKit 2 : essai gratuit, mensuel et annuel, restauration des achats, gestion
  depuis l'app. Quota d'appels IA par utilisateur et par jour, côté serveur. Pas d'offre gratuite
  permanente : essai de 7 jours puis abonnement. Essai = offre d'introduction gratuite d'une semaine de
  l'abonnement (App Store Connect) : une fois par identifiant Apple, éligibilité gérée par Apple, abonnement
  payant à la fin sauf annulation ; pendant l'essai, accès complet, quota compris (précisé le 2026-11-27,
  spec 022 FR-2208). Un abonnement couvre tout le foyer. Offre de lancement :
  première année annuelle à prix réduit pour les premiers abonnés. **Prix : 7,99 € / mois, 49,99 € / an,
  lancement 34,99 € la première année** (révisé le 2026-11-28 : planificateurs IA concurrents à 50-100 $ / an,
  net par abonné ≈ 4 € / mois au mensuel, ≈ 2,20 € / mois à l'annuel après TVA, Apple 15 %, cotisations).

### Effet « waouh » (acquisition, UGC)
- FR-1717 Première semaine en moins de 60 s après l'accueil : génération montrée en direct (plats qui
  apparaissent jour par jour, total kcal et budget qui se remplissent), avant toute demande de paiement.
- FR-1718 Cartes partageables au format story (9:16) : « ma semaine » (7 jours de plats, kcal, budget),
  ticket de courses estimé contre réel, progrès (courbe, avant / après avec photos si l'utilisateur le
  choisit). Sans donnée sensible par défaut, filigrane discret de l'app.
- FR-1719 « Noter Shreddish » (2027-01-01, iPhone et iPad) : ligne du profil, sous « Aide et contact », vers la page d'avis de
  l'App Store. Visible seulement si l'app vient de l'App Store (numéro lu dans la preuve de téléchargement d'Apple) : rien avant
  la sortie, en TestFlight ni pendant la revue. La demande de note d'Apple reste à part : après 5 jours suivis, tous les 4 mois.

## Statut au 2026-11-28 (audit spec ↔ code)
Compte Apple Developer gratuit : iCloud et vente App Store bloqués tant qu'il n'y a pas de compte payant.

- Non implémentés :
  - FR-1701 iCloud : fait, spec 039 (2026-12-30). Avant : base locale (`cloudKitDatabase: .none`), `.unique` encore présents. Bloqué par le compte.
  - FR-1706 partage par lien : fait le 2026-12-30 (spec 037), page à déployer.
  - FR-1710 widgets : fait le 2026-12-30 (spec 036).
  - FR-1711 complication Watch : fait le 2026-12-30 (spec 036).
  - FR-1715 : offre de lancement (App Store Connect), quota IA côté serveur (backend prêt, app non branchée). Mis à jour le 2026-12-11 : apps iOS et Android
    branchées le 2026-12-04 (spec 031) ; reste l'offre de lancement.
- Partiels :
  - FR-1702 : semaine, jour, repas remplacé et courses allégées décrits et gardés hors ligne (plusieurs, ordre
    conservé, survivent à la fermeture de l'app, 3 jours au plus), rejoués au retour du réseau ou au lancement
    avec les préférences du moment, retirés de la file seulement une fois exécutés (gardés si accord,
    abonnement ou réseau manquent), abandonnés si leur cible a disparu. Une réponse en flux interrompue n'est
    pas reprise en cours : la génération repart de zéro. Remplacement de plusieurs repas bannis : en mémoire.
    - 2026-12-08 : semaine rejouée bornée à sa fin d'origine (`PendingAIAction.replayPeriod`) : « mercredi →
      dimanche » repris jeudi couvre jeudi → dimanche, jamais le lundi suivant. Serveur injoignable alors que le
      réseau est en ligne : « Service IA momentanément indisponible », rien en file ; seule une vraie coupure
      (réseau hors ligne) met l'action en attente. Une seule action IA à la fois : verrou posé avant la relecture
      des droits (deux appuis rapprochés ne lancent plus deux générations). Android : écrans d'attente opaques
      aux touchers.
  - FR-1704 : journal par membre (repas du planning à sa portion, entier ou moitié, écarts libres ; SchemaV15),
    hors calibration ; cibles des membres réduites à une portion au prorata des kcal.
  - FR-1706 : report = restes non périssables des paquets entamés de la semaine d'avant (pas les articles cochés).
  - FR-1709 : dépense active utilisée seulement sans assez de pesées : métabolisme de base + 10 % + 85 % de
    la dépense active moyenne des jours renseignés (10 sur les 14 derniers au moins), à la place du facteur d'activité (jamais en plus), écartée hors
    [60 %, 150 %] de la formule ; mêmes pas (±150 kcal / semaine) et plafond (±600 kcal) que les pesées.
  - FR-1712 : noms d'ingrédients toujours en français (voulu, Ciqual).
  - FR-1713 : icônes décoratives de taille fixe dans des cadres fixes (texte : Dynamic Type partout).
  - FR-1714 : grossesse non détectable : rappel à l'accueil, dans les CGU et sur l'écran des cibles (profils
    femme) ; export RGPD sans les images des photos de progrès (date et pose seulement).
  - FR-1715 : essai Apple de 7 jours, seule période gratuite (décidé le 2026-11-29 : plus de semaine
    offerte ni de drapeau local) ; écran d'achat à la première action IA sans essai ni abonnement ;
    testable en local avec le fichier de configuration StoreKit, offre réelle à créer dans App Store Connect
    (compte payant). « J'ai un code » : feuille de saisie d'Apple (codes d'offre, spec 028). Transaction
    jointe à l'installation (`appAccountToken`) et envoyée au backend si `BACKEND_URL` défini au build.
  - FR-1717 : plats en direct, jour par jour (moment, heure), et total des kcal qui monte ; le budget n'est
    affiché qu'une fois la semaine reçue (coûts calculés par l'app après la réponse). Statut corrigé le
    2026-12-08 (le texte disait « seuls noms et nombre de plats »).
  - FR-1718 : carte progrès avec courbe de poids sans kilos par défaut ; kilos et tour de taille seulement
    sur « Partager avec mes chiffres ».
    - 2026-12-08 : titre selon l'objectif (« 30 jours de sèche », « de prise de masse », « de recomposition ») ;
      « Repas suivis » lus sur tous les plannings (historique compris), un seul exemplaire par jour : jour
      régénéré gardé dans l'historique puis recopié, compté une fois (`MonthlyReport.trackedMeals`, iOS et
      Android ; Android ne lisait que les plannings actifs).
  - FR-1716, 2026-12-08 : allergènes et traces d'un produit scanné gardés avec l'aliment rapide (SchemaV16,
    migration légère ; Room version 2, migration explicite) : code-barres déjà connu, favori ou récent gardent
    l'alerte d'allergie. Exportés avec les aliments rapides.
  - FR-1715, 2026-12-08 : « Restaurer mes achats » donne un retour (écran d'achat fermé si un abonnement est
    retrouvé, sinon « Aucun abonnement à restaurer. »), iOS et Android.
- FR-1703 fait (2026-11-29) : casher vérifié localement, viande et laitage jamais dans le même repas (poisson
  permis avec le laitage, laits végétaux exceptés).
- Garde-fous allergies (2026-11-29), en complément de FR-1703 :
  - 14 allergènes UE en familles d'aliments (plats et préparations compris : pesto, sauce soja, surimi,
    mayonnaise, porridge…), saisies reconnues en 5 langues, aliment hors des 14 comparé mot à mot ;
  - vérifiés sur le nom du plat, les ingrédients, le produit acheté, l'aliment Ciqual relié (nom et groupe
    laitier) et les étapes ; refus en cas de doute ; laits végétaux permis pour le lait, jamais pour leur propre
    famille ; « sans lactose » reste du lait ; mots de cuisine ignorés dans les étapes (moule à cake, noisette
    de beurre, pâte, croûte) ;
  - couche Ciqual : les aliments sont reliés après la validation de la réponse ; un conflit trouvé à ce stade
    ne relance pas la génération, il est signalé (« repas à vérifier ») et marqué sur le repas ;
  - recette dont les étapes ajoutent un allergène : refusée une fois par lancement, puis gardée avec l'alerte ;
  - allergies des membres du foyer (mêmes plats pour tous) ajoutées à celles de l'utilisateur ;
  - chemins couverts : réponse de l'IA (rejet et nouvel essai), recette rédigée ensuite (refusée et redemandée),
    recette sauvegardée replacée (écartée), modification manuelle (alerte et confirmation), code-barres
    (allergènes et traces d'Open Food Facts), plats déjà planifiés (alerte sur la carte et le détail du repas) ;
  - consigne IA : chaque allergie suivie d'exemples d'aliments de ses familles ;
  - jamais de promesse d'absence d'allergène : textes « vérifiées », rappel de lire les étiquettes.
- Fait, hors exigences numérotées (préparation App Store, 2026-11-28) :
  - manifestes de confidentialité (app et Watch) ;
  - écran d'achat : essai affiché seulement si l'identifiant Apple y a droit, réduction annuelle calculée,
    liens conditions et confidentialité ; réglages → abonnement : formule, essai, renouvellement, gestion Apple ;
  - écran d'achat refait (2026-12-07, iOS et Android) en trois niveaux : formules (prix facturé en premier,
    équivalent mensuel de l'annuel dessous), étapes de l'essai (aujourd'hui, jour 7) et bouton d'achat fixe en bas
    avec le prix ; « Déjà abonné ou un code ? » (restauration, un seul « J'ai un code » : code promo du store,
    jamais le code d'invitation) ; renouvellement et liens conditions et confidentialité en pied. Formules
    indisponibles : message, ni promesse d'essai ni bouton d'achat ;
  - demande de note après 5 jours de repas suivis, au plus tous les 4 mois ;
  - rappel « Bilan de ta semaine » le soir du dernier jour planifié ;
  - confidentialité : OpenAI sous-traitant (États-Unis, clauses contractuelles types), conservation 30 jours ;
  - bloquants App Store levés (2026-12-10, iOS) : icône de l'app Watch (catalogue `Watch/Assets.xcassets`, taille
    unique 1024 tirée de l'icône iPhone) ; manifeste de l'app à jour du serveur : identifiant d'appareil et
    historique d'achats (liés), santé, forme et contenu utilisateur envoyés à OpenAI (non liés), date de fichier
    (exécutable de l'app, nouveau build repéré, C617.1) ; Watch : déclarations inchangées (UserDefaults seul).
  - manifeste (2026-12-11) : interactions avec le produit (`ProductInteraction`, liées, sans traçage,
    fonctionnement de l'app) : le serveur compte les actions IA par installation et par jour pour le quota.
    À déclarer aussi dans le questionnaire de confidentialité d'App Store Connect et dans la section Sécurité
    des données de Google Play (interactions avec l'app).
- Numérotation : pas de FR-1707.

  - 2026-12-22, iOS : dépense active de Santé calculée par statistiques (iPhone et Watch comptés une fois) ; scanner :
    caméra demandée avant ouverture, refus expliqué avec lien vers les réglages ; écran gardé allumé pendant une
    génération ; essai gratuit plus annoncé dans les Réglages quand il a déjà servi ; conditions et confidentialité
    sans Android ni code d'invitation.

## Avant la sortie
- Prix Espagne, Italie, Allemagne et Royaume-Uni (spec 024, « À faire avant la sortie »).

## À décider
- Photos des plats : bibliothèque de plats types générée une fois (coût unique ≈ 5-20 $), reportée.
- Support : adresse e-mail et site (mentions légales, confidentialité, conditions) avec le nom de domaine.
- Coût IA mesuré (gpt-6-luna, 20/11/2026) : semaine + 28 recettes ≈ 0,013 $, repas remplacé
  ≈ 0,001 $, jour régénéré ≈ 0,002 $. Usage intensif ≈ 0,15 $ / mois ; plafond par quota (ex. 3 semaines
  et 30 remplacements par jour) ≈ 2 $ / mois au pire.
- Pistes « waouh » : photo du frigo → ingrédients à écouler et semaine qui les utilise ; photo d'une
  assiette → macros estimées dans le journal.

## Hors champ
- Drives : aucune API publique d'ajout au panier (Carrefour, Leclerc, Intermarché) ; Jow passe par des
  partenariats commerciaux. Ni export ni lien drive en V1.
- Partenariats drives (ajout direct au panier).
- Prix hors France : en partie levé par la spec 024 (Belgique, Luxembourg, Monaco, Suisse ; calibration sur les tickets).
