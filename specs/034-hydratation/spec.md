# Spec 034 : hydratation (objectif d'eau, rappels pour boire, eau d'Apple Santé et Health Connect)

Statut : implémentée (2026-12-21, branche feat/hydratation-impl). Suite des specs 017 (FR-1709, Apple Santé), 030 (Android ; Health Connect laissé
ouvert), 001 (notifications, journal).

## Problème
L'utilisateur boit très peu et oublie. Gourdes connectées (HidrateSpark et autres) : écrivent l'eau bue dans
Apple Santé ou Health Connect. Beaucoup d'utilisateurs n'en ont pas, l'utilisateur lui-même non plus : la
saisie dans l'app reste le chemin principal, Santé une source en plus.

Intégration Santé actuelle (constat 2026-12-21) : iOS lit poids et dépense active, écrit kcal et 3 macros ; ni
eau ni séances. Android : aucune intégration Health Connect.

## Décisions de l'utilisateur (2026-12-21)
1. Module activable, désactivé par défaut.
2. iOS et Android, avec Health Connect sur Android (eau seulement pour cette spec).
3. Rappels : deux modes au choix, « intelligent » (seulement en retard sur le plan du jour) et « intervalle
   fixe » (toutes les X heures dans la plage éveillée, quoi qu'on ait bu). Utile sans gourde connectée.
4. Objectif du jour : automatique selon poids et activité, modifiable à la main.

## Exigences
- FR-3401 Réglage « Hydratation », désactivé par défaut. Activation : choix du mode de rappel, plage éveillée,
  taille du verre ou de la gourde. Désactivation : rappels d'hydratation retirés, saisies gardées.
- FR-3402 Objectif d'eau bue (boissons, hors eau des aliments), en ml, arrondi à 50 ml :
  base selon le poids le plus récent (ml/kg, valeur sourcée), bonus d'activité (jour d'entraînement prévu ou
  dépense active Santé au-dessus de la moyenne), plancher et plafond. Valeurs exactes posées dans le core
  avec une source vérifiée (EFSA 2010 sur les apports en eau ou équivalent, DOI vérifié), carte Sources mise à
  jour. Objectif manuel : remplace le calcul tant qu'il est posé, retour à l'automatique possible.
- FR-3403 Saisie : carte du jour (progression, bouton « + 1 verre », autre quantité, annuler la dernière
  saisie). Historique par jour visible au journal (7 derniers jours au moins).
- FR-3404 Plan du jour : quantité attendue à chaque heure de la plage éveillée, répartie régulièrement, rien
  dans la dernière heure avant la fin de plage. Pur, dans le core, identique iOS et Android
  (shared/fixtures/hydration_cases.json).
- FR-3405 Mode intelligent : rappel quand le bu est en retard d'au moins un verre sur le plan ; recalculé à chaque
  saisie, à l'ouverture de l'app, après action de notification, et à la synchro Santé. Pas de rappel une fois
  l'objectif atteint, ni dans les 20 min autour d'un rappel de repas.
- FR-3406 Mode intervalle fixe : rappel toutes les X heures (défaut 2 h) dans la plage éveillée.
- FR-3407 Notification : actions « J'ai bu » (ajoute un verre, sans ouvrir l'app) et « Plus tard » (30 min).
  Budget iOS de 64 notifications en attente partagé avec les rappels existants : les repas passent d'abord.
- FR-3408 Santé (iOS) et Health Connect (Android), seulement si l'utilisateur l'active (réglage Santé
  existant sur iOS ; nouveau réglage Health Connect sur Android) : eau des autres sources lue et comptée ;
  saisies de l'app écrites avec identifiant de synchro ; la source de l'app exclue à la lecture (jamais comptée
  deux fois). Autorisation eau demandée à l'activation de l'hydratation si Santé est déjà actif.
- FR-3409 Limite assumée : sans livraison en arrière-plan, l'eau d'une gourde arrivée pendant que l'app est
  fermée n'annule pas un rappel déjà posé. Livraison en arrière-plan HealthKit si l'entitlement passe avec la
  signature actuelle, sinon limite écrite ici.
- FR-3410 Textes en 5 langues ; page de confidentialité (eau lue et écrite) ; textes d'usage Santé dans
  ios/project.yml ; déclaration Health Connect (permissions, écran de justification) côté Android.

## Hors périmètre
- Montre (saisie depuis la Watch, complication) : plus tard.
- Autres données Health Connect (poids, dépense active) : plus tard, spec 030.
- Pas de serveur ni d'IA.

## Notes d'implémentation (2026-12-21)
- Source FR-3402 : EFSA NDA Panel, *Scientific Opinion on Dietary Reference Values for water*, EFSA Journal
  2010;8(3):1459, https://doi.org/10.2903/j.efsa.2010.1459 (DOI vérifié, doi.org et Crossref). Retenu : 30 ml/kg
  et par jour d'eau totale (NNR 2004 cité p. 26 ; AFSSA 25-35 ml/kg), dont 80 % en boissons (§ 6.1, 6.6), soit
  24 ml/kg à boire. Plancher 1,6 L (boissons des apports adéquats femmes, § 6.6). Code : `Hydration.swift` et
  `Hydration.kt` du core, carte Sources des deux apps.
- Écart FR-3402 : plafond 3,2 L = choix de l'app (forts buveurs hommes, § 6.6 ; l'EFSA ne pose pas de limite
  haute, § 6.10). Plancher 1,6 L pour tous, sans distinction de sexe.
- Écart FR-3402 : bonus d'activité = choix de l'app, max(1 L par heure de sport, 1 ml par kcal active au-dessus
  de la moyenne). Le profil n'a pas de jours d'entraînement : séances × durée / 7 chaque jour. Dépense active :
  iOS seulement (Santé) ; Android sans dépense active (Health Connect limité à l'eau).
- Écart FR-3403 : jours passés du journal affichés avec l'objectif actuel (objectif du jour non archivé).
- Écart FR-3405 : mode intelligent, rappel posé à l'heure où le plan dépasse le bu d'un verre, au plus tôt
  15 min après l'ouverture ; deux rappels d'eau jamais à moins de 15 min ; rappel à moins de 20 min d'un rappel
  de repas repoussé à repas + 20 min.
- Écart FR-3407 : rappels d'eau posés pour aujourd'hui et demain seulement, dans la place laissée par les autres
  rappels (60 au plus, repas d'abord). Même règle sur Android (pas de limite système, même planificateur).
  Conséquence iOS : app jamais ouverte, plus de rappel d'eau après demain. Android : rappels replanifiés à chaque
  rappel d'eau affiché, l'horizon avance tout seul.
- FR-3408 iOS : eau des autres sources lue en mémoire sur 7 jours (pas copiée dans SwiftData) ; source de l'app
  exclue par bundle et par identifiant de synchro `shreddish-water-<uuid>`. Android : interrupteur Health
  Connect à part dans les réglages de l'hydratation, désactivé par défaut ; exclusion par `dataOrigin` et
  `clientRecordId` ; testé sur émulateur API 35 avec une app tierce (400 ml comptés une fois).
- FR-3409 : pas de livraison en arrière-plan HealthKit (entitlement `com.apple.developer.healthkit.background-
  delivery` non ajouté, provisioning non vérifiable ici). Limite assumée : une gourde qui synchronise app
  fermée n'annule pas un rappel déjà posé ; recalcul à l'ouverture. Même limite sur Android (pas de lecture
  Health Connect en arrière-plan).
- FR-3410 : page de confidentialité du site en français seulement (comme le reste de la page).
