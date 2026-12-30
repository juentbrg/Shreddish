# Spec 039 : synchronisation iCloud

Statut : code fait (2026-12-30, branche feat/sortie-ios), coupée par défaut. Reste : conteneur à créer, essai avec deux vrais
appareils, schéma à publier en production. Remplace FR-1701 (spec 017), qui prévoyait aussi journal et pesées.

## Demande
« Synchro iCloud sans aucune donnée de santé. » Règle d'Apple aussi : aucune donnée de santé personnelle dans iCloud
(App Review 5.1.3).

## Ce qui voyage
- Semaines en cours et à venir, 7 jours après leur fin : repas, ingrédients, recettes, prix, batch cooking, ingrédients à
  écouler, achats malins ; courses cochées, courses validées, ticket payé.
- Recettes enregistrées. Stock tenu à la main.
- Budget et tolérance, aliments aimés et exclus, équipement, temps de préparation, batch cooking, disponibilité des ingrédients.

## Ce qui reste sur l'appareil
Profil, cibles, pesées, mensurations, photos, eau, Apple Santé, repas mangés ou sautés, écarts, aliments du journal rapide,
allergies, régimes, compléments, jeûne, entraînement, nombre et heures des repas, foyer. Valeurs nutritionnelles d'un plat :
celles de la recette pour une portion, envoyées ; cibles de la personne, jamais. Les menus partent entiers : heures des repas,
compléments cuisinés (whey dans un porridge), calories des plats, dont le total du jour suit la cible. Dit sur la page iCloud et
dans la politique de confidentialité.

## Exigences
- FR-3901 Liste fermée, champ par champ (`CloudMirror`). Test des clés sortantes : un champ ajouté le fait échouer. Second test :
  valeurs repérables dans chaque donnée de santé, aucune dans ce qui part.
- FR-3902 Coupée par défaut, activée appareil par appareil. Avant d'activer : allergies de l'appareil relues, car elles ne
  voyagent pas et un menu créé ailleurs ne les connaît pas. Rappel sur les pages Santé et Foyer. Repas reçu qui contient une
  allergie notée ici : avertissement habituel.
- FR-3903 Base privée de l'utilisateur, contenu dans `encryptedValues`. Aucun serveur de Shreddish.
- FR-3904 Fusion champ par champ (un jour, une coche, un réglage) : deux appareils qui changent des champs différents gardent
  les deux. Même champ : le dernier envoyé gagne. Premier échange : iCloud gagne, le reste de l'appareil est ajouté ; dit sur la page avant d'activer.
  Valeur d'origine jamais envoyée et listes d'aliments par élément : un appareil neuf activé le premier n'efface rien.
- FR-3905 Un repas mangé ou sauté ici n'est jamais modifié ni supprimé par un autre appareil. Semaine supprimée ailleurs : passée en
  historique si elle porte un journal.
- FR-3906 Deux semaines sur les mêmes jours : la plus récente garde ces jours, partout.
- FR-3907 Un appareil ne renvoie que ce qu'il a changé lui-même : entretien au lancement et repas gardés ne tournent pas en boucle.
- FR-3908 Panne, compte absent, espace plein : message sur la page iCloud, app inchangée. Rien n'est écrit pendant une génération.
- FR-3909 « Effacer d'iCloud » et « Supprimer toutes mes données » suppriment la zone ; hors réseau, au lancement suivant, sur le
  même compte seulement. Les autres appareils gardent leurs données et arrêtent leur synchronisation.
- FR-3910 Compte iCloud changé ou déconnecté : synchronisation arrêtée, mémoire effacée, données gardées.
- FR-3911 Document d'une version plus récente de l'app : ni lu, ni remplacé, ni supprimé.

## Choix
- `CKSyncEngine` et documents à part, plutôt que SwiftData relié à CloudKit : la base mêle santé et menus, il aurait fallu la
  couper en deux, retirer les clés uniques et migrer des données réelles.
- Mémoire de synchronisation dans un fichier à part, liée au fichier de la base (numéro, date de création) : base réinitialisée ou
  remplacée par une copie, la mémoire repart de zéro et rien n'est supprimé d'iCloud.
- Avant de supprimer un repas reçu comme supprimé, tout est chargé : SwiftData arrête l'app si une fiche ouverte lit une valeur
  jamais chargée.

## Limites
- Foyer non synchronisé : quantités des courses propres à chaque appareil tant qu'il n'est pas ressaisi.
- Semaine reçue : cibles de cet appareil.

## Activation
1. Premier build signé avec le droit iCloud : crée `iCloud.app.shreddish`, définitif (un conteneur ne se supprime pas).
2. Deux appareils du même compte : semaine, coches, suppression, mode avion, effacement.
3. CloudKit Console : schéma (`Document` : `payload` chiffré, `format`) publié en production avant TestFlight. Ensuite, ajouts
   seulement.
