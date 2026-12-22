import groovy.json.JsonSlurper
import java.security.MessageDigest
import java.text.Normalizer
import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.ksp)
}

val repo = rootDir.parentFile
val localProps = Properties().apply {
    rootDir.resolve("local.properties").takeIf { it.exists() }?.inputStream()?.use(::load)
}

/**
 * Serveur Shreddish (spec 031, FR-3109) : `-Pbackend.url=…` ou `backend.url` dans local.properties ; vide par défaut.
 * Renseigné : mode serveur, aucune clé OpenAI dans l'APK. Prod (release) : `backend.url` seulement. Dev (debug, perf) :
 * `backend.url.dev` s'il est renseigné, sinon `backend.url`.
 */
fun serverURL(property: String): String = ((findProperty(property) as String?) ?: localProps.getProperty(property) ?: "").trim()
val backendURL: String = serverURL("backend.url")
val devBackendURL: String = serverURL("backend.url.dev").ifEmpty { backendURL }

/** Clé donnée explicitement (`-Popenai.apiKey` ou local.properties) : jamais avec un serveur. */
val explicitOpenAIKey: String? = ((findProperty("openai.apiKey") as String?) ?: localProps.getProperty("openai.apiKey"))?.trim()?.takeIf { it.isNotEmpty() }
if (devBackendURL.isNotEmpty() && explicitOpenAIKey != null) {
    throw GradleException("backend.url (ou backend.url.dev) et openai.apiKey renseignés ensemble : jamais de clé OpenAI dans un build serveur (spec 031).")
}

/**
 * Clé OpenAI de développement : local.properties, sinon celle de l'app iOS (Config/Secrets.xcconfig, non commitée).
 * Build serveur : aucune, la clé iOS n'est pas lue.
 */
val openAIKey: String = if (devBackendURL.isNotEmpty()) "" else explicitOpenAIKey
    ?: repo.resolve("ios/Config/Secrets.xcconfig").takeIf { it.exists() }?.readLines()
        ?.firstNotNullOfOrNull { Regex("""^\s*OPENAI_API_KEY\s*=\s*(\S+)\s*$""").find(it)?.groupValues?.get(1) }
    ?: ""

/**
 * Clé d'envoi Google Play (jamais commitée) : `release.storeFile`, `release.storePassword`, `release.keyAlias`,
 * `release.keyPassword` dans local.properties, sinon `SHREDDISH_UPLOAD_STORE_FILE`, `…_STORE_PASSWORD`, `…_KEY_ALIAS`,
 * `…_KEY_PASSWORD`. Absente : release non signée (à signer avant l'envoi).
 */
fun uploadKey(property: String, env: String): String? =
    (localProps.getProperty("release.$property") ?: System.getenv("SHREDDISH_UPLOAD_$env"))?.trim()?.takeIf { it.isNotEmpty() }
val uploadStoreFile = uploadKey("storeFile", "STORE_FILE")
val uploadStorePassword = uploadKey("storePassword", "STORE_PASSWORD")
val uploadKeyAlias = uploadKey("keyAlias", "KEY_ALIAS")
val uploadKeyPassword = uploadKey("keyPassword", "KEY_PASSWORD")
val hasUploadKey = listOf(uploadStoreFile, uploadStorePassword, uploadKeyAlias, uploadKeyPassword).all { it != null }

android {
    namespace = "app.shreddish"
    compileSdk = 36

    defaultConfig {
        applicationId = "app.shreddish"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "1.0.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        if (hasUploadKey) create("release") {
            storeFile = rootDir.resolve(uploadStoreFile!!)
            storePassword = uploadStorePassword
            keyAlias = uploadKeyAlias
            keyPassword = uploadKeyPassword
        }
    }

    // Deux environnements (2026-12-22) : dev = debug et perf, prod = release. `INVITES` : codes d'invitation, dev
    // seulement ; constante lue sur place, R8 retire l'écran et ses appels de la release.
    buildTypes {
        // Clé OpenAI de développement (spec 009) en debug seulement, jusqu'au serveur : jamais dans un APK publié.
        debug {
            buildConfigField("String", "BACKEND_URL", "\"$devBackendURL\"")
            buildConfigField("boolean", "INVITES", "true")
            buildConfigField("String", "OPENAI_API_KEY", "\"$openAIKey\"")
            buildConfigField("boolean", "ENFORCE_SUBSCRIPTION", "false")
        }
        release {
            buildConfigField("String", "BACKEND_URL", "\"$backendURL\"")
            buildConfigField("boolean", "INVITES", "false")
            buildConfigField("String", "OPENAI_API_KEY", "\"\"")
            buildConfigField("boolean", "ENFORCE_SUBSCRIPTION", "true")
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (hasUploadKey) signingConfig = signingConfigs.getByName("release")
        }
        // Build de test à la vitesse de l'app publiée (R8, non débogable, profils de compilation appliqués) : clé de
        // développement, abonnement non exigé, signée avec la clé debug (s'installe par-dessus la debug, données gardées).
        create("perf") {
            initWith(getByName("release"))
            buildConfigField("String", "BACKEND_URL", "\"$devBackendURL\"")
            buildConfigField("boolean", "INVITES", "true")
            buildConfigField("String", "OPENAI_API_KEY", "\"$openAIKey\"")
            buildConfigField("boolean", "ENFORCE_SUBSCRIPTION", "false")
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += listOf("release")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    sourceSets["main"].res.srcDir(layout.buildDirectory.dir("generated/strings"))
    sourceSets["main"].res.srcDir(layout.buildDirectory.dir("generated/fonts"))
    // Schémas exportés lus par les tests de migration (SC-3004).
    sourceSets["androidTest"].assets.srcDir("$projectDir/schemas")
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

ksp {
    // Schéma Room exporté à chaque version : migrations testées depuis la première publiée (SC-3004).
    arg("room.schemaLocation", "$projectDir/schemas")
}

/**
 * Textes de l'app iOS (`Localizable.xcstrings`, source en français) convertis en ressources Android, 5 langues :
 * une seule source de traduction. Nom de ressource : texte français normalisé (`ajouter_un_ecart`).
 * Français : valeur `fr` si elle existe (espaces insécables), sinon la clé. Variations plurielles : `<plurals>`.
 */
val iosStrings by tasks.registering {
    // Textes de l'app et de ShreddishCore (erreurs de l'IA, validation…) : l'app l'emporte sur un même texte.
    val sources = listOf(
        repo.resolve("ios/Packages/ShreddishCore/Sources/ShreddishCore/Resources/Localizable.xcstrings"),
        repo.resolve("ios/App/Resources/Localizable.xcstrings"),
    )
    val out = layout.buildDirectory.dir("generated/strings")
    inputs.files(sources)
    outputs.dir(out)
    doLast {
        val strings = LinkedHashMap<String, Map<String, Any>>()
        for (source in sources) {
            @Suppress("UNCHECKED_CAST")
            strings.putAll((JsonSlurper().parse(source) as Map<String, Any>)["strings"] as Map<String, Map<String, Any>>)
        }
        fun base(text: String): String {
            val words = Normalizer.normalize(text.replace("%lld", " ").replace("%@", " ").replace("œ", "oe"), Normalizer.Form.NFD)
                .replace(Regex("\\p{Mn}+"), "").lowercase().replace(Regex("[^a-z0-9]+"), " ").trim()
                .split(" ").filter { it.isNotEmpty() }.take(7).joinToString("_").ifEmpty { "texte" }
            return if (words.first().isDigit()) "t_$words" else words
        }
        // Noms stables : base partagée par plusieurs textes → suffixe tiré du texte lui-même, jamais d'un rang.
        val bases = strings.keys.groupBy(::base)
        fun slug(text: String): String {
            val b = base(text)
            if (bases[b]!!.size == 1) return b
            val digest = MessageDigest.getInstance("SHA-1").digest(text.toByteArray())
            return b + "_" + digest.take(2).joinToString("") { "%02x".format(it) }
        }
        fun android(text: String): Pair<String, Boolean> {
            // %@, %lld, et leurs formes positionnelles des traductions (%1$@, %2$lld).
            val placeholder = Regex("%(\\d+\\$)?(@|lld|ld|d)")
            val count = placeholder.findAll(text).count()
            var i = 0
            var converted = Regex("%(\\d+\\$)?(@|lld|ld|d)|%%").replace(text) { m ->
                if (m.value == "%%") return@replace "%%"
                i++
                val type = if (m.groupValues[2] == "@") "s" else "d"
                val position = m.groupValues[1].ifEmpty { if (count > 1) "$i$" else "" }
                "%$position$type"
            }
            converted = converted.replace("\\", "\\\\").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                .replace("'", "\\'").replace("\"", "\\\"").replace("\n", "\\n")
                // Insécable écrite en échappement : jamais confondue avec une espace ordinaire.
                .replace("\u00A0", "\\u00A0")
            if (converted.startsWith("@") || converted.startsWith("?")) converted = "\\" + converted
            return converted to (count == 0 && text.contains('%'))
        }
        val names = strings.keys.sorted().associateWith(::slug)
        val args = Regex("%(\\d+\\$)?(@|lld|ld|d)")
        @Suppress("UNCHECKED_CAST")
        fun localization(key: String, language: String) =
            (strings[key]?.get("localizations") as? Map<String, Map<String, Any>>)?.get(language)
        @Suppress("UNCHECKED_CAST")
        fun simplePluralForms(key: String, language: String) =
            ((localization(key, language)?.get("variations") as? Map<String, Any>)?.get("plural") as? Map<String, Map<String, Map<String, Any>>>)
                ?.mapValues { it.value["stringUnit"]?.get("value") as String }
        // Substitution unique (pluriel à plusieurs arguments, « %1$@ : %2$#@n@ ») : texte complet de chaque forme, et
        // numéro de l'argument qui accorde (le même dans toutes les langues : Android ne choisit que sur un nombre).
        @Suppress("UNCHECKED_CAST")
        fun substitution(key: String, language: String): Pair<Int, Map<String, String>>? {
            val loc = localization(key, language) ?: return null
            val subs = loc["substitutions"] as? Map<String, Map<String, Any>> ?: return null
            if (subs.size != 1) throw GradleException("Une seule substitution par texte : $key")
            val (name, sub) = subs.entries.first()
            val argNum = (sub["argNum"] as Number).toInt()
            val template = (loc["stringUnit"] as Map<String, Any>)["value"] as String
            val token = Regex("%(\\d+\\$)?#@" + Regex.escape(name) + "@")
            val forms = ((sub["variations"] as Map<String, Any>)["plural"] as Map<String, Map<String, Map<String, Any>>>)
                .mapValues { (_, form) -> template.replace(token, (form["stringUnit"]!!["value"] as String).replace("%arg", "%$argNum\$lld").replace("$", "\\$")) }
            return argNum to forms
        }
        fun pluralForms(key: String, language: String): Map<String, String>? {
            simplePluralForms(key, language)?.let { return it }
            val (argNum, forms) = substitution(key, language) ?: return null
            if (language != "fr" && substitution(key, "fr")?.first != argNum) {
                logger.warn("Pluriel $language ignoré (nombre qui accorde différent du français) : $key")
                return null
            }
            return forms
        }
        // Texte converti et vérifié : formatable sans erreur avec des arguments du bon type.
        fun checked(folder: String, value: String): Pair<String, Boolean> {
            val (text, literal) = android(value)
            if (!literal) {
                // Arguments positionnels : un exemple par position (forme « one » sans le nombre : position sautée).
                val specs = Regex("%(\\d+\\$)?([sd])").findAll(text).toList()
                val byPosition = specs.mapIndexed { i, m -> (m.groupValues[1].dropLast(1).toIntOrNull() ?: (i + 1)) to m.groupValues[2] }.toMap()
                val sample = (1..(byPosition.keys.maxOrNull() ?: 0)).map { if (byPosition[it] == "s") "x" else 1 }
                val raw = text.replace("\\'", "'").replace("\\\"", "\"").replace("\\n", "\n")
                runCatching { String.format(raw, *sample.toTypedArray()) }
                    .onFailure { throw GradleException("Texte non formatable ($folder) : $value → $text : ${it.message}") }
            }
            return text to literal
        }
        val languages = mapOf("values" to "fr", "values-en" to "en", "values-es" to "es", "values-de" to "de", "values-it" to "it")
        for ((folder, language) in languages) {
            val lines = mutableListOf("<?xml version=\"1.0\" encoding=\"utf-8\"?>", "<!-- Généré depuis ios/App/Resources/Localizable.xcstrings : ne pas modifier. -->", "<resources>")
            for ((key, name) in names) {
                val expected = args.findAll(key).count()
                if (pluralForms(key, "fr") != null) {
                    // Pluriel : forme « one » sans le nombre admise (« once a day »).
                    val forms = pluralForms(key, language)?.filter { (form, value) ->
                        val count = args.findAll(value).count()
                        (count == expected || (form == "one" && count == expected - 1)).also {
                            if (!it) logger.warn("Pluriel $language ignoré (arguments) : $key")
                        }
                    }?.takeIf { it.containsKey("other") } ?: continue
                    lines += "    <plurals name=\"$name\">"
                    for (form in listOf("zero", "one", "two", "few", "many", "other")) {
                        val value = forms[form] ?: continue
                        lines += "        <item quantity=\"$form\">${checked(folder, value).first}</item>"
                    }
                    lines += "    </plurals>"
                    continue
                }
                @Suppress("UNCHECKED_CAST")
                val translated = (localization(key, language)?.get("stringUnit") as? Map<String, Any>)?.get("value") as? String
                val value = when {
                    translated != null && args.findAll(translated).count() == expected -> translated
                    // Traduction aux arguments différents du français : écartée (repli sur le français), jamais de plantage.
                    translated != null -> { logger.warn("Traduction $language ignorée (arguments) : $key"); if (language == "fr") key else continue }
                    language == "fr" -> key
                    else -> continue
                }
                val (text, literal) = checked(folder, value)
                // Texte sans mot à traduire (« %@ · %@ », « 0 », « € », « %lld kcal ») et jamais traduit : non traduisible
                // pour lint (MissingTranslation), affiché tel quel dans toutes les langues.
                val neutral = language == "fr" && languages.values.none { it != "fr" && localization(key, it) != null } &&
                    args.replace(key, "").replace("kcal", "").none { it.isLetter() }
                lines += "    <string name=\"$name\"${if (literal) " formatted=\"false\"" else ""}${if (neutral) " translatable=\"false\"" else ""}>$text</string>"
            }
            // Noms d'aliments, de compléments et d'équipements (commentaire « Nom d'aliment… ») : valeur enregistrée en
            // français, traduite à l'affichage (`FoodNames`). Clés françaises et libellés de la langue, dans le même ordre.
            val foodNames = names.keys.filter { (strings[it]?.get("comment") as? String)?.startsWith("Nom d'aliment") == true }
            fun item(text: String) = android(text).first.replace("%%", "%")
            if (language == "fr") {
                lines.add(lines.size, "    <string-array name=\"food_name_keys\" translatable=\"false\">")
                foodNames.forEach { lines += "        <item>${item(it)}</item>" }
                lines += "    </string-array>"
            }
            lines += "    <string-array name=\"food_name_labels\">"
            for (key in foodNames) {
                @Suppress("UNCHECKED_CAST")
                val translated = (localization(key, language)?.get("stringUnit") as? Map<String, Any>)?.get("value") as? String
                lines += "        <item>${item(translated ?: (localization(key, "fr")?.let { (it["stringUnit"] as? Map<*, *>)?.get("value") as? String } ?: key))}</item>"
            }
            lines += "    </string-array>"
            lines += "</resources>"
            val dir = out.get().asFile.resolve(folder).apply { mkdirs() }
            dir.resolve("strings_ios.xml").writeText(lines.joinToString("\n") + "\n")
        }
        // Table texte français → nom de ressource, pour écrire les écrans.
        out.get().asFile.resolve("strings-index.tsv").writeText(names.entries.joinToString("\n") { "${it.value}\t${it.key.replace("\n", "\\n")}" })
    }
}
/** Polices de l'app iOS (DM Sans, Bricolage Grotesque, SIL OFL), mêmes fichiers. */
val iosFonts by tasks.registering(Copy::class) {
    from(repo.resolve("ios/App/Resources/Fonts")) { include("*.ttf") }
    into(layout.buildDirectory.dir("generated/fonts/font"))
    rename("DMSans.ttf", "dm_sans.ttf")
    rename("BricolageGrotesque.ttf", "bricolage_grotesque.ttf")
}
tasks.named("preBuild") { dependsOn(iosStrings, iosFonts) }

// HTTPS obligatoire hors debug (spec 031) : HTTP seulement pour le serveur du Mac, en debug.
for ((task, url) in listOf("preReleaseBuild" to backendURL, "prePerfBuild" to devBackendURL)) tasks.matching { it.name == task }.configureEach {
    doFirst {
        if (url.isNotEmpty() && !url.startsWith("https://")) throw GradleException("backend.url doit être en HTTPS hors debug (backend.url.dev compris).")
    }
}
// Release sans serveur : app publiée sans IA (aucune clé OpenAI en release). Refusée à l'exécution seulement : debug et
// perf se compilent sans backend.url.
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        if (backendURL.isEmpty()) throw GradleException("backend.url vide : release refusée (IA indisponible sans serveur). Renseigner backend.url dans local.properties ou -Pbackend.url=https://….")
    }
}

dependencies {
    implementation(project(":core"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.fragment)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.navigation.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.compose.icons)
    implementation(libs.room.runtime)
    implementation(libs.room.ktx)
    ksp(libs.room.compiler)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.code.scanner)
    implementation(libs.billing)
    implementation(libs.play.review)
    implementation(libs.health.connect)
    debugImplementation(libs.compose.ui.tooling)
    debugImplementation(libs.compose.ui.test.manifest)
    testImplementation(libs.junit)
    testImplementation(libs.room.testing)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.junit)
    androidTestImplementation(libs.kotlinx.coroutines.test)
    androidTestImplementation(libs.room.testing)
}
