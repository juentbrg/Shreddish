# Spec 037 : liste de courses partagée par lien

Statut : implémentée (2026-12-30, branche feat/sortie-ios), page à déployer avec `main`. Fin de FR-1706 (spec 017). iOS ;
Android plus tard, même format.

## Principe
La liste voyage dans le lien lui-même, après le `#` : cette partie n'est jamais envoyée au serveur par le navigateur. Le
serveur sert une page vide, le navigateur du destinataire la remplit. Rien de stocké à distance : constitution III
respectée, ni purge, ni quota, ni compte.

## Exigences
- FR-3701 « Partager la liste » propose un lien, en plus du texte et de Rappels. Sans serveur configuré au build : absent.
- FR-3702 Page `/liste` : articles encore à acheter par rayon, à cocher ; sans l'app, sur tout téléphone ou ordinateur.
  Coches gardées dans ce navigateur seulement (cinq dernières listes), jamais renvoyées.
- FR-3703 Instantané : la liste modifiée ensuite dans l'app demande un nouveau lien. Dit dans la feuille de partage.
- FR-3704 Contenu : période, rayons, noms et quantités. Ni prix, ni repas, ni profil, ni identifiant.
- FR-3705 Format : `#` + base64url sans remplissage du JSON `{"v":1,"l":langue,"t":titre,"r":[[rayon,[lignes]]]}`
  compressé en DEFLATE brut ; mesuré : 25 articles ≈ 600 caractères, 130 ≈ 1 750. Version inconnue ou lien coupé : message clair, jamais de page cassée.
- FR-3706 Sécurité : texte seulement (`textContent`), aucun lien rendu cliquable, 64 Ko décompressés et 400 lignes au
  plus, provenance dite sur la page ; `noindex`, hors du plan du site ; CSP du site inchangée.
- FR-3707 Page dans la langue de la liste (cinq langues).

## Hors périmètre
- Liste commune modifiée à plusieurs en direct : demanderait un stockage à distance, donc un amendement.
