# Spec 023 : backend, lot 2 (proxy OpenAI)

Créée le 2026-11-27. Suite de la spec 022. Côté serveur seulement : l'app iOS garde sa clé de build (spec 009)
et n'appelle pas encore le serveur ; branchement de l'app au lot suivant. Mis à jour le 2026-12-11 : apps iOS
et Android branchées le 2026-12-04 (spec 031).

## Problème
La clé OpenAI doit quitter l'app (constitution, principe III). Le quota de la spec 022 compte des actions
utilisateur, mais une action fait plusieurs appels OpenAI. Décompte au 2026-11-27, pire cas :
- semaine de N jours : 1 `week` + 18N `day` + (1 + 2N) `foodMatch`, soit 7 + 20N (147 pour 7 jours) ;
- jour régénéré : 12 `day` + 2 `foodMatch` = 14 ;
- repas remplacé : 6 `meal` + 1 `foodMatch` = 7 ;
- recette : 1 `recipe` par repas sans recette (35 au plus après une semaine de 7 jours à 5 repas).

## User stories

### US1 (P1) : une action ouvre un ticket d'appels
Consommer une unité de quota (spec 022 FR-2206) renvoie aussi un ticket : droit à un nombre borné d'appels IA
pour cette action, pendant une durée courte.
- Étant donné une semaine consommée, alors ticket `week` valable 15 min pour 40 appels au plus.
- Étant donné un ticket épuisé, expiré, ou d'une autre installation, alors refus.

### US2 (P1) : l'app appelle l'IA sans clé
L'app envoie la requête de génération au serveur avec son jeton et son ticket ; le serveur appelle OpenAI
avec sa clé et renvoie la réponse telle quelle, en flux si demandé.
- Étant donné un ticket valide, alors réponse d'OpenAI renvoyée, flux compris.
- Étant donné un champ hors liste (modèle, conservation…), alors ignoré : le serveur fixe ces valeurs.
- Étant donné une erreur d'OpenAI, alors erreur propre au serveur, jamais l'erreur OpenAI brute (l'app
  lirait 401 comme « clé invalide »).

### US3 (P2) : un échec d'OpenAI ne coûte rien
- Étant donné un appel en échec côté OpenAI, alors il ne compte pas dans le ticket : nouvel essai possible
  tant que le ticket est valide. Aucune unité de quota rendue (choix produit : l'action reste comptée).

## Exigences
- FR-2301 : consommation (spec 022 FR-2206) : crée dans la même transaction un ticket lié à l'installation et
  au type d'action ; renvoie son identifiant, son expiration et son plafond d'appels.
- FR-2302 : plafond d'appels par type, en configuration : `week` 40, `day` 10, `meal` 24 (« Réduire le coût »,
  spec 027 : 3 tours de 6 repas proposés et d'un rapprochement d'aliments), `recipe` 1.
  Durée de vie : 15 min. Remplacer K repas = K unités `meal`, K tickets.
- FR-2303 : schémas de réponse admis par type de ticket : `week` : `WeekPlanResponse`, `DayPlanResponse`,
  `FoodMatchResponse` ; `day` : `DayPlanResponse`, `FoodMatchResponse` ; `meal` : `MealReplacementResponse`,
  `FoodMatchResponse` ; `recipe` : `RecipeResponse`. Autre schéma : refus « requête invalide », appel non
  compté. `foodMatch` n'a pas de quota propre : toujours dans le ticket d'une action.
- FR-2304 : chaque appel : jeton, ticket, abonnement actif (spec 022 FR-2209) revérifiés ; compteur d'appels
  incrémenté en une opération atomique (N appels simultanés pour R restants : exactement min(N, R) acceptés).
- FR-2305 : requête transmise à OpenAI construite par le serveur à partir des seuls champs admis :
  instructions, entrée, format de sortie (schéma JSON strict), flux. Fixés par le serveur : modèle,
  `store: false`, raisonnement court, plafond de jetons de sortie. Corps de plus de 256 Ko refusé.
- FR-2306 : modèle fixé par le serveur (configuration). En mode serveur, le modèle libre de l'app
  (spec 021 FR-2115) est ignoré.
- FR-2307 : réponse en flux transmise au fil de l'eau, sans mise en mémoire ; client déconnecté : appel à
  OpenAI interrompu.
- FR-2308 : erreurs : OpenAI injoignable ou en erreur : `upstream_error` (502) ; délai dépassé :
  `upstream_timeout` (504) ; clé serveur absente : `ai_unavailable` (503), service IA coupé. Ticket inconnu
  ou d'une autre installation : `ticket_invalid` (403) ; expiré : `ticket_expired` (410) ; épuisé :
  `ticket_exhausted` (429). Appel en échec (502, 504) : décompté du ticket (US3).
  - 2026-12-08 : même lecture sur iOS (`ServerAccess.error`) et Android (`BackendProtocol.check`) : le code
    l'emporte, le statut seul sinon. 402 : accès requis ; `quota_exceeded` : quota (heure de remise à zéro) ;
    `rate_limited` et 429 sans code connu : trop de demandes ; 504 : délai ; 502 : indisponible, un nouvel essai ;
    401, 403, 410, 503 et codes de ticket : indisponible, sans nouvel essai ; autre 5xx : indisponible. Messages
    fixes et traduits (« Service IA momentanément indisponible », « Le service IA met trop de temps à
    répondre », « Une erreur est survenue. Réessaie. ») : ni statut, ni nom du fournisseur, ni message brut à
    l'écran ; le détail va aux journaux de l'appareil.
- FR-2309 : ni requête ni réponse d'OpenAI dans les traces ; statut et durée seulement.
- FR-2311 : consignes système imposées par le serveur selon le schéma (planning, recette, choix Ciqual) ;
  celles envoyées par l'app sont ignorées. Schéma de réponse imposé de la même façon (`schemas.json`). Copies
  des consignes et des schémas de l'app (`backend/prompts/`), gardées en phase par un test de l'app.
- FR-2312 : entrée contrôlée avant tout appel : JSON de contexte de 32 Ko au plus, tâche conforme au schéma
  (`week`, `day`, `replace_meal`, `recipe`, `food_match`), seules les clés que l'app envoie pour cette tâche
  (liste copiée de l'app, `backend/prompts/input_keys.json`), aucun texte de plus de 1 000 caractères, `cravings`
  limité aux valeurs de la liste fermée de l'app (`backend/prompts/cravings.json`, spec 014 FR-1411 : jamais de
  texte libre de l'utilisateur dans le prompt). Refus :
  « requête invalide », appel non compté. Entrées types de l'app (`backend/tests/fixtures/inputs/`) : toutes
  acceptées, vérifié par test. Entrées types maximales (tout champ optionnel rempli) : une clé ajoutée côté app
  fait échouer le test de l'app tant que la liste du serveur n'est pas réécrite. Déploiement : serveur mis à
  jour avant l'app qui envoie la nouvelle clé.
- FR-2313 (2026-12-04) : file d'attente vers OpenAI. Appels simultanés plafonnés (`OPENAI_MAX_CONCURRENT`,
  64) : au-delà, attente de son tour. Limite de débit d'OpenAI atteinte (429) : nouvel essai après le délai
  indiqué (`retry-after-ms`, `retry-after`, sinon remise à zéro de la limite épuisée, sinon 0,5 s doublé
  jusqu'à 8 s), place libérée pendant l'attente. Attente cumulée au plus `OPENAI_RATE_LIMIT_WAIT_SECONDS`
  (20 s, sous le délai de 90 s des apps) ; au-delà, ou crédit épuisé (`insufficient_quota`) :
  `upstream_error`, appel rendu au ticket. Apps inchangées.
- FR-2310 : quota `recipe` par défaut relevé à 120 (3 semaines × 35 recettes, plus les recettes ouvertes à
  la main) ; valeurs toujours à arrêter (spec 017, « À décider »).

## Critères de succès
- SC-2301 : aucune requête vers OpenAI sans ticket valide d'une installation abonnée.
- SC-2302 : 40 appels simultanés sur un ticket à 24 appels : exactement 24 transmis.
- SC-2303 : premier fragment du flux reçu par l'app au plus 100 ms après sa réception par le serveur.
- SC-2304 : tests sans appel facturé : OpenAI simulé.

## Décisions (2026-11-27, validées)
- Appel en échec chez OpenAI : non compté dans le ticket ; l'action reste comptée dans le quota du jour.
- Modèle fixé par le serveur ; choix du modèle retiré de l'app (spec 021 FR-2115 remplacée).
- Détournement d'un ticket par une app modifiée : consignes côté serveur et entrée contrôlée (FR-2311,
  FR-2312), sans appel supplémentaire.

## Hypothèses et risques
- Résidu : une question glissée dans la valeur d'une clé admise (texte court), réponse contrainte au schéma de repas. Valeur
  quasi nulle pour un abus ; App Attest (lot suivant) fermera l'accès aux apps modifiées.
- Motif de refus de l'IA recopié dans l'entrée (spec 008) : plus de 1 000 caractères = requête refusée. L'app
  devra le tronquer en passant par le serveur.
- Schéma de sortie : celui du serveur depuis le 2026-12-30 (FR-2311), celui de la requête est ignoré.
- Une installation ouvre au plus 32 appels simultanés ; une place d'OpenAI est rendue au plus tard après
  `OPENAI_TIMEOUT_SECONDS`, même si le client ne lit plus.
- Flux coupé par le client (2026-12-30) : coût estimé sur le texte reçu plus une réflexion entière du modèle,
  jamais plus que la sortie admise ; l'habillage des événements ne compte pas.

## À surveiller
- Capacité (2026-12-04) : compte OpenAI à 2 000 000 TPM et 5 000 RPM sur `gpt-6-luna`. OpenAI compte
  `max_output_tokens` (16 000) dans la limite par minute : environ 20 000 tokens par appel, soit environ 100
  appels par minute, quelques milliers d'utilisateurs actifs (estimation, pas de mesure). Serveur seul : 1 000
  appels IA simultanés tenus en local avec moins de 0,5 s ajoutée, 4 500 requêtes/s.
- Quand les limites du compte augmentent ou que les utilisateurs se multiplient : relever
  `OPENAI_MAX_CONCURRENT` (≈ appels par minute × durée moyenne d'un appel en minutes, avec marge) et
  `DATABASE_MAX_CONNECTIONS` ; suivre dans les traces « limite de débit OpenAI » (nouveaux essais, attentes
  trop longues) et « file d'attente OpenAI » ; mesurer les vrais tokens par appel et baisser
  `OPENAI_MAX_OUTPUT_TOKENS` à la taille réelle des réponses (capacité presque doublée).
- File d'attente en mémoire : un seul serveur. Plusieurs instances : plafond à partager (Postgres ou Valkey).

## Hors champ
- Branchement de l'app iOS (lot suivant, avec bascule clé locale / serveur pour le dev).
- Vérification réelle des achats, App Attest.
