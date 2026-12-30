# Spec 036 : widgets iPhone et complication Apple Watch

Statut : implémentée (2026-12-30, branche feat/sortie-ios), à vérifier sur appareil. Reprend FR-1710 et la fin de FR-1711 (spec 017), prévus en
S-25 (spec 032). iOS et watchOS seulement ; Android plus tard.

## Décision de l'utilisateur (2026-12-30)
Widgets et Apple Watch à livrer avant la sortie iOS.

## Exigences
- FR-3601 Widget « Ma journée » (écran d'accueil, petit et moyen) : assiette du jour, reste à manger en kcal et en
  protéines, prochain repas (heure, nom) sur le format moyen.
- FR-3602 Widget « Prochain repas » (écran d'accueil petit ; écran verrouillé rectangulaire, rond et en ligne).
- FR-3603 Widget « Reste du jour » (écran verrouillé, rond et rectangulaire) : kcal restantes en jauge, protéines.
- FR-3604 Complications Apple Watch : « Prochain repas » et « Reste du jour » (ronde, coin, rectangulaire, en ligne).
- FR-3605 Mêmes règles que l'app : prochain repas = premier repas pas encore coché ; dans la cible à 50 kcal près
  (`Totals.dayToleranceKcal`) ; au-dessus : dépassement affiché, jamais un reste négatif.
- FR-3606 Minuit : le widget passe seul au jour suivant, sans ouvrir l'app (sept jours d'avance). Au-delà :
  « Ouvre Shreddish ». Jour sans planning : dit tel quel.
- FR-3607 Mise à jour dès que l'app est quittée et après une action de notification ou de la montre ; données
  inchangées : aucune demande de rafraîchissement (budget du système).
- FR-3608 Toucher : fiche du prochain repas, sinon le jour en cours.
- FR-3609 Montre sans iPhone à proximité : le jour suivant est déjà connu (même avance de sept jours).
- FR-3610 Données : copie minimale dans le conteneur partagé de l'app (`group.app.shreddish`), sur l'appareil seulement,
  effacée par « Supprimer toutes mes données ». Ni poids, ni profil dans la copie lue par les widgets de l'iPhone.
- FR-3611 Cinq langues, tailles de texte, VoiceOver, modes clair, sombre et teinté.

## Hors périmètre
- Cocher un repas depuis le widget, Live Activity, StandBy dédié, eau sur la montre (spec 034).

## Notes d'implémentation (2026-12-30)
- `WatchBridge.days` : aujourd'hui et sept jours d'avance ; même envoi pour la montre et, sans le poids, pour les widgets
  (`GlanceStore`, un fichier du conteneur partagé). Jour sans planning : cibles du profil, comme dans l'app.
- Règles dans `ios/Shared/DayGlance.swift`, testées par `DayGlanceTests` ; un affichage par minuit, aucun calcul de
  nutrition dans les extensions. ShreddishCore n'y est pas embarqué (tables Ciqual et prix inutiles).
- Montre : envoi prioritaire si une complication est sur le cadran (50 par jour au plus, seulement si le contenu change),
  réveils en arrière-plan tenus ouverts jusqu'à la réception. Envoi plus ancien ignoré : un repas coché hors ligne sur la
  montre n'est plus effacé à la relance.
- Vérifié sur simulateur : pose depuis la galerie, coche dans l'app → widget à jour, toucher → fiche du repas, clair,
  sombre, teinté ; app Watch relancée hors ligne. À vérifier sur appareil : écran verrouillé, complications sur un vrai
  cadran, réveil de la montre en arrière-plan.
