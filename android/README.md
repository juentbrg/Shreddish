# Shreddish Android

Portage natif (Kotlin, Jetpack Compose, Room) de l'app iOS (`../ios`), spec 030.

- `core/` : règles métier en Kotlin pur, testées sur les mêmes cas que Swift (`../shared/fixtures`, `../shared/golden`).
- `app/` : interface. Textes générés depuis `ios/App/Resources/Localizable.xcstrings` (5 langues), polices de l'app iOS.

Compiler et tester (JDK 17 à 24 ; Gradle 8.14 ne tourne pas sur le JDK 26) :

```sh
export JAVA_HOME=<JDK 17 à 24, ex. Corretto 23>
./gradlew :core:test :app:assembleDebug
```

`local.properties` (jamais commité) : `sdk.dir`, `backend.url` (serveur, obligatoire en release), et en développement
`openai.apiKey` (debug seulement, jamais avec `backend.url`).

## Environnements

| | dev | prod |
|---|---|---|
| Builds | `debug`, `perf` | `release` |
| Serveur | `backend.url.dev`, sinon `backend.url` | `backend.url` seulement |
| HTTPS | exigé pour `perf` | exigé |
| Codes d'invitation (`BuildConfig.INVITES`) | oui | retirés de l'APK par R8 |

`backend.url.dev` est facultatif (`local.properties` ou `-Pbackend.url.dev=…`). Une installation est propre à un
serveur : changer `backend.url.dev` pour un téléphone déjà activé lui fait perdre son invitation. Contrôle d'une
release : ni `v1/invites/redeem` ni `inviteCodeField` dans ses fichiers `classes*.dex`.

## Publication (Google Play)

Clé d'envoi, créée une fois, gardée hors du dépôt (perdue : réinitialisation à demander à Google) :

```sh
keytool -genkeypair -v -keystore ~/shreddish-upload.jks -alias upload -keyalg RSA -keysize 4096 -validity 10000
```

Dans `local.properties` (ou variables `SHREDDISH_UPLOAD_STORE_FILE`, `SHREDDISH_UPLOAD_STORE_PASSWORD`,
`SHREDDISH_UPLOAD_KEY_ALIAS`, `SHREDDISH_UPLOAD_KEY_PASSWORD`) :

```properties
release.storeFile=/Users/<moi>/shreddish-upload.jks
release.storePassword=…
release.keyAlias=upload
release.keyPassword=…
```

Puis `./gradlew :app:bundleRelease` → `app/build/outputs/bundle/release/app-release.aab`. Sans clé : bundle non
signé. Sans `backend.url` : release refusée (l'app partirait sans IA).
