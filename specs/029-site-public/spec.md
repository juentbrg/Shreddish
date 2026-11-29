# Spec 029 : site public

Statut : implémenté le 2026-11-29 (rendu serveur par le backend), mentions légales à renseigner.

## Problème
Fiche App Store : politique de confidentialité et page d'aide publiques exigées. Référencement : page
d'accueil lisible par les moteurs, sans JavaScript.

## Exigences
- FR-2901 Pages : accueil (fonctionnalités, tarifs, questions), aide et contact, confidentialité, conditions,
  mentions légales ; français, mêmes couleurs et polices que l'app, clair et sombre.
- FR-2902 Référencement : titre et description par page, lien canonique (`SITE_URL`), Open Graph avec image
  1200×630, données structurées (application, questions), `robots.txt` (back-office et API exclus),
  `sitemap.xml`.
- FR-2903 Aucun script, cookie, traceur ni ressource extérieure ; CSP sans script ; pages en cache 5 min,
  fichiers statiques 7 jours (noms versionnés).
- FR-2904 Mentions légales en configuration (`SITE_PUBLISHER`, `SITE_DIRECTOR`, `SITE_HOST`,
  `SITE_CONTACT_EMAIL`), jamais dans le dépôt ; absentes : signalées « à compléter » sur la page et alerte au
  démarrage.
- FR-2905 Bouton App Store : lien `SITE_APP_STORE_URL`, sinon « Bientôt sur l'App Store ».

## Hors champ
Autres langues (en, es, de, it) ; badge officiel App Store (fichier Apple à télécharger) ; captures d'écran.

## À vérifier avant publication
- Textes de confidentialité et conditions relus par un juriste.
- Confidentialité : durée de conservation des transactions (25 mois après la fin) non encore appliquée par
  le serveur (purge à écrire) ; journaux du proxy (nginx) sans adresse IP ou conservation courte.
- Politique de l'app (`LegalTexts`) à aligner : serveur et abonnement non mentionnés.
