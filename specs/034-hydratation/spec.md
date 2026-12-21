# Spec 034 : hydratation (objectif d'eau, rappels pour boire, eau d'Apple Santé et Health Connect)

Statut : en cours (2026-12-21). Suite des specs 017 (FR-1709, Apple Santé), 030 (Android ; Health Connect laissé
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
