# Fiche App Store de Shreddish (iPhone, iPad, Apple Watch)

Tout ce qu'App Store Connect demande pour la première version, dans l'ordre où le remplir. France d'abord, en français.

- `textes/` : textes à copier-coller, notes pour l'équipe de revue.
- `captures/` : visuels aux tailles exigées, à glisser tels quels.
- `outils/verifier.py` : contrôle des limites d'Apple, à relancer après toute modification.
- `outils/domaine.sh nouveau-domaine.fr` : remplace l'adresse du site partout, une fois le domaine acheté.
- `outils/captures.sh <dossier>` puis `outils/visuels.py <dossier>` : refont tous les visuels si l'app change.

Le dépôt est public : aucune donnée personnelle ici. Les cases ci-dessous se remplissent directement chez Apple ou dans le `.env` du serveur.

## 1. À préparer (toi seul)

- [ ] Adresse e-mail d'assistance, sur le nouveau domaine de préférence.
- [ ] Domaine définitif du site.
- [ ] Nom, adresse, téléphone et numéro SIREN de l'éditeur, pour les mentions légales du site.
- [ ] Adresse, téléphone et e-mail de professionnel pour le règlement européen DSA, avec un justificatif. **Apple les affiche publiquement sur la page de l'app.** Une boîte postale est acceptée à la place de l'adresse du domicile.
- [ ] Coordonnées bancaires et informations fiscales.
- [ ] Clé OpenAI de production, avec une limite de dépense mensuelle.

## 2. Compte (rubrique Business)

- [ ] Accepter le contrat des apps payantes, puis renseigner la banque et la fiscalité. Sans contrat actif, les abonnements ne se chargent pas, même pour l'équipe de revue.
- [ ] Déclarer le statut de professionnel (DSA). L'e-mail et le téléphone sont vérifiés par code.
- [ ] S'inscrire à l'App Store Small Business Program : commission de 15 % au lieu de 30 %. L'inscription se fait à part, elle n'est pas automatique.

## 3. Créer l'app

- Plateforme : iOS. Langue principale : français.
- Nom : `textes/fr-FR/nom.txt`. S'il est déjà pris : « Shreddish : menus et macros ».
- Identifiant (bundle ID) : `app.shreddish`. SKU : `shreddish-ios`.
- Noter l'identifiant Apple numérique de l'app, demandé à l'étape 9.

## 4. Informations sur l'app

- Sous-titre : `textes/fr-FR/sous-titre.txt`.
- Catégorie principale : Forme et santé. Secondaire : Cuisine et boissons.
- Droits sur le contenu : oui, l'app utilise du contenu de tiers et en a les droits (table Ciqual de l'ANSES sous Licence Ouverte, Open Food Facts sous licence ODbL).
- Contrat de licence : garder celui d'Apple. Nos conditions d'utilisation le complètent ; leur adresse figure dans la description et dans l'app.
- Dispositif médical réglementé : **non**.
- Biens et services numériques : achats intégrés d'Apple uniquement. Pour l'Union européenne, ce choix est figé 12 mois.
- Notifications du serveur App Store, version 2, production et bac à sable : `https://shreddish.julien-server.top/v1/appstore/notifications`.

### Classification par âge

- Contrôles parentaux : non. Vérification de l'âge : non (l'âge est seulement déclaré).
- Accès libre au web, contenu d'utilisateurs, réseau social, messagerie, position partagée, publicité : non.
- Alcool, tabac, drogues, contenu sexuel, violence, armes, jeux d'argent, concours, coffres aléatoires : aucun.
- Informations médicales ou sur des traitements : aucune.
- Sujets de santé ou de bien-être : **oui** (calories, alimentation).
- Dernière étape : relever la classification à **18+**. Les conditions d'utilisation réservent l'app aux adultes, et Apple exige dans ce cas une classification au moins égale.

## 5. Prix et disponibilité

- Prix de l'app : gratuite. Pays : France uniquement.
- Mac avec puce Apple et Apple Vision Pro : décocher, l'app n'y a pas été testée.

## 6. Confidentialité de l'app

- Règles de confidentialité : `textes/fr-FR/url-confidentialite.txt`.
- Collecte de données : oui. Suivi publicitaire : **non** pour chaque type. Finalité : « Fonctionnalités de l'app » pour chaque type.
- Données liées à l'identité (identifiant d'installation aléatoire) :
  - Identifiant de l'appareil
  - Historique des achats
  - Interaction avec le produit (nombre d'actions d'IA par jour)
  - Autre contenu de l'utilisateur (repas signalés, préférences alimentaires)
  - Santé (allergies, cibles nutritionnelles envoyées pour composer les menus)
  - Forme (séances par semaine)
- Données non liées à l'identité : aucune. Santé et forme ne sont pas gardées par notre serveur, mais y passent avec l'identifiant d'installation : déclarées liées, par prudence.

Ces réponses suivent `ios/App/Resources/PrivacyInfo.xcprivacy` et la politique de confidentialité : modifier les trois ensemble.

## 7. Abonnements

Groupe : `Shreddish` (nom affiché : Shreddish).

| | Annuel, niveau 1 | Mensuel, niveau 2 |
|---|---|---|
| Identifiant du produit | `app.shreddish.yearly` | `app.shreddish.monthly` |
| Durée | 1 an | 1 mois |
| Prix en France | 49,99 € | 7,99 € |
| Nom affiché | Annuel | Mensuel |
| Description | Accès complet, un seul paiement par an | Accès complet, sans engagement |
| Offre de lancement (introductory offer) | gratuit, 1 semaine | gratuit, 1 semaine |
| Capture pour la revue | `captures/verification-annuel.png` | `captures/verification-mensuel.png` |

- Les identifiants ne peuvent plus être changés ni réutilisés : les copier exactement.
- Partage familial : à activer sur les deux, les conditions d'utilisation l'annoncent. **Une fois activé, il ne peut plus être désactivé.**
- Les premiers abonnements se soumettent avec la version de l'app : les ajouter à la page de la version, étape 8.

### Première année à 34,99 € (après la validation de l'app)

Le client n'a droit qu'à une seule offre de lancement, déjà prise par l'essai de 7 jours. Le prix de lancement passe donc par un code, à saisir dans l'app (« Code promo App Store »).

- Produit : `app.shreddish.yearly`, codes d'offre (offer codes), code personnalisé, par exemple `LANCEMENT`.
- Clients concernés : nouveaux abonnés uniquement.
- Cumul avec l'essai gratuit : **oui** (essai de 7 jours, puis première année à 34,99 €).
- Type : paiement d'avance, 1 an, 34,99 €. Fixer un nombre maximal d'utilisations.
- Une offre créée ne peut plus être modifiée : relire avant de valider.

## 8. Page de la version 1.0

- Visuels, dans l'ordre des numéros :
  - iPhone 6,3 pouces : `captures/iphone-6.3` (obligatoire) ; grand iPhone : `captures/iphone-6.9` (conseillé)
  - iPad 13 pouces : `captures/ipad-13` (obligatoire)
  - Apple Watch : `captures/montre` (obligatoire)
  - iPhone Duo : pas encore demandé. À prévoir pour les envois à partir d'avril 2027 faits avec le SDK iOS 27.1 ou plus récent.
- Texte promotionnel, description, mots-clés, adresses d'assistance et marketing : `textes/fr-FR`.
- Copyright : année de l'envoi suivie du nom de l'éditeur (par exemple `2027 Prénom Nom`).
- Contact pour la revue : nom, téléphone au format +33, e-mail. Connexion requise : **non**.
- Notes : `textes/notes-de-revue.txt`.
- Chiffrement : déjà déclaré dans l'app, rien à répondre.
- Accessibilité (étiquettes facultatives) : ne rien déclarer tant que chaque fonction n'a pas été évaluée.
- Publication : **manuelle**, pour choisir le jour.

## 9. Serveur et app, avant l'envoi

- [ ] Mentions légales, contact et domaine renseignés sur le site (`SITE_*` dans le `.env`). La page d'aide doit afficher un vrai moyen de contact, sinon Apple refuse l'app.
- [ ] `ENTITLEMENT_VERIFIER=appstore`, `APPSTORE_ENVIRONMENT=production`, `APPSTORE_APP_APPLE_ID` (étape 3), `APPSTORE_ROOT_CERTS`. Les achats de l'équipe de revue, faits en bac à sable, sont acceptés aussi.
- [ ] `APP_ATTEST_APP_ID=G45V9V2G63.app.shreddish`, après un essai sur un vrai iPhone.
- [ ] Clé OpenAI de production.
- [ ] Synchronisation iCloud essayée sur deux appareils, puis schéma CloudKit passé en production.
- [ ] `ios/Config/Secrets.xcconfig` : `BACKEND_URL` en https, `OPENAI_API_KEY` vide. Sinon la construction s'arrête d'elle-même.
- [ ] Xcode : Product → Archive, puis Distribute App → App Store Connect. Augmenter `CURRENT_PROJECT_VERSION` dans `ios/project.yml` à chaque nouvel envoi.
- [ ] Sauvegarder l'iPhone avant d'installer la version TestFlight : elle remplace la version de développement et exige un abonnement (gratuit en test).
- [ ] TestFlight sur l'iPhone : accueil, achat d'essai, première semaine, montre, widgets.
- [ ] `python3 ios/store/outils/verifier.py` : « Dossier conforme » et plus aucun « À FAIRE ».

## 10. Soumettre

Ajouter la version et les deux abonnements, puis envoyer à la revue. Une fois l'app validée : créer le code de lancement, renseigner `SITE_APP_STORE_URL`, publier.
