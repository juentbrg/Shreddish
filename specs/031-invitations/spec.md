# Spec 031 : codes d'invitation et apps branchées sur le serveur

Statut : en cours (2026-12-04), branche `feat/invitations`. Suite des specs 022, 023 et 028.

## Problème
La clé OpenAI doit quitter les apps (constitution III, spec 017 FR-1715) avant toute distribution à des
testeurs : une clé embarquée s'extrait d'un APK ou d'une IPA. Le serveur et son proxy IA (spec 023) sont
prêts, mais l'IA y est réservée aux abonnés vérifiés, et sans compte Apple Developer payant (ni compte de
service Google Play) aucun abonnement n'est vérifiable. Les testeurs ont donc besoin d'un autre accès.

## User stories
- US1 (auteur) : je génère dans le back-office un code d'invitation pour une personne nommée, je le lui
  envoie ; elle l'active dans l'app et a accès à l'IA pendant la durée choisie.
- US2 (auteur) : je vois qui est derrière chaque code (nom, appareil, activation, usage de l'IA) et je le
  révoque : l'accès s'arrête aussitôt.
- US3 (testeur) : je saisis le code reçu dans les réglages de l'app ; l'IA fonctionne comme pour un abonné,
  avec les mêmes quotas.
- US4 (auteur) : un build avec l'adresse du serveur n'embarque plus de clé OpenAI ; tous les appels IA
  passent par le serveur (installation, quota, ticket, proxy).

## Exigences
- FR-3101 Code : 12 caractères base32 de Crockford (60 bits, sans I, L, O, U), affiché `XXXX-XXXX-XXXX`.
  Saisie tolérante : casse, espaces et tirets ignorés, `O` lu `0`, `I` et `L` lus `1`. L'activation se
  fait sur l'empreinte SHA-256 ; 4 derniers caractères gardés comme repère. Avec la clé `INVITE_CODE_KEY`
  (2026-12-05), le code est aussi gardé chiffré (AES-256-GCM, identifiant du code en données associées),
  réaffichable tant qu'il est en attente, effacé à l'activation et à la révocation ; sans clé, montré une
  seule fois à la création.
- FR-3102 Un code par personne : nom obligatoire à la création, durée d'accès de 1 à 366 jours comptée à
  l'activation, activable 30 jours après sa création.
- FR-3103 Activation `POST /v1/invites/redeem` (jeton d'installation) : en une opération, le code non
  révoqué, non activé et encore activable est lié à l'installation ; un code activé ne peut plus l'être par
  une autre installation. Même installation, même code : réponse identique (reprise après coupure réseau).
  Code inconnu, déjà utilisé, révoqué ou périmé : un seul refus `invite_invalid`, sans dire lequel.
- FR-3104 L'accès d'un code activé est un accès offert (`install_grants`, spec 028) : mêmes droits, quotas
  et tickets qu'un abonné ; le reflet `installs.entitlement` est recalculé.
- FR-3105 Révocation depuis le back-office : code inutilisable, accès offert de l'installation retiré, droits
  recalculés ; le ticket en cours est refusé à l'appel suivant (spec 023 FR-2304).
- FR-3106 Page « Invitations » du back-office : création (nom, durée), code affiché avec copie (bouton
  « Afficher » pour un code en attente, affichage journalisé),
  liste (nom, repère, statut : en attente, actif, expiré, révoqué ; création, activation, fin d'accès,
  plateforme et identifiant de l'installation, dernier jour et nombre d'actions IA). Création et révocation
  journalisées (audit), protégées comme le reste du back-office (session, CSRF, double authentification).
- FR-3107 Essais d'activation limités : 10 par heure par installation, en plus des limites existantes.
- FR-3108 `GET /v1/quota` renvoie aussi la fin d'accès (`expires_at`) ; `POST /v1/invites/redeem` renvoie
  `{"entitlement": "subscribed", "expires_at"}`.
- FR-3109 Apps (iOS, Android) : adresse du serveur fixée au build (`BACKEND_URL`) ; avec elle, mode serveur :
  installation enregistrée (jeton au trousseau ou stockage chiffré), chaque action IA consomme le quota du
  type (semaine, jour, repas, recette) et reçoit un ticket, chaque appel passe par `/v1/ai/responses` avec le
  ticket ; sans elle, clé du build comme avant (développement). Jamais de clé OpenAI dans un build serveur.
- FR-3110 Apps : Réglages → « Code d'invitation » : saisie, activation, fin d'accès affichée. Accès IA en mode
  serveur : abonnement de la boutique ou code actif. Refus du serveur traduits : accès requis (invitation ou
  abonnement), quota du jour atteint (heure de remise à zéro), service IA indisponible.
  Écran d'achat : plus de lien vers le code d'invitation (2026-12-07), Réglages seulement ; codes d'invitation
  retirés avant la sortie publique (règle App Store 3.1.1).
  - 2026-12-08 : Android, un code accepté affichait « Serveur injoignable » et les recettes en attente ne
    repartaient pas : seul un build sans serveur répond « injoignable » sans appel.
  - 2026-12-08 : quota du jour atteint : « Limite du jour atteinte : réessaie à partir de HH:MM. », heure locale
    tirée de `details.resets_at` (iOS et Android) ; sans cette heure, « réessaie demain ».
  - 2026-12-22 : Android, codes d'invitation en dev seulement (debug, perf : `BuildConfig.INVITES`). Release : ni
    ligne dans les réglages, ni écran, ni appel `v1/invites/redeem` (retirés par R8) ; confidentialité sans
    mention d'invitation. Un accès déjà donné par le serveur reste reconnu : rien ne le distingue d'un abonnement.

  - 2026-12-22 : codes d'invitation en build de dev seulement. iOS : saisie, écran et appel compilés en Debug, absents
    du binaire App Store. Accès déjà ouvert par un code : toujours respecté par le serveur, quel que soit le build.
    Refus « accès requis » : ne cite plus le code d'invitation.

## Critères de succès
- SC-3101 Deux activations concurrentes du même code depuis deux installations : une seule réussit (test sur
  vrai Postgres).
- SC-3102 Code révoqué : l'appel IA suivant de l'installation est refusé.
- SC-3103 Aucun code en clair en base ni dans les journaux (chiffré seulement, clé hors base).

## Hors champ
- Envoi du code par le serveur (e-mail, SMS) : l'auteur le transmet lui-même.
- Mise en production du serveur et installation des builds serveur sur les téléphones (après déploiement).
