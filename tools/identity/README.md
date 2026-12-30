# Identité « radis » (spec 040)

Icônes (iPhone, iPhone sombre et teintée, Apple Watch, Android, notifications Android, Google Play), écran de lancement, nom dessiné et icônes du site, depuis les tracés de
`ios/Shared/RadishArt.swift`. À rejouer après toute retouche du dessin, depuis la racine du dépôt :

```sh
swiftc -O ios/Shared/RadishArt.swift tools/identity/main.swift -o /tmp/identity && /tmp/identity .
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --allow-file-access-from-files \
  --window-size=1200,630 --screenshot=backend/static/og.png "file://$PWD/tools/identity/og.html"
```

Fichiers du site changés : augmenter `ASSETS` dans `backend/src/site.rs`.

## Écrans de l'app sur le site

Captures réelles (`backend/static/ecran-*.webp`, 600 px de large, claires et `-nuit`), prises sur le simulateur iPhone 17 avec la
version de développement et des données inventées :

- `repas` : `-uitest -uitest-demo -uitest-budget 95 -uitest-tab repas -uitest-eat 1`
- `courses` : `-uitest -uitest-demo -uitest-budget 95 -uitest-tab courses`
- `menu` : `-uitest -uitest-demo -uitest-show page-generation:30,page-generation`, après 8 secondes
- `cible` : `-uitest -uitest-demo -uitest-show page-cible:30,page-cible`

Heure et batterie : `xcrun simctl status_bar "iPhone 17" override --time 9:41 --batteryState discharging --batteryLevel 100`.
Les chiffres du texte de l'accueil (2 159 kcal, 85,96 €) reprennent ceux des captures ; augmenter `ASSETS` dans `src/site.rs`.
