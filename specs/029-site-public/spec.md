# Spec 029 : site public

Statut : implémenté le 2026-11-29 (rendu serveur par le backend), mentions légales à renseigner.

## Problème
Fiche App Store : politique de confidentialité et page d'aide publiques exigées. Référencement : page
d'accueil lisible par les moteurs, sans JavaScript.

## Exigences
- FR-2901 Pages : accueil (fonctionnalités, tarifs, questions), aide et contact, confidentialité, conditions,
  mentions légales ; français, mêmes couleurs et polices que l'app, clair et sombre.
- FR-2902 Référencement : titre et description par page (accueil : mots-clés en tête et essai gratuit, titre ≤ 70
  caractères, description ≤ 160), lien canonique (`SITE_URL`), `hreflang` fr, robots `max-image-preview:large`,
  Open Graph et Twitter avec image 1200×630 et texte alternatif, données structurées en un graphe (éditeur, site,
  page, application avec offres dont l'essai à 0 €, questions identiques à celles affichées ; jamais de note ni
  d'avis inventés), bannière Safari si `SITE_APP_STORE_URL` contient l'identifiant, `robots.txt` (back-office et
  API exclus), `sitemap.xml`, résumé `/llms.txt` pour les moteurs et assistants IA ; polices réduites au latin
  (WOFF, axes inutiles figés) et préchargées.
- FR-2903 Aucun cookie, traceur ni ressource extérieure ; un seul script, local (FR-2907), ni script en ligne ni
  extérieur (CSP `script-src 'self'`) ; pages en cache 5 min,
  fichiers statiques 7 jours (noms versionnés).
- FR-2904 Mentions légales en configuration (`SITE_PUBLISHER`, `SITE_DIRECTOR`, `SITE_HOST`,
  `SITE_CONTACT_EMAIL`), jamais dans le dépôt ; absentes : signalées « à compléter » sur la page et alerte au
  démarrage.
  Médiateur de la consommation (2026-12-10) : `SITE_MEDIATOR_NAME`, `SITE_MEDIATOR_URL`, affiché dans les
  conditions et les mentions légales. Aucun choisi : section et mention masquées, jamais « à compléter » (décision du
  2026-12-30, médiateur pris au premier client) ; les apps renvoient aux conditions du site pour les recours.
- FR-2905 Boutons App Store et Google Play : liens `SITE_APP_STORE_URL` et `SITE_PLAY_STORE_URL`, sinon « Bientôt sur
  l'App Store » et « Bientôt sur Google Play ». Textes valables sur iPhone et Android (téléphone, App Store ou Google Play).
- FR-2906 Accueil animé (2026-12-06) : écrans de l'app (Journal, Profil, Semaine, Liste) recréés en HTML et CSS
  avec les couleurs et polices de l'app (Liste dans un cadre Android), données d'exemple
  sans légende (écrans fidèles à l'app), chiffre du calcul de cibles accompagné de son profil d'exemple ; animations en CSS seul : repas cochés qui remplissent les jauges sur place, articles cochés, jour
  sélectionné ; là où `animation-timeline` existe, barre de progression de lecture, apparitions au défilement et,
  sur grand écran, récit épinglé (téléphone fixe dont l'écran change au rythme du texte, `timeline-scope`). Mouvement réduit ou navigateur sans ces
  fonctions : écrans dans leur état final, tout visible. Aucun style en ligne (CSP `style-src 'self'`).
- FR-2908 Essai gratuit mis en avant (2026-12-06) : étiquette « 7 jours gratuits » en haut de l'accueil, lien
  « Essai gratuit » dans le menu, section en trois temps (aujourd'hui, jours 1 à 7, jour 7 : résiliation au moins
  24 h avant), essai rappelé sur chaque formule, prix affichés sous les boutons, question dédiée.
- FR-2907 Défilement fluide (2026-12-06) : `smooth.js`, sans dépendance, rien d'envoyé ni de stocké ; molette et
  liens d'ancre de la page glissent jusqu'à leur cible en déplaçant la vraie position de défilement (animations au
  défilement et récit épinglé inchangés). Tactile, clavier, barre de défilement, zoom, défilement horizontal,
  zones intérieures défilantes et mouvement réduit : natifs. Sans script : défilement natif, `scroll-behavior: smooth`
  sur les ancres.

## Statut au 2026-12-10
- Confidentialité, conditions et aide valables pour iPhone et Android : paiement Apple ou Google, données reçues
  de chaque boutique (telles que stockées : pas de pays de la boutique), résiliation, remboursement,
  restauration par boutique. Compteurs d'IA (90 jours) et codes d'invitation (spec 031) décrits : nom donné par
  l'éditeur, empreinte, 4 derniers caractères, dates, installation liée, aucune purge automatique.
- Conditions : projet de clause de rétractation (L221-18, L221-28 13°), remboursements par Apple ou Google ;
  médiateur en configuration. Textes des apps (iOS `LegalTexts`, Android `android_*_text`, 5 langues) alignés.
- 2026-12-11 : rétractation renvoyée à la boutique (achat et facturation par l'App Store ou Google Play,
  demandes auprès d'Apple sur reportaproblem.apple.com, de Google via support.google.com/googleplay/answer/2479637) ;
  clause de renonciation (L221-28 13°) retirée. Conservation (spec 028) : installation et données liées effacées
  après 24 mois sans activité, sauf abonnement encore conservé (25 mois après sa fin) ou invitation active ;
  invitation effacée 25 mois après sa fin (révocation, fin d'accès ; jamais activée : après sa création).
  Effacement sur demande par e-mail inchangé. Apps alignées (iOS : Apple seul ; Android : Google seul).

- 2026-12-22 : confidentialité : Cloudflare nommé comme sous-traitant, repas signalés (12 mois), adresse IP des connexions
  à l'administration (journal, 25 mois).

## Hors champ
Autres langues (en, es, de, it) ; badge officiel App Store (fichier Apple à télécharger) ; captures d'écran
réelles (données de démo des tests UI pas présentables : noms « J1 », alerte budget).

## À vérifier avant publication
- Textes de confidentialité et conditions relus par un juriste.
- Rétractation : renvoi à la boutique à valider (2026-12-11, aucune renonciation recueillie). Médiateur à
  choisir (adhésion payante).
- Codes d'invitation et installations : purges de la spec 028 (2026-12-11) à mettre en service avant la
  publication des textes.
- Conservation des transactions (25 mois après la fin) : purge quotidienne (spec 028 FR-2815) ; journaux du
  proxy (Caddy) sans adresse IP.
- Politique de l'app (`LegalTexts`) alignée sur le site (serveur, abonnement, adresse IP, réclamation CNIL).

## Correctifs du 2026-12-30 (revue avant soumission)
- Android annoncé disponible (question, données structurées, `llms.txt`, bandeau, tarifs) seulement avec une fiche Google Play
  configurée ; sinon « La version Android suivra ».
- Adresse inconnue : page « Cette page n'existe pas » (404, non indexée) dans un navigateur ; JSON pour `/v1` et `/admin`.
- Questions : plus de mention des mineurs, l'app est réservée aux adultes (conditions).
- Confidentialité : sauvegardes du serveur gardées 14 jours environ, protection exigée des sous-traitants.
