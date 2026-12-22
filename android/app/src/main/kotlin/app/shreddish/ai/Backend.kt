package app.shreddish.ai

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import app.shreddish.core.AIClient
import app.shreddish.core.AIError
import app.shreddish.core.BackendProtocol
import app.shreddish.core.QuotaKind
import app.shreddish.core.RedeemFailure
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.time.Instant
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Jeton porteur de l'installation auprès du serveur (spec 022 FR-2201). */
interface InstallTokenStore {
    fun read(): String?
    fun write(token: String?)
}

/** Fin d'accès à l'IA gardée sur l'appareil (code d'invitation ou abonnement vu par le serveur). */
interface AccessStore {
    fun read(): Instant?
    fun write(end: Instant?)
}

/** Dernière preuve d'achat acceptée par le serveur (empreinte du couple installation, achat). */
interface ProofStore {
    fun read(): String?
    fun write(key: String)
    /** Preuve à renvoyer : le serveur ne reconnaît plus l'abonnement. */
    fun clear()
}

/** En mémoire (tests) : preuve renvoyée à chaque lancement. */
class MemoryProofStore(private var key: String? = null) : ProofStore {
    override fun read() = key
    override fun write(key: String) { this.key = key }
    override fun clear() { key = null }
}

/**
 * Serveur Shreddish (specs 022, 023, 031) : installation enregistrée une fois par appareil, quota consommé par
 * action contre un ticket, appels IA par le proxy du serveur, codes d'invitation, preuves d'achat Google Play
 * (spec 030). Aucun journal de requête.
 */
class Backend(
    baseURL: String,
    private val tokens: InstallTokenStore,
    private val access: AccessStore,
    private val connectTimeoutMs: Int = 15_000,
    private val readTimeoutMs: Int = 90_000,
    private val proofs: ProofStore = MemoryProofStore(),
) {
    private val base = baseURL.trim().trimEnd('/')
    private val registration = Mutex()
    private val proofSending = Mutex()
    private val _accessEnd = MutableStateFlow(access.read())
    /** Fin de l'accès à l'IA connue du serveur ; null sans accès. */
    val accessEnd: StateFlow<Instant?> = _accessEnd

    fun hasAccess(now: Instant = Instant.now()) = _accessEnd.value?.isAfter(now) == true

    /** Accès refusé par le serveur en cours d'action : oublié sur l'appareil. */
    fun forgetAccess() = setAccess(null)

    private fun setAccess(end: Instant?) {
        access.write(end)
        _accessEnd.value = end
    }

    /**
     * Client IA d'une action : quota du type consommé tout de suite, ticket reçu partagé par tous les appels de
     * l'action. Refus (accès requis, quota du jour) levés ici, avant le premier appel. Accès refusé (402) : `recover`
     * renvoie la preuve d'un abonnement en cours (renouvellement pas encore vu par le serveur) ; rendu (vrai), un seul
     * nouvel essai, sinon refus.
     */
    suspend fun client(kind: QuotaKind, recover: suspend () -> Boolean = { false }): AIClient = try {
        consume(kind, recover)
    } catch (e: AIError.AccessRequired) {
        if (!recover()) throw e
        consume(kind)
    }

    /** `recover` : aussi pour un abonnement échu entre le ticket et ses appels, un nouvel essai par appel. */
    private suspend fun consume(kind: QuotaKind, recover: suspend () -> Boolean = { false }): AIClient {
        val (token, body) = authorized("POST", "v1/quota/consume", BackendProtocol.consumeBody(kind)).let { (token, status, body) ->
            // Plus d'accès côté serveur (code expiré ou révoqué) : oublié ici aussi.
            if (status == 402) setAccess(null)
            BackendProtocol.check(status, body)
            token to body
        }
        val proxy = OpenAIClient("", base, connectTimeoutMs, readTimeoutMs, OpenAIClient.Proxy(token, BackendProtocol.ticket(body).id))
        return AIClient { responseKind, instructions, input, onText ->
            try {
                proxy.generate(responseKind, instructions, input, onText)
            } catch (e: AIError.AccessRequired) {
                setAccess(null)
                if (!recover()) throw e
                proxy.generate(responseKind, instructions, input, onText)
            } catch (e: AIError.Unavailable) {
                if (e.status == 401) forget(token)
                throw e
            }
        }
    }

    /** Repas signalé (`POST /v1/ai/reports`) ; vrai si le serveur l'a gardé. */
    suspend fun report(reason: app.shreddish.core.ReportReason, meal: app.shreddish.core.MealDTO, comment: String): Boolean {
        val (_, status, _) = try {
            authorized("POST", "v1/ai/reports", BackendProtocol.reportBody(reason, meal, comment))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return false
        }
        return status in 200..299
    }

    /** Code d'invitation activé : accès gardé jusqu'à sa fin ; null si réussi, sinon la raison du refus. */
    suspend fun redeem(code: String): RedeemFailure? {
        val (_, status, body) = try {
            authorized("POST", "v1/invites/redeem", BackendProtocol.redeemBody(code.trim().uppercase()))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return RedeemFailure.UNREACHABLE
        }
        BackendProtocol.redeemFailure(status, body)?.let { return it }
        val end = BackendProtocol.accessEnd(body) ?: return RedeemFailure.UNREACHABLE
        setAccess(end)
        return null
    }

    /**
     * Achat Google Play envoyé au serveur (`POST /v1/entitlements/verify`, spec 030, comme `EntitlementSync` iOS) :
     * l'installation y devient abonnée. Une fois par couple (installation, jeton d'achat), et de nouveau quand la fin
     * d'accès connue est passée : un renouvellement garde le même jeton. Silencieux : réseau absent ou serveur en panne,
     * la preuve repart au prochain `refresh` des achats. Vrai si le serveur l'a.
     */
    suspend fun sendPurchase(purchaseToken: String, now: Instant = Instant.now()): Boolean = proofSending.withLock {
        val ended = _accessEnd.value?.isAfter(now) == false
        if (!ended) tokens.read()?.let { if (proofs.read() == BackendProtocol.proofKey(it, purchaseToken)) return true }
        postPurchase(purchaseToken)
    }

    /**
     * Abonnement en cours refusé par le serveur (402) : preuve oubliée puis renvoyée. Vrai si l'accès est rendu ;
     * déjà rendu par une action voisine (recettes en parallèle) : aucun nouvel envoi.
     */
    suspend fun resendPurchase(purchaseToken: String): Boolean = proofSending.withLock {
        if (hasAccess()) return true
        proofs.clear()
        postPurchase(purchaseToken) && hasAccess()
    }

    private suspend fun postPurchase(purchaseToken: String): Boolean {
        val (token, status, body) = try {
            authorized("POST", "v1/entitlements/verify", BackendProtocol.verifyBody(purchaseToken))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            return false
        }
        if (status !in 200..299) return false
        proofs.write(BackendProtocol.proofKey(token, purchaseToken))
        // Fin d'abonnement vue par le serveur : gardée si plus tardive que l'accès connu (code d'invitation).
        BackendProtocol.accessEnd(body)?.let { end -> if (_accessEnd.value?.isAfter(end) != true) setAccess(end) }
        return true
    }

    /**
     * Accès relu au lancement (`GET /v1/quota`) ; sans installation enregistrée, rien à relire. Silencieux. Aucun accès :
     * preuve d'achat oubliée, un abonnement en cours la renvoie à la relecture suivante des achats.
     */
    suspend fun refreshAccess() {
        if (tokens.read() == null) return
        val (_, status, body) = try { authorized("GET", "v1/quota", null) } catch (e: CancellationException) { throw e } catch (e: Exception) { return }
        if (status !in 200..299) return
        val end = BackendProtocol.accessEnd(body)
        setAccess(end)
        if (end == null) proofs.clear()
    }

    /**
     * « Supprimer toutes mes données » (spec 032 S-10), premier temps : jeton et fin d'accès oubliés sur l'appareil.
     * Renvoie l'ancien jeton (null sans installation) pour [deleteInstall].
     */
    suspend fun forgetInstall(): String? {
        val token = registration.withLock { tokens.read().also { tokens.write(null) } }
        setAccess(null)
        return token
    }

    /**
     * Installation de l'ancien jeton supprimée sur le serveur (`DELETE /v1/installs/me`), au mieux. Hors réseau ou
     * serveur en panne : rien de plus, l'installation sans jeton part avec la purge du serveur (spec 028 FR-2815).
     */
    suspend fun deleteInstall(token: String) {
        try { request("DELETE", "v1/installs/me", token, null) } catch (e: CancellationException) { throw e } catch (e: Exception) { }
    }

    /** Appel avec le jeton de l'installation ; 401 : installation réenregistrée une fois, puis nouvel essai. */
    private suspend fun authorized(method: String, path: String, body: String?): Triple<String, Int, String> {
        val token = token()
        val (status, response) = request(method, path, token, body)
        if (status != 401) return Triple(token, status, response)
        val renewed = renew(token)
        val (retried, retriedResponse) = request(method, path, renewed, body)
        return Triple(renewed, retried, retriedResponse)
    }

    private suspend fun token(): String = registration.withLock { tokens.read() ?: register() }

    /** Nouveau jeton, sauf si un autre appel l'a déjà renouvelé. */
    private suspend fun renew(failed: String): String = registration.withLock {
        tokens.read()?.takeIf { it != failed } ?: register()
    }

    private suspend fun forget(failed: String) = registration.withLock { if (tokens.read() == failed) tokens.write(null) }

    private suspend fun register(): String {
        val (status, body) = request("POST", "v1/installs", null, BackendProtocol.installBody())
        BackendProtocol.check(status, body)
        return BackendProtocol.installToken(body).also(tokens::write)
    }

    private suspend fun request(method: String, path: String, token: String?, body: String?): Pair<Int, String> = withContext(Dispatchers.IO) {
        val connection = (URL("$base/$path").openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = connectTimeoutMs
            readTimeout = 20_000
            useCaches = false
            token?.let { setRequestProperty("Authorization", "Bearer $it") }
            if (body != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
            }
        }
        try {
            body?.let { b -> connection.outputStream.use { it.write(b.toByteArray()) } }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            status to (stream?.bufferedReader()?.use { it.readText() } ?: "")
        } catch (e: IOException) {
            throw networkError(e)
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        /**
         * Serveur du build (`BACKEND_URL`), null si absent : clé du build comme avant. HTTP seulement en debug
         * (serveur du Mac) ; ailleurs refusé dès la configuration Gradle.
         */
        fun of(context: Context, url: String, debug: Boolean): Backend? {
            val trimmed = url.trim().takeIf { it.isNotEmpty() } ?: return null
            check(debug || trimmed.startsWith("https://")) { "BACKEND_URL doit être en HTTPS" }
            val prefs = context.getSharedPreferences("backend", Context.MODE_PRIVATE)
            val access = object : AccessStore {
                override fun read() = prefs.getLong("accessEnd", 0L).takeIf { it > 0 }?.let(Instant::ofEpochMilli)
                override fun write(end: Instant?) { prefs.edit().apply { if (end == null) remove("accessEnd") else putLong("accessEnd", end.toEpochMilli()) }.apply() }
            }
            val proofs = object : ProofStore {
                override fun read() = prefs.getString("lastSentPurchase", null)
                override fun write(key: String) { prefs.edit().putString("lastSentPurchase", key).apply() }
                override fun clear() { prefs.edit().remove("lastSentPurchase").apply() }
            }
            return Backend(trimmed, KeystoreTokenStore(context), access, proofs = proofs)
        }
    }
}

/**
 * Jeton chiffré (AES-GCM) par une clé du Keystore Android, non exportable, dans les préférences privées de l'app
 * (sauvegarde désactivée : une installation = un appareil). Illisible (clé perdue) : nouvelle installation.
 */
class KeystoreTokenStore(context: Context) : InstallTokenStore {
    private val prefs = context.getSharedPreferences("backend", Context.MODE_PRIVATE)

    override fun read(): String? {
        val stored = prefs.getString(TOKEN, null) ?: return null
        return runCatching {
            val (iv, sealed) = stored.split(':').map { Base64.decode(it, Base64.NO_WRAP) }
            val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv)) }
            String(cipher.doFinal(sealed), Charsets.UTF_8)
        }.getOrNull()
    }

    override fun write(token: String?) {
        if (token == null) { prefs.edit().remove(TOKEN).apply(); return }
        val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, key()) }
        val sealed = cipher.doFinal(token.toByteArray(Charsets.UTF_8))
        prefs.edit().putString(TOKEN, Base64.encodeToString(cipher.iv, Base64.NO_WRAP) + ":" + Base64.encodeToString(sealed, Base64.NO_WRAP)).apply()
    }

    private fun key(): SecretKey {
        val keyStore = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (keyStore.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).apply {
            init(
                KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build(),
            )
        }.generateKey()
    }

    private companion object {
        const val KEYSTORE = "AndroidKeyStore"
        const val ALIAS = "app.shreddish.backend"
        const val TOKEN = "installToken"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
    }
}
