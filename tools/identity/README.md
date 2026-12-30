# Identité « radis » (spec 040)

Icônes (iPhone, iPhone sombre et teintée, Apple Watch), écran de lancement, nom dessiné et icônes du site, depuis les tracés de
`ios/Shared/RadishArt.swift`. À rejouer après toute retouche du dessin, depuis la racine du dépôt :

```sh
swiftc -O ios/Shared/RadishArt.swift tools/identity/main.swift -o /tmp/identity && /tmp/identity .
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --allow-file-access-from-files \
  --window-size=1200,630 --screenshot=backend/static/og.png "file://$PWD/tools/identity/og.html"
```

Fichiers du site changés : augmenter `ASSETS` dans `backend/src/site.rs`.
