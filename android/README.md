# Shreddish Android

Portage natif (Kotlin, Jetpack Compose, Room) de l'app iOS (`../ios`), spec 030.

- `core/` : règles métier en Kotlin pur, testées sur les mêmes cas que Swift (`../shared/fixtures`, `../shared/golden`).
- `app/` : interface. Textes générés depuis `ios/App/Resources/Localizable.xcstrings` (5 langues), polices de l'app iOS.

Compiler et tester (JDK 17 à 23 ; Gradle 8.11 ne tourne pas sur le JDK 26) :

```sh
export JAVA_HOME=<JDK 21>
./gradlew :core:test :app:assembleDebug
```

`local.properties` (jamais commité) : `sdk.dir`, et en développement `openai.apiKey`.
