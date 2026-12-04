# Spec 024 : prix par région et calibration sur les tickets

## Contexte
Prix et budgets en euros France seulement (Open Prices, spec 011 ; spec 017 « Prix hors France » hors champ).
Ouverture à la Belgique, au Luxembourg, à Monaco et à la Suisse, où Ciqual reste valable ; prix France
transposés par un facteur de région, puis recalés sur les tickets de caisse de chaque utilisateur (magasin,
habitudes), y compris en France.

## Exigences
- FR-2401 Région de prix d'après la région de l'appareil : FR et MC (facteur 1), BE (0,96), LU (1,13) en euros ;
  CH (1,37) en francs suisses. Facteurs : niveaux de prix alimentation et boissons non alcoolisées 2024
  (Eurostat `prc_ppp_ind`, A0101 : FR 110,1, BE 105,3, LU 124,8, CH 158,5), taux moyen 2024 1 € = 0,9526 CHF
  (`ert_bil_eur_a`). Autres pays : prix France en euros, mention « estimation France » (FR-1712).
- FR-2402 Unités : coûts du catalogue, des repas, des courses, contrôles de budget et données envoyées à l'IA
  restent en euros France (aucun changement des entrées IA ni du backend) ; budget et montant payé en caisse
  dans la devise de l'utilisateur, tels que saisis. Conversion à l'affichage (coûts) et avant génération
  (budget ÷ facteur, arrondi au centime).
- FR-2403 Calibration automatique et secondaire (app « sans prise de tête ») : aucune incitation à saisir un
  ticket, saisie toujours facultative et repliée ; recalage silencieux quand des tickets existent.
  Facteur = médiane des rapports payé ÷ ticket estimé (euros France) des tickets saisis,
  au moins 2 tickets, estimés d'au moins 10 € ; borné entre 0,6 et 1,6 fois la base de la région. Recalculé à
  chaque fois, jamais stocké. La comparaison d'un ticket exclut ce ticket du calcul.
- FR-2404 Réglages → Préférences repas → Budget : origine des prix (moyennes France, niveau de la région, ou
  « ajustés à tes N derniers tickets : ±x % ») ; « Revenir aux prix moyens » ignore les tickets antérieurs.
- FR-2405 Budget par défaut, bornes et raccourcis convertis par la base de la région (56 € → 75 CHF), arrondis
  à 5.
- FR-2407 Habitudes d'achat (2026-11-30), Préférences repas → « Tes courses » : magasin (hyper ou supermarché ×1 ;
  proximité ×1,08) et gamme (premier prix ×0,91 ; un peu de tout ×1 ; grandes marques ×1,28), multipliés à la base de
  la région ; les tickets recalent ensuite autour de cette base. Mesures Open Prices : même produit, hyper ≈
  supermarché, proximité +8 % (Franprix +20 %, Monoprix +9 %) ; panier type au 1er quartile −9 % du catalogue, à la
  médiane +28 %. Départements à ±2 % (Annecy +14 %) : pas de prix par ville. Réglage de l'appareil (UserDefaults,
  SharedPreferences), sans champ de schéma.
- FR-2406 Export RGPD : région, devise, facteur ; budget et montants payés sans suffixe EUR.
- FR-2409 Budget minimum tenable (2026-12-01) : 50 € par semaine et par portion du foyer en France (sportif : en
  dessous, les cibles de protéines ne tiennent pas avec les prix relevés), converti par la base de la région (BE 50 €,
  LU 55 €, CH 70 CHF), maximum 300 € par portion ; raccourcis 50, 60, 70, 80, 100 € par portion. Budget enregistré en
  dessous (ancien réglage, foyer agrandi) remonté au minimum à l'ouverture du réglage. Note fusionnée avec le
  plafond : « Plafond X · minimum Y pour tes protéines ». Pays non gérés (Espagne, Italie…) : prix France, donc minimum France ; un minimum propre demande d'abord
  leur niveau de prix (Eurostat), hors de ce lot.

## À faire avant la sortie (décidé le 2026-12-02)
- Prix de l'Espagne, de l'Italie, de l'Allemagne et du Royaume-Uni (langues déjà gérées : es, it, de, en) : région
  gérée par pays, base Eurostat `prc_ppp_ind` (alimentation A0101) ÷ France, taux moyen pour la livre (GBP), puis
  minimum de budget (FR-2409), budget par défaut et raccourcis convertis ; calibration sur les tickets comme
  aujourd'hui. Vérifier la base avec quelques relevés Open Prices du pays. Table de composition et noms
  d'ingrédients : Ciqual garde le calcul (pas de table locale requise pour les prix).

## Hors champ
- Tables de composition locales : Allemagne (BLS 4.0 gratuit depuis décembre 2025), États-Unis (USDA FoodData
  Central), plus tard ; les prix de l'Allemagne passent avant la sortie (voir ci-dessus).
- Conversion des plannings existants : facteur appliqué à l'affichage, plannings passés compris.

## Statut au 2026-11-28
Implémenté : `PriceRegion`, `PriceLevel`, `ReceiptSample` (ShreddishCore, testés), `Prices` (app).
