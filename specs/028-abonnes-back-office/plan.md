# Plan 028 : abonnés App Store et back-office

## Approche
- `backend/` (Rust, axum, SeaORM, Postgres), même binaire. Migration `m20261129_000004_subscriptions`.
- Tables : `subscriptions` (clé `original_transaction_id`, produit, offre, dates, prix, devise, statut,
  renouvellement auto, `last_signed_at`), `subscription_events` (`notification_uuid` unique, type, sous-type,
  date signée, transaction résumée), `install_subscriptions` (installation, abonnement, date de liaison),
  `install_grants` (accès offert, expiration, raison), `partners` (nom, identifiants d'offre, taux),
  `admin_sessions` (empreinte, CSRF, expiration), `admin_audit` (date, action, cible).
- Reflet des droits (FR-2804) : `entitlement::refresh(sub)` recalcule `installs.entitlement` et
  `subscription_expires_at` de chaque installation liée, dans la transaction de l'écriture. Quota et tickets
  (requêtes atomiques des specs 022 et 023) inchangés.
- Ordre des notifications : `UPDATE … WHERE last_signed_at < $signed` ; doublon : `INSERT … ON CONFLICT
  (notification_uuid) DO NOTHING`, état appliqué seulement si l'insertion a eu lieu.
- Vérificateur : trait `Verifier` renvoie une `VerifiedTransaction` (identifiants, produit, offre, dates, prix,
  `app_account_token`) ; `AppStoreVerifier` sur `SignedDataVerifier`, `DevVerifier` gardé pour le dev.
- Back-office : `askama` (templates compilés), htmx servi par le binaire (fichier embarqué, pas de CDN),
  CSS embarquée. Routeur `/admin` séparé, extracteur `AdminSession`.

## Dépendances ajoutées (principe IV)
- `app-store-server-library` (feature `ring`) : vérification JWS et chaîne Apple, modèles des notifications ;
  une vérification maison de la chaîne serait plus risquée.
- `askama` : templates HTML compilés et échappés.
- `argon2` : empreinte du mot de passe admin.
- Tests seulement : `rcgen` (chaîne de test avec OID Apple), `ring` (signature ES256 des JWS de test).

## Tests (vrai Postgres, `compose.yaml`)
- JWS valide, falsifié, autre bundle, autre environnement, mauvais `appAccountToken`.
- Notification en double simultanée : un seul événement, un seul effet ; notifications dans le désordre.
- Remboursement : accès retiré sur toutes les installations liées ; accès offert prioritaire.
- Plafond de 5 installations.
- Admin : sans session = redirection, mauvais mot de passe, limite d'essais, CSRF manquant = 403, rapport
  partenaire (codes, abonnés, revenu, commission).

## Complexity Tracking
- Reflet des droits dans `installs` plutôt que jointure : garde les consommations atomiques existantes.

## Constitution Check
- Principe I : pas de compte utilisateur, identifiant Apple pseudonyme ; back-office = administration des
  abonnements, ajoutée au périmètre du backend (amendement 2.2.0). Jamais de donnée de santé.
- Principe IV : dépendances justifiées ci-dessus.
