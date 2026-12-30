#!/bin/zsh
# Captures brutes de l'app pour la fiche App Store : données inventées (`-uitest-demo`), semaine calée sur la cible.
# Usage : ios/store/outils/captures.sh <dossier de sortie> [iphone|ipad|montre|abonnement] (tout par défaut) ; version de développement construite et installée ici, sans clé ni serveur.
set -euo pipefail
OUT=${1:?dossier de sortie}; ONLY=${2:-tout}; mkdir -p "$OUT"; OUT=${OUT:a}
ROOT=${0:a:h:h:h}; BUILD=$(mktemp -d); trap 'rm -rf "$BUILD"' EXIT
IPHONE="iPhone 17"; IPAD="iPad Pro 13-inch (M5)"; WATCH="Apple Watch Series 12 (46mm)"; LARGE="iPhone 18 Pro Max"
FR=(-AppleLanguages "(fr)" -AppleLocale fr_FR)
XCODE=(xcodebuild -project "$ROOT/Shreddish.xcodeproj" -scheme Shreddish -derivedDataPath "$BUILD")
$XCODE -destination "platform=iOS Simulator,name=$IPHONE" -quiet build-for-testing CODE_SIGNING_ALLOWED=NO OPENAI_API_KEY= SHREDDISH_BACKEND_URL=https://localhost:9 >/dev/null

phone() { # simulateur préfixe
  local device=$1 prefix=$2
  xcrun simctl boot "$device" 2>/dev/null || true; xcrun simctl bootstatus "$device" >/dev/null
  xcrun simctl install "$device" "$BUILD/Build/Products/Debug-iphonesimulator/Shreddish.app"
  xcrun simctl status_bar "$device" override --time 9:41 --batteryState discharging --batteryLevel 100 --wifiBars 3 --cellularBars 4 --cellularMode active
  xcrun simctl ui "$device" appearance light
  shot() { # nom attente arguments…
    xcrun simctl launch --terminate-running-process "$device" app.shreddish -uitest -uitest-demo -uitest-cale -uitest-budget 105 $FR "${@:3}" >/dev/null
    sleep $2; xcrun simctl io "$device" screenshot "$OUT/$prefix-$1.png" >/dev/null 2>&1
  }
  page() { shot $1 $2 -uitest-show "page-$1:60,page-$1" "${@:3}"; }
  shot repas 12 -uitest-tab repas -uitest-eat 1
  shot courses 9 -uitest-tab courses -uitest-coches 3
  shot suivi 9 -uitest-tab suivi
  shot recettes 9 -uitest-tab recettes
  # Semaine composée jusqu'au bout : « Ta semaine est prête ».
  page generation 17
  page cuisine 8
  page fiche 8
  page cible 8
  page gouts 8 -uitest-foyer
  page foyer 8 -uitest-foyer
  xcrun simctl terminate "$device" app.shreddish
}

watch() {
  xcrun simctl boot "$WATCH" 2>/dev/null || true; xcrun simctl bootstatus "$WATCH" >/dev/null
  xcrun simctl install "$WATCH" "$BUILD/Build/Products/Debug-watchsimulator/ShreddishWatch.app"
  local name
  for name in jour repas pesee; do
    xcrun simctl launch --terminate-running-process "$WATCH" app.shreddish.watchkitapp -demo "-demo-$name" $FR >/dev/null
    sleep 7; xcrun simctl io "$WATCH" screenshot "$OUT/montre-$name.png" >/dev/null 2>&1
  done
}

# Écran d'abonnement, une image par formule : demandé par Apple pour la vérification, jamais montré aux clients.
# Le test d'achat pose la boutique simulée (Shreddish.storekit) sur le simulateur ; son résultat ne compte pas ici.
subscription() {
  $XCODE -destination "platform=iOS Simulator,name=$LARGE" -only-testing:AppTests/StoreKitSubscriptionTests \
    -parallel-testing-enabled NO test-without-building >/dev/null 2>&1 || true
  xcrun simctl boot "$LARGE" 2>/dev/null || true; xcrun simctl bootstatus "$LARGE" >/dev/null
  xcrun simctl install "$LARGE" "$BUILD/Build/Products/Debug-iphonesimulator/Shreddish.app"
  xcrun simctl status_bar "$LARGE" override --time 9:41 --batteryState discharging --batteryLevel 100 --wifiBars 3 --cellularBars 4 --cellularMode active
  local plan
  for plan in annuel mensuel; do
    xcrun simctl launch --terminate-running-process "$LARGE" app.shreddish -uitest -uitest-demo $FR \
      -uitest-show sheet-offre:60,sheet-offre "-uitest-$plan" >/dev/null
    sleep 12; xcrun simctl io "$LARGE" screenshot "$OUT/abonnement-$plan.png" >/dev/null 2>&1
  done
}

case $ONLY in
  iphone) phone "$IPHONE" iphone ;;
  ipad) phone "$IPAD" ipad ;;
  montre) watch ;;
  abonnement) subscription ;;
  *) phone "$IPHONE" iphone & phone "$IPAD" ipad & watch & wait; subscription ;;
esac
ls "$OUT"
