# Spec 027 : budget sur le ticket, achats malins

## Contexte
Panier à 109,70 € pour un budget de 80 € : la génération visait ce qui est mangé dans la semaine (ticket moins
le stock gardé, spec 013), pas ce qui est payé en caisse. Pour l'utilisateur, la tolérance doit absorber un
léger surcoût, pas servir de cible. Autre cas : filet mignon de porc (19 €/kg) acheté en rôti de porc
(environ 7 €/kg), dégraissé, détaillé et congelé à la maison ; réflexe que l'app doit avoir sans le demander
dans le prompt.

## Exigences
- FR-2701 (amendé le 2026-12-01) : le budget se compare toujours au ticket de caisse. Le réglage « Le budget couvre »
  (ticket ou ce que je mange) est retiré : une semaine qui achète des paquets entiers (semoule, lentilles, huile) peut
  dépasser, sans alerte rouge (FR-2723), et le stock fait baisser les courses suivantes (FR-2722). Minimum estimé des
  notes « sous le minimum » : sur ce qui est mangé ; astuces d'office (FR-2718) : sur le ticket. Ancienne colonne
  Android gardée pour le schéma Room, plus lue.
- FR-2702 Le montant comparé au budget est le ticket partout : avertissements de génération, reprise des jours trop
  chers, pastille et barre de l'onglet Courses, carte de la semaine, carte de partage.
- FR-2703 Courses au-dessus du plafond après génération (amendé le 2026-11-30) : avertissement seulement, aucun
  appel de plus ; la reprise passe par « Réduire le coût » (FR-2703b). Reprise : 3 tours au plus, 6 repas au
  plus par tour. Chaque tour part des lignes de courses (paquets entiers) classées par coût par repas qui les
  utilise, la plus haute d'abord, et prend leurs repas du plus cher au moins cher jusqu'à couvrir l'écart au
  budget ; recettes sauvegardées, repas de session et repas verrouillés exclus. Chaque repas est renvoyé à l'IA
  en parallèle (brouillon sans étapes) avec le total des courses, le budget, son coût, les produits à retirer
  (« Sans : … ») et les ingrédients déjà achetés. Remplaçants d'une même ligne essayés ensemble, puis un par un ;
  gardés si la semaine coûte moins, sans s'écarter des cibles du jour (protéines : 5 g au plus sous la cible)
  ni répéter un plat. Arrêt sous le plafond ou quand un tour gagne moins de 1 €. Choix des repas partagé
  iOS / Android (`BudgetReduction`, `shared/golden/budget.json`).
- FR-2703b Encore au-dessus du plafond : l'avertissement (pleine largeur) propose « Réduire le coût », même
  reprise sur le planning enregistré, repas mangés ou sautés gardés.
  - 2026-12-08 : avertissement et « Réduire le coût » rattachés au planning qui les a déclenchés (plus au planning
    affiché), ce planning affiché à la fin de la génération. Jours avant aujourd'hui figés comme les repas cochés
    (`BudgetReduction.isReplaceable`, iOS et Android) ; statut et nom de chaque repas relus juste avant son
    remplacement (coché ou modifié pendant les appels : gardé).
  - 2026-12-08 : le planning généré est affiché pour toute alerte qui le concerne (budget, allergène, jour hors
    cible, macros estimées), pas seulement le budget, sinon l'alerte n'était visible nulle part ; sans alerte, la
    semaine affichée ne bouge pas (`alertPlanID` iOS, `alertPlanId` Android).
- FR-2707 Repères de prix (`BudgetGuide`) tirés du catalogue : sources de protéines (au moins 7 g pour 100 g et
  un quart des kcal ; boissons et aides culinaires écartées) avec leur prix pour 100 g de protéines mangées,
  hors produits exclus, allergies et régimes ; coût minimum d'un jour pour les cibles (protéines par les 4
  sources les moins chères, reste des kcal par les 3 sources d'énergie les moins chères, 400 g de fruits et
  légumes au prix médian), × 1,3 sur le ticket (paquets entiers) ou × 1,1 sur ce qui est mangé.
- FR-2708 Dès la première demande (semaine, jour, remplacement), l'IA reçoit `budget_guide` : les sources
  chiffrées, un prix plafond des protéines tiré du budget (ce qui reste du budget du jour après féculents et
  légumes, réparti sur la cible de protéines, × 1,5, jamais sous les 4 moins chères) et le minimum de la tâche.
  Consigne : protéine principale sous ce plafond, les plus chères jamais ; peu de produits différents,
  réutilisés pour finir les paquets. Les listes de produits « bon marché » écrites en dur sont retirées.
- FR-2710 Génération rapide (2026-11-30) : réponse compacte de l'IA, ingrédient en une ligne « nom | quantité
  unité » (« Œuf | 2 piece (60 g) », motif imposé par le schéma, rayon déduit par l'application) ; plat répété
  jamais motif de rejet de la semaine : les déjeuners et dîners en trop (même composition plus de 2 fois)
  remplacés un par un par un repas brouillon sans étapes (`MealDraftResponse`), jours hors cible régénérés ;
  ingrédients ambigus de toutes les reprises demandés en un seul appel. Consigne de variété alignée sur la
  composition comptée par l'application. Raisonnement « low » (« none » mesuré : semaine rejetée, kcal +7 %,
  protéines sous la cible).
- FR-2709 Avant de générer : plafond de la période sous le minimum estimé (foyer et niveau de prix compris)
  → note « Budget sous le minimum estimé… » dans « Planifier » et sous le budget dans Préférences.
- FR-2711 Morceaux à préparer (2026-11-30) : poulet entier, cuisses à désosser, rôti à dégraisser ne sont
  jamais envoyés à l'IA comme sources (le morceau courant reste : « Filet de poulet ») ; achat malin accepté
  (FR-2706) : le morceau courant est chiffré au prix de l'équivalent préparé, dans les repères comme dans le
  minimum. L'utilisateur qui ne décarcasse pas ne se voit jamais imposer un poulet entier.
- FR-2712 Minimum réaliste : protéines comptées aussi depuis les féculents (riz, pâtes, avoine, lentilles :
  ≈ 35 g par jour), féculents = produits céréaliers et pommes de terre (pas l'huile, la farine ni le sucre),
  matière grasse manquante par l'huile la moins chère. Repère : semaine sobre sans poulet entier (fromage blanc,
  filet, œufs, lentilles, féculents, surgelés, colza) chiffrée par `ShoppingListBuilder` à ≈ 63 € mangés,
  ≈ 70 € de ticket la première semaine ; le minimum reste en dessous.
- FR-2713 Produits courants dans `budget_guide`, calculés depuis le catalogue (jamais écrits en dur) :
  `cheap` (féculents les moins chers aux 1 000 kcal, huile la moins chère, fruits et légumes les moins chers au
  kg) et `pricey` (matières grasses, oléagineux, produits sucrés, sauces et fruits dont le plus petit paquet
  coûte au moins 2,50 € et qui ne sont pas parmi les moins chers de leur rôle : huile d'olive, graines de chia,
  amandes, sauce soja, fruits rouges surgelés…). `budget_level` calculé par l'application (budget sur le
  ticket ÷ minimum) : `tight` (< 1,15), `normal`, `comfortable` (≥ 1,6). Consigne : tight = sources de
  protéines les moins chères pour la plupart des repas, jamais de `pricey` ; normal = au plus un `pricey` sur
  la période, en petite quantité ; comfortable = libre. Aucun rejet ni reprise automatique sur le coût
  (FR-2703).
- FR-2714 Restes reportés (FR-1706) comptés dans le coût de la génération comme dans l'onglet Courses : les
  paquets entamés non périssables du planning précédent sont déduits avant l'avertissement de dépassement.

- FR-2715 Astuces (2026-11-30), toujours proposées, jamais imposées : achats malins avec préparation (poulet entier
  à découper, rôti de porc à dégraisser) et produits faits maison ajoutés au catalogue (gluten de blé → seitan maison,
  15,90 €/kg, 2 relevés Open Prices, prix de repli ; protéines de soja texturées, 15,53 €/kg, 14 relevés ; aliment
  Ciqual préparé, g achetés par g mangé tirés du bilan des protéines : 0,275 et 0,372). Réponses dans
  `SmartBuyChoices` (oui, non, pas encore) : Préférences repas → « Astuces pour payer moins » (interrupteurs, prix
  au kg préparé ou pour 100 g de protéines face au filet) ; avant de générer, budget sous le minimum → carte
  « Astuces pour tenir ce budget » : astuces sans réponse qui baissent le minimum d'au moins 1 €, à cocher selon ce
  que l'utilisateur se sent de faire (2026-12-02, remplace « Oui, j'essaie » / « Non merci ») ; liste figée à
  l'ouverture, en cocher une ne retire pas les autres ; décochée, de nouveau sans réponse. Les repas n'en utilisent qu'une fois acceptées (`budget_guide` sous le nom
  mangé : « Seitan maison », « Protéines de soja texturées réhydratées »). Whey écartée : médiane Open Prices
  40,88 €/kg (9 relevés), ≈ prix du filet par gramme de protéines. Consignes : légumineuses sèches en féculent d'au
  moins 3 repas principaux en tight, thon et poissons en conserve au plus 2 repas sur 7 jours quel que soit le budget.
  Seitan (2026-12-02) : description complétée par la farine lavée (méthode « WTF » : farine à 12 g de protéines ou
  plus, pétrie puis rincée jusqu'à ne garder que le gluten), le gluten en sachet étant rare en grande surface ;
  simple mention, prix et courses toujours calculés sur le gluten (rendement 30–50 % du poids de farine selon les
  sources, gain net seulement avec une farine à moins de 1 €/kg).
- FR-2716 Astuce économie du jour sur l'accueil (onglet Semaine) : 7 conseils en rotation (même conseil le même jour
  sur les deux plateformes), masquable jusqu'au lendemain ; aucun montant non tiré du catalogue ou d'Open Prices.
- FR-2717 Protéines adaptées au budget (2026-12-01) : sans réglage manuel, le g/kg de l'objectif (2,0 en sèche et
  recomposition, 1,8 en prise de masse) descend par paliers de 0,1 jusqu'à ce que le minimum estimé d'une semaine
  (une portion, euros France, base du budget, astuces acceptées) tienne sous le plafond ; jamais sous 1,6 g/kg
  (bénéfice plafonnant vers 1,6 g/kg, méta-analyse Morton 2018). Cibles du jour, journal et génération suivent.
  Macros → Protéines : « Ajustées à ton budget » et note (réduites, jamais sous 1,6 g/kg ; personnaliser pour garder
  sa valeur, panier plus cher), sans montant. Réglage manuel jamais ajusté ; budget insuffisant pour lui : note
  « ton budget ne suffit pas : le panier coûtera plus cher et les repas ne pourront pas rester bon marché ».
  Profil de référence (86,8 kg, sèche), plafond 60,50 € : 1,7 g/kg ; avec poulet entier accepté : 2,0 g/kg.
  Sèche avec réglage manuel sous 1,6 g/kg : note prioritaire en rouge « Attention, perte musculaire » (remonter à
  1,6 g/kg au moins) ; pas en prise de masse ni recomposition.
- FR-2718 Astuces par planning (2026-12-01) : un « oui » à un achat malin (poulet entier, rôti de porc) ne s'applique
  d'office que si, à la génération, le budget est serré : plafond de la période sous 1,15 × le minimum estimé sans
  achat malin (le minimum est optimiste : à 55 €, « Routine », minimum sous le plafond mais tickets de 73 et 80 €
  sans le rôti, évals du 2026-12-01). Les astuces sont aussi proposées avant de générer dès que le budget est
  serré (le minimum n'est affiché que s'il dépasse le plafond) ; sinon jamais
  d'office : la carte « Astuce pour payer moins cher » des courses le propose à chaque planning et sa réponse ne vaut
  que pour lui (gardée aussi pour l'appareil). Réponses par planning dans `PlanHacks` (appliquée, acceptée, refusée ;
  UserDefaults iOS, préférences « device » Android). Appliquée : `budget_guide` nomme le produit acheté (« Rôti de porc
  dégraissé », « Poulet entier découpé ») au prix préparé, les recettes sont réécrites sous ce nom, rattachées au
  morceau d'origine et chiffrées au kg préparé : coût des repas, ticket de l'accueil et courses concordent ; la ligne
  de courses montre seulement la préparation (le client n'a jamais vu le morceau d'origine). Acceptée sur la carte :
  « Au lieu de … » et « Revenir à … ». Seitan et soja texturé suivent toujours leur interrupteur. Constat du
  2026-12-01 (A12, 55 €, rôti accepté de longue date) : filet mignon à 19 €/kg dans les 14 repas principaux, recettes
  à 81 € face à un ticket de 62 €, rôti remplacé sans avoir été vu.
- FR-2719 Façon de manger (2026-12-01), Préférences repas → « Comment tu veux manger ? » : routine (mêmes plats
  souvent), équilibré (défaut), varié. Même composition de déjeuner ou dîner au plus 3 / 2 / 1 fois par semaine ; une
  même protéine principale (source maigre qui apporte le plus de protéines au repas) dans au plus 50 / 35 / 25 % des
  déjeuners et dîners (7 / 5 / 4 sur 14) ; au-delà, repas remplacés un par un avec un retour « prends une autre
  source de protéines ». Consigne `variety` dans le prompt. Minimum estimé : sources maigres les moins chères mêlées
  à parts égales, 2 / 3 / 4 selon la variété (varié un peu plus cher). Réglage de l'appareil. Thon et poissons en
  conserve : 2 repas au plus, aussi dans la détection. Semaine : `budget_guide.main_protein_max_meals` (maximum par
  protéine principale) ; remplacement : protéines déjà au maximum à éviter et 3 sources maigres encore possibles,
  les moins chères, avec les repas restants. Évals du 2026-12-01 : 9 semaines sur 10 sans repas en trop.
- FR-2720 Prix avant variété (2026-12-01) : réglage « Auto » par défaut, variété selon la marge du plafond sur le
  minimum estimé en équilibré (sous 1,15 × : routine ; à partir de 1,6 × : varié ; équilibré entre les deux), comme
  les protéines adaptées. Choix manuel gardé ; plus varié que l'automatique : « Avec ce réglage, ton budget risque de
  ne pas suffire : le panier coûtera plus cher. » Toujours affiché : « Plus tu manges varié, plus le panier coûte
  cher. » Ordre : santé, puis prix, puis variété. Une reprise de variété est refusée si elle fait passer ou monter
  le ticket au-dessus du plafond, sauf pour retirer un poisson en conserve en trop (mercure) ; la réduction du coût
  n'est bloquée que par des compositions répétées ou un poisson en conserve en trop, jamais par une autre protéine
  plus présente.
- FR-2721 Courses dans l'onboarding (2026-12-01) : après le profil (« Continuer »), étape « Tes courses » : budget
  (mêmes réglages que Préférences repas), magasin et gamme, façon de manger (Auto par défaut) ; bouton « Calculer mes
  besoins » toujours visible en bas, « Modifiable à tout moment dans Préférences repas. » Préférences enregistrées
  avec le profil.
- FR-2722 Paquets entamés (2026-12-01) : le stock non utilisé passe d'un planning au suivant tant qu'il reste bon
  (FR-2723), 4 plannings remontés au plus (avant : restes de la semaine précédente seulement, le stock plus ancien
  était racheté).
- FR-2723 Conservation par produit (2026-12-01) : chaque produit du catalogue porte les jours où un paquet entamé reste
  bon (`keeps` dans `tools/prices/foods.json`, jour d'ouverture = 0 ; portions scellées comme pots et œufs : vie
  scellée ; repères des tableaux de conservation USDA et universitaires et mentions « à consommer dans les x jours
  après ouverture », le plus court retenu ; ex. viande hachée, volaille,
  poisson 1, pièces de porc ou bœuf 2, fromage blanc, lait, conserve ouverte 3, pain de mie 5, pots de yaourt 10,
  carottes, pommes, œufs 21, beurre 30, huile 60, farine et avoine 180, surgelés 240, riz, pâtes, légumes secs
  365). Stock acheté au premier jour d'un
  planning utilisable dans un planning suivant si son dernier jour tombe au plus `keeps` jours après ; reste « pour la
  suite » (stock gardé du ticket) si `keeps` ≥ 13 jours, sinon compté perdu. Ligne de courses : « Reste X, se garde N
  jours » (« à finir le lendemain de son ouverture » pour 1) ; achat malin : « Congèle ce qui ne sert pas
  dans les N jours ». Budget sur le ticket : dépassement du plafond expliqué par le seul stock gardé = « Hors stock,
  dans le plafond » (ambre), avertissement « courses estimées à X, dont Y de stock pour les semaines suivantes : ce qui
  est mangé reste sous le plafond de Z », pas d'alerte rouge ni de « Réduire le coût ». Hors champ : viande fraîche
  prévue loin du jour des courses (contrôle du planning, pas du stock).
  Suivi du stock (2026-12-01) : article, quantité et « Bon jusqu'au … » (« Se garde encore longtemps » au-delà de
  60 jours), sur la page « Gérer mon stock » (FR-2725). Seuls les articles cochés passent au stock.
  Onglet Courses (2026-12-07) : la carte « Ton stock, déduit de la liste » (doublon de la page) et l'icône en haut à
  droite sont remplacées par un bouton « Mon stock » bien visible sous le budget (« N produits déduits de la liste »,
  sinon « Ajoute ce que tu as déjà : il sort de la liste. »), aussi sur la liste vide.
- FR-2724 Vrac (2026-12-01) : produit vendu aussi en vrac (`loose` dans `tools/prices/foods.json` : poids d'une pièce,
  baisse du prix au kg en filet ; `prices.json`, 8e colonne). Pièces entières (marge de 0,15 pièce) au prix du
  catalogue, sauf si le filet ou le sachet coûte moins ; reste d'une pièce entamée ni stock ni perte. Ligne :
  « N pièces en vrac (~X g) ». Au 2026-12-01 : oignons 110 g, carottes 120 g, pommes de terre 150 g, filet 30 % moins
  cher au kg (hypothèse : les relevés Open Prices ne séparent pas vrac et filet ; à vérifier). Courgettes, tomates, ail
  et autres légumes sans format restent au poids. Échalote absente du catalogue.
- FR-2725 « Gérer mon stock » (2026-12-01) : page ouverte depuis l'onglet Courses (même sans liste). Stock au début
  du planning affiché (sinon semaine qui commence aujourd'hui) : restes des courses cochées et articles ajoutés,
  quantité achetée (« ~ » si estimée), « Bon jusqu'au … ». Ajouter : produit du catalogue par autocomplétion,
  quantité exacte, ou estimée (pièces pour un produit à la pièce ou en vrac, sinon format du catalogue × plein, ¾,
  ½, ¼, un fond). Modifier ; « Je n'en ai plus » : article ajouté supprimé, reste calculé déclaré épuisé ce jour
  (achats suivants comptés). Réglage de l'appareil (pas de champ de schéma), exporté, effacé avec les données.
  Article ajouté entré une seule fois dans la chaîne des plannings : au plus ancien planning suivi qui finit le
  jour de l'ajout ou après (ajouté avant : au plus ancien), puis reporté et consommé comme un reste ; trou entre
  plannings ou plus de 4 plannings : toujours là s'il se garde. Article qui ne tient pas jusqu'à la fin du
  planning : montré à part, pas déduit. Déclaré aussi à écouler : déduit une fois. Correctif du même jour : le stock
  consommé par un planning est recalculé avec son stock entrant (les articles enregistrés ne gardaient pas la part
  prise dans le stock : un reste était redéduit chaque semaine). Stock envoyé à l'IA dans `ingredients_to_use`
  (à utiliser en priorité) avec les ingrédients déclarés, déduit des courses une seule fois ; il remplace la question
  « Des ingrédients à écouler ? » de « Planifier » (carte « Ton stock » et lien vers la page ; la régénération d'un
  jour garde sa saisie). 2026-12-08 : jour régénéré, stock envoyé aussi, en plus de la saisie du jour (iOS ne
  l'envoyait pas, Android si) ; repas remplacé : ni stock ni saisie, sur les deux apps. Repas sautés : leurs ingrédients restent en stock. Page redessinée comme les courses : carte
  de tête (valeur, articles), cartes par rayon, menu « … » (Modifier, Je n'en ai plus), saisie en pastilles.
  Frais ou surgelé (2026-12-03) : produit frais au poids (ni pièce, ni déjà surgelé) ajouté « Surgelé » : nommé
  « … · surgelé », rangé sur la ligne surgelée (rayon surgelés, 8 mois, sachets 750 g ou 1 kg) ; frais par défaut.
  Sous la carte Surgelés de la page, le mot « surgelé » est omis (déjà dit par le rayon).
  2026-12-20 : repas sauté après l'achat (journal après coup, FR-018d spec 001) : la part de la ligne cochée qu'il
  devait prendre reste aussi en stock (seuls les repas non sautés consomment les achats ; avant, seul le paquet
  entamé était reporté), au plus ce que demandaient les repas sautés (article remplacé ou achat malin accepté
  depuis l'achat : pas de stock en plus). Ligne cochée sous une ancienne clé rattachée à sa clé actuelle. Statut
  changé (journal, montre, rappel) : courses du planning suivant recalculées (avant : seulement à l'affichage de
  leur planning). Listes validées toujours figées.
  Corrections (2026-12-08) : un article corrigé (ajouté ou reste calculé) entre au début du planning affiché (au plus
  tôt aujourd'hui), plus à son jour d'ajout d'origine : la quantité saisie est celle montrée, déjà diminuée des repas
  d'avant, qui la consommaient une seconde fois. Un ajout entre toujours aujourd'hui. Quantité préremplie sans
  séparateur de milliers et relue selon la langue (Android : « 1 500 g » bloquait l'enregistrement en français,
  devenait 1,5 g en anglais). Article estimé corrigé sans changer la quantité : reste « ~ ». « Ne tient pas jusqu'à
  la fin du planning » : seulement les articles ajoutés encore là et bons au début de la période (repas d'avant
  déduits) qui ne tiennent pas jusqu'à sa fin, plus ceux déjà mangés ni ceux qui tiennent. iOS : valeur du stock
  convertie une seule fois dans la devise de l'utilisateur.
- FR-2727 Lignes cochées = achats (2026-12-08) : une ligne cochée est un achat réel. Elle survit à la reconstruction
  de la liste (repas mangés ou sautés, repas remplacé, foyer, prix, rouverture), avec sa quantité, ses paquets et son
  prix d'origine, même si ses repas ont disparu ; seules les lignes non cochées sont recalculées. Une ligne recalculée
  de même clé ne garde que ce que les paquets cochés ne couvrent pas (repas ajouté ou agrandi après l'achat) : ligne
  complémentaire non cochée, quantité et prix de ce complément ; sinon elle disparaît. « Déjà chez toi » coché (0)
  ne couvre qu'une ligne à 0. Article coché sous une ancienne clé (spec 020) : rattaché à sa clé actuelle. Décocher
  (ou « Tout décocher ») rend la ligne au calcul. Avant, les coches étaient gardées par clé sur les seules lignes
  recalculées depuis les repas prévus : au fil de la semaine, les lignes cochées sortaient de la liste, et la
  validation automatique de fin de semaine figeait une liste presque vide (5 restes reportés avant, 0 après dans la
  semaine type). Pas de champ de schéma : `isChecked`, `totalQuantity` et `costEUR` portent l'achat, les paquets se
  déduisent de la quantité. « Valider les courses » dès que toutes les lignes à acheter sont cochées (« Déjà chez
  toi » non exigé) ; liste validée non modifiable (coches figées). « Rouvrir » demande confirmation et garde les
  coches. Limite connue : la couverture d'un achat est comparée aux seuls repas encore prévus, la part déjà mangée
  depuis l'achat n'est pas retranchée.
- FR-2728 Le stock baisse quand on mange (2026-12-08) : la page « Gérer mon stock » et le compteur du bouton « Mon
  stock » montrent le stock entrant du planning moins ce qu'ont pris ses repas marqués mangés (part mangée d'un repas
  mangé en partie), produit par produit, même clé d'achat et même part comestible que le report ; produit épuisé
  retiré. Ni à la génération, ni pour un repas prévu ou sauté. Calcul dérivé, rien d'enregistré : un repas décoché
  rend sa part. Report au planning suivant inchangé (tous les repas non sautés y comptent déjà), sans double compte.
  Corriger un article repart de la quantité montrée : la part déjà prise par les repas mangés y est rajoutée à
  l'enregistrement, pour ne pas la retirer deux fois. Avant, la page montrait le stock entrant, qui ne descendait
  jamais en cours de semaine. Limite : un article ajouté en cours de semaine compte aussi les repas mangés avant son
  ajout (comme au report). La liste de courses déduit toujours le stock entrant des repas restants.
- FR-2726 Viande à la coupe (2026-12-07) : filet et cuisses de poulet, escalopes de dinde, steak de bœuf, filet
  mignon, rôti ou côtes de porc (`weighed` dans `tools/prices/foods.json`, 9e colonne de `prices.json`). Achetés au
  poids, sans barquette ni reste (formats du catalogue gardés pour estimer le stock), jamais sur la ligne surgelée,
  même si un repas dit « surgelé » ou « congelé ». Dans « Gérer mon stock », l'option devient « Congelé » (congelé à
  la maison) : article nommé « … · congelé » (l'IA sait qu'il faut le décongeler), sur la ligne du frais, déduit des
  courses, 8 mois de conservation ; le reste s'achète frais. Achat malin vers un produit à la coupe (filet mignon vers
  rôti) : au poids aussi ; poulet entier, haché, jambon, poisson inchangés. Article déjà enregistré « Surgelé » sur
  ces viandes : relu comme congelé ; liste non validée recalculée à l'affichage (clés changées).
- FR-2704 Barre du budget : zone de tolérance du budget au plafond, repère entre les deux ; plein = mangé
  cette semaine, clair jusqu'au ticket = stock pour la suite ; couleur selon le montant comparé (vert dans
  le budget, ambre dans la tolérance, rouge au-delà).
- FR-2705 Achats malins calculés, jamais codés par paire : chaque viande du catalogue décrit son morceau
  (`tools/prices/foods.json`, clé `cut` : animal, forme, part gardée après préparation, préparation, aliment
  Ciqual paré de référence ; `prices.json`, `cuts`). Équivalent proposé pour un produit : même animal, même
  forme (un haché ne remplace jamais un morceau), protéines à ±15 % et au plus 5 g de lipides de plus pour
  100 g paré, au moins 30 % moins cher au kg paré ; le moins cher s'il y en a plusieurs. Ajouter un produit au
  catalogue suffit à étendre les propositions. Au 2026-11-29 : filet mignon → rôti ou côtes de porc (paré à
  90 %), filet de poulet → poulet entier (60 % gardés une fois découpé). Parts gardées : estimations.
- FR-2706 Proposition, jamais imposée : carte « Astuce pour payer moins cher » en tête de liste (avant
  validation des courses), équivalent, prix au kg préparé face à l'original, préparation ; « Oui, je prends »
  ou « Non merci ». Réponse gardée pour les semaines suivantes (UserDefaults, exportée, effacée avec les
  données). Accepté : ligne recalculée (libellé, quantité ramenée à la part gardée, paquets et prix de
  l'équivalent, coches gardées ; reste d'un produit frais congelé : stock gardé, pas perdu), note sous la ligne, appui long « Revenir à : … ». Le ticket et le budget
  (génération comprise) suivent. La recette garde son nom.
- FR-2726 Budget par portion (2026-12-15, QA 032) : le budget saisi vaut pour une semaine et une portion (une personne
  adulte du foyer). Budget et plafond du foyer = montant saisi × portions (`Household.portions` : 1 + portions des
  membres) × jours ÷ 7, × (1 + tolérance) pour le plafond (`Preferences.budget(days:portions:)`,
  `GenerationSettings.budget(days, portions)`). L'IA prévoit une portion avec le montant saisi (÷ facteur de prix) ;
  le coût du planning (une portion) est contrôlé face au budget du foyer ÷ portions. Réglage : « Par semaine et par
  portion », bornes et raccourcis d'une portion (FR-2409 ne multiplie plus les bornes par les portions), plafond
  par portion, note « Pour ton foyer de N portions : budget de X par semaine, plafond Y » (seul : le montant vaut
  pour une personne). Minimum pour les cibles (FR-2709) : comparé au plafond du foyer (les deux × portions),
  montré par portion dans le réglage, pour le foyer avant de générer. Carte des courses et de la semaine,
  partage, ticket réel : montants du foyer, « Budget X pour N portions » quand N > 1. Montant enregistré avant ce
  changement gardé tel quel, lu par portion (pas de migration ; un ancien total au-dessus du maximum par portion
  n'est pas ramené). Export : `preferences.weeklyBudget` par portion, unité écrite dans `prices.note`.
- FR-2727 Bandeau du budget (2026-12-15, QA 032) : calculé à l'ouverture du planning d'après les courses du foyer
  (comme la pastille, `BudgetStanding`), plus dans l'avertissement de la dernière action (montants d'une portion) :
  au-dessus du budget mais sous le plafond, information neutre « Courses estimées à X, un peu au-dessus de ton
  budget de Y (plafond Z). » ; au-dessus du plafond par le seul stock, information ; au-dessus du plafond, alerte
  tomate avec « Réduire le coût » (FR-2703b). Tous effaçables (« Masquer ce message ») : position effacée gardée par
  planning (`BudgetNotice`, réglage de l'appareil, effacé avec les données), bandeau de nouveau montré quand la
  position change. Courses au-dessus du plafond : toujours une alerte de fin d'action (planning montré).

## Hors champ
- Consigne à l'IA sur le ticket (partage d'ingrédients entre jours) : la règle « finis le paquet » existe déjà.
- Étape de parage dans la session de batch cooking.

## Évaluation (2026-11-30)
Banc `android/core/src/test/kotlin/app/shreddish/core/BudgetEval.kt` (vraies générations, `SHREDDISH_EVAL=3`) :
sèche 2 172 kcal / 174 g de protéines, 4 repas, 20 min, budget 55 € sur le ticket, tolérance 10 % (plafond
60,50 €). Avant : tickets 81,06 / 96,11 / 91,39 €, 8 appels.
Après (FR-2703, FR-2707 à FR-2709) : tickets 69,99 / 49,38 / 68,98 € (moyenne 62,78 € contre 89,52 €, −30 %),
protéines 171 à 178 g chaque jour (premier essai sans sources maigres : jusqu'à 143 g, corrigé), 20 à 29 appels,
3,5 à 6 min. Minimum estimé pour ce profil : 64,61 € ; 55 € déclenche la note FR-2709. Lignes restantes : poulet
entier et fromage blanc (utilisés partout, inamovibles), huile d'olive (bouteille entière, 6,23 €).

Génération (mêmes conditions, 2026-11-30) : avant 118 s, 31 appels (semaine 56 s, réduction 3 tours 36 s,
reprises par jour) ; après FR-2710 : 32 à 37 s, 4 à 7 appels, 4 400 à 6 800 jetons en sortie, protéines 171 à
176 g, tickets 58,62 / 64,09 / 69,73 € sans reprise du coût. Budget par défaut : 60 € + 10 %, note « prix moyens
nationaux » sous le budget. Semaine jour par jour en parallèle mesurée : 33 s mais 13 à 16 appels et 1,5 fois
les jetons ; écartée.

### Phase budget (2026-11-30)
Évals sur 3 semaines enchaînées (restes reportés, budget 55 €, n = 3) avant FR-2711 à FR-2714 : avec poulet
entier, ticket moyen 66,8 € (mangé 47,8 €) ; sans poulet entier, 80,6 € (mangé 67,7 €), thon 14 à 21 € et filet
15 à 18 € par semaine, extras (huile d'olive, chia, amandes, fruits rouges) ≈ 10 à 15 €. Minimum affiché sans
poulet entier : 83,54 € (au-dessus de la semaine sobre de référence). Prix Open Prices : catalogue ≈ +10 % du
1er quartile (−28 % de la médiane brute), à produit identique hyper ≈ supermarché, proximité +8 %, départements
à ±2 % (Annecy +14 %) : réglage magasin et gamme reporté (≈ ±10 %).
Après FR-2711 à FR-2714 (sans poulet entier) : ticket moyen 71,7 € (67 à 75 €), mangé 66,0 €, aucun produit
`pricey`, 2 à 4 appels, 17 à 28 s ; protéines ≈ 48 € (thon 14 à 22 €, filet 16 à 22 €, fromage blanc). Avec
légumineuses et thon limité : ticket 70,5 € (semaines 2 et 3 : 68,0 et 71,6 €), mangé 61,7 €, thon 0 à 10,70 €,
2 à 9 appels, 18 à 31 s ; kcal +3 à +6 % certains jours (dans la tolérance de l'application, ±10 %). Avec astuces
acceptées (poulet entier, seitan) à 55 € : ticket 59,8 € (65,5 / 52,3 / 61,5 € par semaine), sous le plafond de
60,50 €, mangé 50,4 € ; seitan jamais choisi (poulet entier accepté moins cher par repas). Minimums affichés pour ce
profil : 69,72 € sans astuce, 60,56 € poulet entier, 55,44 € seitan, 52,25 € toutes.
Protéines adaptées (FR-2717), 55 €, sans astuce (1,7 g/kg, 148 g) : ticket 62,2 € (69,1 / 56,5 / 61,0 € par
semaine), mangé 53,5 €, protéines 146 à 151 g, kcal 2 181 à 2 291, 2 à 9 appels, 17 à 29 s.
Critères de réussite (sans poulet entier, 3 semaines enchaînées, n = 3) : mangé moyen ≤ 62 €, ticket des
semaines 2 et 3 ≤ 68 €, protéines ≥ cible − 5 g et kcal à ±5 % chaque jour, variété inchangée, ≤ 7 appels et
< 60 s par semaine dans la plupart des essais.

## Statut au 2026-11-29
Implémenté : `BudgetBasis`, `Cut`, `SmartBuy`, `SmartBuyChoices` (ShreddishCore, testés), réglage, barre,
proposition et ligne de courses.
