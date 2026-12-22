# Spec 028 : abonnés App Store et back-office

Créée le 2026-11-29. Suite des specs 022 (droits par installation) et 023 (proxy IA). Solution maison, sans
service tiers d'abonnements. Compte Apple Developer payant absent : rien n'est vérifié contre Apple avant le
bac à sable (constitution, contraintes techniques : exigence bloquée, pas abandonnée).

## Problème
Le serveur accepte seulement une preuve d'achat de dev (`DevVerifier`) et ne sait rien d'un abonnement après
sa vérification : ni renouvellement, ni remboursement, ni résiliation. L'auteur n'a aucun moyen de voir ses
abonnés, ses revenus, ni de suivre des codes promo ou des partenaires. Les utilisateurs n'ont pas de compte :
l'abonné est identifié par Apple (`originalTransactionId`), l'installation par son identifiant (spec 022).

## User stories

### US1 (P1) : achat vérifié pour de vrai
L'app envoie la transaction signée par Apple (StoreKit 2, JWS) ; le serveur en vérifie la chaîne de
certificats jusqu'à la racine Apple, l'app (bundle) et l'environnement, puis abonne l'installation.
- Étant donné une transaction signée valide, alors l'installation est abonnée jusqu'à son expiration.
- Étant donné une signature falsifiée, une autre app ou un autre environnement, alors refus « requête
  invalide », rien n'est enregistré.
- Étant donné une restauration sur un autre appareil (transaction portant l'installation de l'achat), alors
  accès accordé, dans la limite de 5 installations.

### US2 (P1) : abonnement suivi dans le temps
Apple prévient le serveur de chaque événement (notifications App Store Server V2) : renouvellement,
résiliation, échec de paiement, remboursement, code utilisé.
- Étant donné un renouvellement, alors toutes les installations liées restent abonnées jusqu'à la nouvelle date.
- Étant donné un remboursement ou une révocation, alors elles perdent l'accès tout de suite.
- Étant donné la même notification reçue deux fois, même en même temps, alors un seul effet.
- Étant donné une notification plus ancienne reçue après une plus récente, alors l'état reste celui de la
  plus récente.

### US3 (P2) : back-office
L'auteur se connecte à `/admin` (mot de passe) et voit ses abonnés et ses revenus.
- Tableau de bord : abonnés actifs, en essai, en délai de grâce ou nouvelle tentative de paiement,
  renouvellement coupé, nouveaux et perdus sur 30 jours, revenu estimé du mois (brut et net de commission
  Apple), par devise.
- Liste des abonnés (filtres : actif, essai, expiré, remboursé ; recherche par identifiant), fiche d'un
  abonné : état, offre, installations liées, historique des événements.
- Accès offert manuellement à une installation (presse, test) pour N jours, et retrait ; chaque action
  tracée (journal d'audit).

### US4 (P2) : codes promo et partenaires
Codes promo = codes d'offre Apple, créés dans App Store Connect. Partenaire = une ou plusieurs offres Apple
(identifiant d'offre), avec un taux de commission.
- Étant donné un partenaire lié à l'offre `LEA15`, alors son rapport montre, par mois : codes utilisés,
  abonnés actifs venus de lui, revenu brut et net, commission due.
- Étant donné une transaction sans offre de partenaire, alors elle compte dans « direct ».

## Exigences
- FR-2801 Vérificateur `appstore` (`ENTITLEMENT_VERIFIER=appstore`) : JWS ES256, chaîne `x5c` de 3 certificats
  validée jusqu'à une racine configurée (Apple Root CA G3 en production, racine de test dans les tests), OID
  Apple sur le certificat feuille et l'intermédiaire, bundle, environnement (`sandbox` ou `production`),
  identifiant Apple de l'app en production. Serveur de production : repli sur le bac à sable (achats de la
  revue App Store), abonnement enregistré avec son environnement. Bibliothèque : `app-store-server-library` (pas de vérification
  maison de la chaîne). `dev` reste interdit en production.
- FR-2802 Preuve d'achat (`POST /v1/entitlements/verify`) : transaction signée (`Transaction.jwsRepresentation`).
  Abonnement enregistré ou mis à jour par `originalTransactionId`, installation liée. `appAccountToken`
  (installation de l'achat, gardé par Apple pour les renouvellements et les restaurations) enregistré mais pas
  comparé : un autre appareil du foyer en présente un différent. 5 installations au plus par abonnement (appareils
  d'un foyer) ; au-delà, la plus ancienne liaison est retirée (une preuve partagée ne sert pas indéfiniment).
- FR-2803 Notifications (`POST /v1/appstore/notifications`, sans jeton, payload signé) : vérifiées comme
  FR-2801, enregistrées par identifiant de notification unique (idempotent, réponse 200 aussi pour un
  doublon). État de l'abonnement remplacé seulement si la date signée est plus récente que celle enregistrée ; champs de
  la transaction (expiration, révocation, offre, prix) seulement si elle n'est pas plus ancienne que celle
  enregistrée (remboursement d'une période passée). Revenu : paiements et remboursements dédoublonnés
  séparément (payé puis remboursé le même mois = 0).
  Signature invalide : 400, rien d'enregistré (Apple réessaie).
- FR-2804 Source de vérité : l'abonnement. Les colonnes de droit des installations (spec 022) en sont le
  reflet, mises à jour dans la même transaction pour toutes les installations liées : actif jusqu'à la plus
  tardive des dates (expiration de l'abonnement, délai de grâce, accès offert). Révoqué ou remboursé : plus
  d'accès, sauf accès offert en cours.
- FR-2805 Données : identifiants Apple, produit, offre, dates, prix et devise, état de renouvellement. Jamais
  de nom, d'email, ni de donnée de santé. Événements gardés 25 mois, puis effacés. Installation supprimée :
  liaisons effacées.
- FR-2805b Back-office : abonnés de l'environnement configuré seulement (`APPSTORE_ENVIRONMENT`).
- FR-2806 Back-office (`/admin`) : pages rendues par le serveur (templates), interactions htmx, aucun build
  JavaScript. Monté seulement si `ADMIN_PASSWORD_HASH` (argon2) est configuré. Session : cookie HttpOnly,
  Secure, SameSite=Strict, 12 h, stockée hachée. Écritures : jeton anti-CSRF par session. Connexion : 5 essais
  par 15 minutes et par adresse. Jamais d'accès avec un jeton d'installation.
- FR-2807 Revenus : prix de la transaction (en millièmes de la devise, fourni par Apple) ; net = brut ×
  (1 − commission Apple), commission en configuration (`APPLE_COMMISSION`, défaut 0,15 : programme petites
  entreprises). Estimation, pas une comptabilité : les rapports financiers d'Apple font foi.
- FR-2808 Partenaires : nom, identifiants d'offre Apple (un ou plusieurs), taux de commission. Rapport mensuel
  par partenaire et « direct ». Commission calculée sur le net.
- FR-2810 Statistiques (`/admin/stats`), 12 mois : MRR et ARR (devise principale ; un paiement couvre sa période
  déduite de la durée de l'abonnement, annuel = 1/12 par mois ; essai gratuit = 7 jours ; paiement remboursé
  exclu), abonnés payants, revenu moyen, churn mensuel (abonnés du début du mois perdus à la fin), taux de
  remboursement, conversion des essais, valeur vie estimée (revenu moyen ÷ churn) ; graphiques SVG rendus par le
  serveur (MRR, nouveaux et perdus, churn et remboursements, essais), données en tableau ; répartition par
  produit et par source ; signaux (renouvellement coupé, paiement en échec).
- FR-2811 Sécurité :
  - limites de débit, jamais de gêne pour un client légitime : requêtes de l'app authentifiées limitées par
    installation (300/min, jamais partagées entre clients d'une même adresse) ; par adresse : back-office
    240/min, connexion 5 par 15 min et 30 toutes adresses confondues, enregistrement d'installation 1000/h
    (NAT d'opérateur), notifications 120/min, requêtes anonymes 600/min ; adresse client absente derrière le
    proxy : limite par adresse ignorée (hors back-office) plutôt qu'un seau commun ; 429 avec `Retry-After` ;
  - double authentification TOTP (RFC 6238) à la connexion, code à usage unique, toujours exigée
    (`ADMIN_TOTP_SECRET`, commande `totp-secret`) sauf `ADMIN_ALLOW_NO_TOTP=true` hors production ; empreinte
    du mot de passe validée au démarrage ;
  - journal : échecs de connexion dans une vue à part, connexions bloquées journalisées une fois par adresse et
    par quart d'heure (20 au plus), gardé 25 mois ; plafond global de connexion levé pour les réseaux autorisés ;
  - limites configurables (`RATE_*`), IPv6 regroupé par /64, notifications du réseau d'Apple (17.0.0.0/8) non
    freinées ;
  - cookie `__Host-` (HttpOnly, Secure, SameSite=Strict), 12 h au plus, 30 min d'inactivité ;
  - écritures et connexion refusées si elles viennent d'un autre site (`Sec-Fetch-Site`, sinon `Origin`),
    jeton CSRF comparé à temps constant ;
  - en-têtes : politique de contenu stricte sans aucun script ni style inline ni ressource extérieure,
    `frame-ancestors 'none'`, HSTS, nosniff, no-referrer, COOP/CORP, `noindex` ; htmx sans `eval` ;
  - réseaux autorisés optionnels (`ADMIN_ALLOWED_IPS`, sinon 404) ; corps limités (back-office 16 Kio,
    notifications 64 Kio) ; adresse du client lue dans `X-Real-IP` seulement si `TRUST_PROXY=true`.
- FR-2809 Journal d'audit : connexion, accès offert ou retiré, partenaire créé, modifié ou supprimé ; date,
  action, cible.
- FR-2815 Conservation : purge au démarrage puis toutes les 24 h dans le serveur (`shreddish-api purge` à la
  main). Abonnement terminé depuis plus de 25 mois (plus tardive de l'expiration, du délai de grâce et de la
  révocation ; jamais sans date de fin) : supprimé avec ses événements et ses liaisons ; événements sans
  abonnement reçus il y a plus de 25 mois ; compteurs d'IA de plus de 90 jours ; tickets IA expirés depuis
  plus d'un jour ; sessions admin expirées. Ajout du 2026-12-11 : installation sans requête authentifiée depuis
  plus de 24 mois, sans abonnement lié, sans code d'invitation actif ni accès offert en cours : supprimée avec
  ses compteurs, tickets et liaisons ; code d'invitation 25 mois après sa fin ; journal du back-office de plus
  de 25 mois.

- FR-2816 Plateformes (spec 030, 2026-11-30) : plateforme déclarée à l'enregistrement
  (`POST /v1/installs` `{"platform": "android"}` ; sans corps : `ios`), boutique de chaque abonnement
  (`app_store`, `google_play`). Back-office : pastille iOS / Android sur les appareils liés, boutique dans la
  liste des abonnés (filtre), tableau « Par plateforme » (installations, nouvelles sur 30 jours, abonnés actifs).
- FR-2817 Google Play (spec 030) : preuve `{"store": "google_play", "purchase_token": "…"}` ; abonnement relu
  chez Google (`purchases.subscriptionsv2`, compte de service, jeton OAuth gardé jusqu'à 5 min de sa fin),
  enregistré sous `gp:<purchaseToken>` dans le même modèle que l'App Store (installations liées, plafond de 5,
  droits recalculés) ; achat non confirmé : accusé de réception envoyé (sinon remboursé par Google sous
  3 jours). Essai ou prix de lancement : offre de type 1 ; autre offre (code promo, partenaire) : type 3,
  identifiée par son `offerId`. Délai de grâce : accès gardé ; suspendu, en pause ou en attente : plus d'accès.
  Achat de test : bac à sable.
- FR-2818 Notifications Google Play (RTDN, Pub/Sub en push) : `POST /v1/googleplay/notifications?token=<secret>`,
  secret comparé en temps constant ; paquet vérifié ; état toujours relu chez Google, jamais tiré du message ;
  remboursement (type 12) : accès retiré tout de suite ; doublon (même identifiant de message) ignoré ; test de
  la console et achat unique : 204 sans effet ; Google injoignable : 503, Pub/Sub renvoie plus tard.

## Hors champ (lots suivants)
- Client App Store Server API (historique, recherche de commande) : demande une clé `.p8`, donc le compte payant.
- App iOS : `appAccountToken` = identifiant d'installation à l'achat, envoi de la transaction signée, bouton
  « J'ai un code » (`offerCodeRedemption`).
- Offres de reconquête signées, exports comptables, plusieurs comptes admin.

## Points à vérifier dans le bac à sable
- Contenu de `offerIdentifier` pour un code d'offre (référence de l'offre ou code saisi) : le modèle
  partenaire = offre Apple marche dans les deux cas.
- Notifications réelles (types, sous-types) et prix fournis.

## Statut au 2026-11-29
Implémenté sur `feat/abonnes` (backend) : vérificateur `appstore`, notifications, abonnements, back-office
`/admin` (tableau de bord, abonnés, fiche, accès offerts, partenaires, rapport, journal), commande
`hash-password`. Tests sur vrai Postgres avec une chaîne de certificats de test. Rien n'est vérifié contre
Apple : à refaire dans le bac à sable quand le compte payant sera pris.

## Statut au 2026-12-10
Dossier `/certs` monté dans le conteneur de l'API (`compose.prod.yaml`, lecture seule), créé par le déploiement ;
droits des fichiers : mise en service, étape 3. Pas encore déployé.

## Note du 2026-12-11 (FR-2815)
Purge étendue. Installation : dernière activité `installs.last_seen_at` (migration
`m20261211_000010_install_last_seen`, valeur de départ : plus récente de la création, du dernier compteur d'IA et
du dernier ticket), notée au premier appel authentifié du jour (UTC), aucune écriture ensuite ; supprimée après
24 mois sans activité si aucun abonnement n'y est lié (abonnement gardé 25 mois après sa fin, purgé avant), aucun
code d'invitation non révoqué à l'accès non échu, aucun accès offert en cours ; compteurs, tickets, liaisons et
accès offerts échus en cascade ; un code échu qui la désignait reste, sans installation. Code d'invitation : fin
= révocation, sinon fin de l'accès, sinon fin du délai d'activation (toujours renseignée, 30 jours après la
création : pas de code sans fin) ; supprimé 25 mois après. Journal du back-office (cibles avec le nom de
l'invité) : purgé à 25 mois aussi chaque jour, plus seulement à la connexion. Constantes
`INSTALL_INACTIVE_MONTHS`, `INVITE_MONTHS`, `AUDIT_MONTHS` (`retention.rs`).

## Note du 2026-12-11 (spec 032 S-10)
Suppression à la demande de l'app : `DELETE /v1/installs/me`. Installation supprimée avec compteurs, tickets,
liaison d'abonnement et accès offerts, même en cours (cascade). Abonnement et événements gardés, détachés, 25 mois
après la fin (comptabilité, comme la politique de confidentialité) ; un achat renvoyé plus tard (restauration)
les relie à la nouvelle installation. Code d'invitation activé : gardé sans installation, accès terminé à la
suppression (`access_until` ramené à maintenant, statut « Expiré »), effacé 25 mois après ; non réactivable.
Installation révoquée : supprimée aussi. Jeton inconnu : 204 (rejouable). Aucune ligne au journal du back-office
(actions de l'éditeur seulement ; elle garderait l'identifiant effacé).

## Note du 2026-12-22 (preuve d'achat, iOS)
- Repère « preuve déjà envoyée » lié au jeton d'installation : il suivait la sauvegarde sur un nouvel iPhone, pas le
  jeton ; abonné payant bloqué.
- Refus 402 alors qu'Apple confirme l'abonnement : preuve renvoyée, action relancée une fois, sinon écran d'achat.
- Une seule installation gardée quand abonnement et accès s'enregistrent en même temps.
- Serveur : `APPSTORE_BUNDLE_ID` vide ou certificat racine pas en DER refusés au démarrage ; vérificateur absent en
  production journalisé ; jeton d'achat Google retiré des journaux d'erreur.

## Mise en service (quand le compte sera pris)
1. App Store Connect : URL des notifications V2 (production et bac à sable) :
   `https://<domaine>/v1/appstore/notifications`.
2. Conteneurs (`backend/compose.prod.yaml`, copié en `~/shreddish/docker-compose.yml` sur le VPS partagé) :
   API et Postgres sur réseau interne, sauvegarde quotidienne (`~/shreddish/backups/`, 14 jours, à copier hors
   du VPS). Secrets dans `~/shreddish/.env` (chmod 600) d'après `.env.example`, plus `POSTGRES_PASSWORD` et
   `IMAGE_TAG`. Image construite par GitHub Actions (`.github/workflows/backend.yml`) et publiée sur GHCR ;
   push sur `main` : tests, image, déploiement (`IMAGE_TAG` du commit, retour arrière automatique si l'API
   n'est pas en bonne santé, historique `~/shreddish/deploys.log`). Le VPS ne compile pas.
   `APP_ENV=production`, `TRUST_PROXY=true` et l'API joignable par Caddy seulement : fixés par le fichier compose.
3. Serveur : `ENTITLEMENT_VERIFIER=appstore`, `APPSTORE_BUNDLE_ID`, `APPSTORE_ENVIRONMENT`,
   `APPSTORE_APP_APPLE_ID` (production), `APPSTORE_ROOT_CERTS=/certs/AppleRootCA-G3.cer`.
   Certificats et clés (2026-12-10) : `~/shreddish/certs` monté en lecture seule sur `/certs` (`./certs:/certs:ro`),
   créé vide par le déploiement (`mkdir -p certs`), jamais copié par git ni mis dans l'image (`.dockerignore`).
   L'API tourne en utilisateur 10001, système de fichiers en lecture seule : dossier `chmod 755` ; certificat
   Apple (public) `chmod 644` ; clé Google (secrète) `sudo chown 10001:10001 <clé>.json && sudo chmod 400 <clé>.json`
   (sans sudo : `chmod 644`, lisible par tous les comptes du VPS). Dossier vide : démarrage normal tant que
   `ENTITLEMENT_VERIFIER` et `PLAY_VERIFIER` valent `dev` ou `none`.
   `ADMIN_PASSWORD_HASH` et `ADMIN_TOTP_SECRET` : `docker run --rm -i shreddish-api hash-password`, puis
   `docker run --rm shreddish-api totp-secret` (lien à scanner dans l'appli d'authentification) ;
   `ADMIN_ALLOWED_IPS` si l'adresse de connexion est fixe.
4. Proxy (2026-12-04) : Caddy commun du VPS (`~/caddy/Caddyfile`, réseau `caddy-proxy`), bloc
   `backend/deploy/Caddyfile.shreddish` ; domaine `shreddish.julien-server.top`, DNS Cloudflare en proxy.
   `X-Real-IP` toujours écrasé : adresse `CF-Connecting-IP` seulement si la connexion vient de Cloudflare
   (plages à tenir à jour), sinon adresse TCP. Aucun journal d'accès (pas d'adresse IP gardée) ; journaux de
   l'API 10 Mo × 3 au plus. Sans proxy de confiance, `TRUST_PROXY=false` : `X-Real-IP` est ignoré.
5. Vérifié en local (certificat interne pour `localhost`) : HTTPS, redirection HTTP, en-tête d'adresse,
   journaux. À contrôler à la mise en ligne : certificat réel, cookie `__Host-`, limites par adresse.
6. Google Play (spec 030) : compte de service Google Cloud avec l'API Android Publisher activée, invité dans la
   Play Console (droit « Gérer les commandes et les abonnements ») ; clé JSON dans `~/shreddish/certs/` (droits : étape 3),
   `PLAY_VERIFIER=google`, `GOOGLE_PLAY_PACKAGE`, `GOOGLE_PLAY_SERVICE_ACCOUNT=/certs/<clé>.json`. Sujet Pub/Sub
   relié dans la Play Console (Monétisation → Notifications temps réel), abonnement push vers
   `https://<domaine>/v1/googleplay/notifications?token=<GOOGLE_PLAY_PUSH_TOKEN>`. Vérifié contre une API
   simulée seulement : à refaire en test interne Play (offres, codes promo, délai de grâce, prix fournis).
