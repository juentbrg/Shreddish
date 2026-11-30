// Règles métier de Shreddish en Kotlin pur (spec 030) : portage de ShreddishCore (Swift), testé sur les mêmes cas.
plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

// Bytecode Java 17 : lisible par l'app Android, compilé avec le JDK du poste (21).
kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
java { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }

val repo = rootDir.parentFile

// Données partagées lues dans le dépôt, jamais recopiées : règles, table Ciqual, prix, consignes de l'IA.
val sharedData by tasks.registering(Copy::class) {
    into(layout.buildDirectory.dir("shared-resources"))
    from(repo.resolve("shared/rules")) { into("rules") }
    from(repo.resolve("shared/ai")) { into("ai") }
    from(repo.resolve("ios/Packages/ShreddishCore/Sources/ShreddishCore/Resources")) {
        include("ciqual.json", "prices.json")
    }
    from(repo.resolve("backend/prompts")) { into("prompts") }
}
sourceSets.main { resources.srcDir(sharedData) }

dependencies {
    implementation(libs.kotlinx.serialization.json)
    api(libs.kotlinx.coroutines.core)
    testImplementation(libs.junit)
    testImplementation(kotlin("test"))
    testImplementation(libs.kotlinx.coroutines.test)
}

tasks.test {
    // Cas attendus partagés avec l'app iOS.
    systemProperty("shreddish.repo", repo.absolutePath)
}
