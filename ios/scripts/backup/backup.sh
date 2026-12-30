#!/bin/zsh
# Sauvegarde les données de Shreddish (base SwiftData, réglages et stock manuel) depuis l'iPhone, hors du dépôt.
# Usage : ios/scripts/backup/backup.sh   → ~/Documents/Workspace/poc/perso/Shreddish-backups/<date>
set -euo pipefail
DEVICE=${DEVICE:-00008030-001A5D423C31802E}
DEST=${1:-$HOME/Documents/Workspace/poc/perso/Shreddish-backups/$(date +%Y-%m-%d_%H%M%S)}
mkdir -p "$DEST"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier app.shreddish --source "Library/Application Support" --destination "$DEST"
# Réglages, stock manuel et choix d'achats : dans les préférences, pas dans la base.
mkdir -p "$DEST/Preferences"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier app.shreddish --source "Library/Preferences/app.shreddish.plist" --destination "$DEST/Preferences/app.shreddish.plist"
ls -la "$DEST"
echo "Sauvegarde : $DEST"
