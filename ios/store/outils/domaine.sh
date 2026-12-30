#!/bin/zsh
# Remplace l'adresse du site dans tous les textes de la fiche. Usage : ios/store/outils/domaine.sh nouveau-domaine.fr
set -euo pipefail
NEW=${1:?nouveau domaine, sans https://}
cd ${0:a:h:h}
grep -rl "shreddish.julien-server.top" textes LISEZ-MOI.md | while read -r file; do sed -i '' "s#shreddish\.julien-server\.top#$NEW#g" "$file"; echo "$file"; done
