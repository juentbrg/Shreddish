# Spec 038 : App Attest

Statut : code fait (2026-12-30, branche feat/sortie-ios), contrôle coupé. Reste : essai sur un vrai iPhone, puis activation
en production. Suite de la spec 032 (S-14, « À faire avec les comptes »).

## Principe
Avant de compter une action IA, le serveur vérifie qu'elle vient de l'app publiée, sur un vrai appareil Apple : clé créée
dans l'appareil, attestée une fois par Apple, puis une signature par action. Aucun appel du serveur à Apple, aucune donnée
personnelle en plus : une clé publique et un compteur, liés à l'installation, effacés avec elle.

## Exigences
- FR-3801 `POST /v1/attest/challenge` : défi de 32 octets, usage unique, 5 minutes. `POST /v1/attest` : `key_id` et
  `attestation` en base64 ; étapes d'Apple vérifiées (chaîne jusqu'à la racine, défi, clé, app, compteur nul,
  environnement, origine de l'app). Clé déjà liée à une autre installation : refusée.
- FR-3802 `POST /v1/quota/consume` : en-tête `X-Shreddish-Assertion`, signature de la route, du type d'action et de
  l'empreinte du jeton. Compteur strictement croissant, mis à jour d'un coup : une signature sert une fois. Pas de défi
  par action : le compteur empêche le rejeu, un aller-retour réseau de moins.
- FR-3803 Clé absente ou signature refusée : 403 `attestation_required`. L'app atteste une clé neuve et recommence une fois :
  installations existantes, réinstallation et changement d'iPhone suivent ce même chemin, sans rien demander.
- FR-3804 Actions signées une à la fois dans l'app (compteur croissant) ; appels à l'IA toujours en parallèle.
- FR-3805 Service d'Apple indisponible : message « service indisponible », même clé au prochain essai.
- FR-3806 Contrôle coupé sans `APP_ATTEST_APP_ID` : comportement inchangé.
- FR-3807 Android exempté jusqu'à Play Integrity, sauf installation liée à un abonnement App Store.

## Activation
1. Déployer le serveur, variable vide.
2. Installer l'app qui sait attester ; faire une action IA avec un serveur de test où la variable est renseignée.
3. Renseigner `APP_ATTEST_APP_ID=<équipe>.app.shreddish` en production. Retour arrière : la vider.

Environnement `production` d'Apple pour tous les builds (droit `appattest-environment`), builds de développement compris.
Le simulateur ne peut pas attester : il lui faut un serveur sans la variable.

## Choix
- Vérification écrite sur `ring`, `x509-parser` et `rustls-webpki`, déjà présents, plus `ciborium` pour lire le CBOR. La crate
  `appattest` impose 37 octets aux signatures, or iOS y ajoute des extensions ; elle refuse aussi l'environnement de
  développement et apporte une seconde bibliothèque de chiffrement.
- Contrôlée sur l'attestation d'exemple publiée par Apple (`tests/fixtures/appattest`).

## Limite
Un iPhone débridé qui fait tourner la vraie app reste accepté ; quotas et plafonds de coût (S-14) bornent ce cas.
