package app.shreddish.ai

import android.content.Context
import app.shreddish.core.AIClient
import app.shreddish.core.AIError
import app.shreddish.core.FoodMatchCache
import app.shreddish.core.OpenAIProtocol
import app.shreddish.core.ResponseKind
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.launch
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.IOException
import java.io.InterruptedIOException
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.NoRouteToHostException
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import kotlin.coroutines.coroutineContext

/**
 * Client OpenAI (portage de `OpenAIClient.swift` + `URLSessionTransport`) : API Responses, sortie JSON stricte, flux
 * server-sent events quand `onText` est fourni. La clé n'est jamais journalisée ; aucun journal de requête ni de
 * réponse. Appels sur le fil réseau ; connexion coupée à l'annulation.
 */
class OpenAIClient(
    private val apiKey: String,
    private val baseURL: String = OpenAIProtocol.BASE_URL,
    private val connectTimeoutMs: Int = 15_000,
    private val readTimeoutMs: Int = 90_000,
) : AIClient {
    override suspend fun generate(kind: ResponseKind, instructions: String, input: String, onText: ((String) -> Unit)?): String {
        if (apiKey.isBlank()) throw AIError.MissingKey
        return withContext(Dispatchers.IO) {
            val connection = (URL("$baseURL/responses").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                connectTimeout = connectTimeoutMs
                readTimeout = readTimeoutMs
                useCaches = false
                setRequestProperty("Authorization", "Bearer $apiKey")
                setRequestProperty("Content-Type", "application/json")
                if (onText != null) setRequestProperty("Accept", "text/event-stream")
            }
            // Lecture bloquante : à l'annulation, connexion coupée tout de suite (la lecture lève alors une erreur).
            val guard = launch { try { awaitCancellation() } finally { connection.disconnect() } }
            try {
                connection.outputStream.use {
                    it.write(OpenAIProtocol.requestBody(kind, instructions, input, stream = onText != null).toByteArray())
                }
                val status = connection.responseCode
                if (status !in 200..299) {
                    OpenAIProtocol.check(status, connection.errorStream?.bufferedReader()?.use { it.readText() })
                }
                if (onText == null) {
                    OpenAIProtocol.outputText(connection.inputStream.bufferedReader().use { it.readText() })
                } else {
                    val stream = OpenAIProtocol.Stream(onText)
                    connection.inputStream.bufferedReader().useLines { lines ->
                        for (line in lines) {
                            coroutineContext.ensureActive()
                            stream.line(line)
                        }
                    }
                    stream.finish()
                }
            } catch (e: IOException) {
                coroutineContext.ensureActive()
                throw map(e)
            } finally {
                guard.cancel()
                connection.disconnect()
            }
        }
    }

    private fun map(error: IOException): AIError = when (error) {
        is SocketTimeoutException -> AIError.Timeout
        is UnknownHostException, is ConnectException, is NoRouteToHostException, is SocketException -> AIError.Offline
        is InterruptedIOException -> AIError.Timeout
        else -> AIError.Unexpected(error.message ?: error.javaClass.simpleName)
    }
}

/** Correspondances nom → code Ciqual gardées sur l'appareil (`UserDefaultsFoodMatchCache` iOS). */
class StoredFoodMatchCache(context: Context) : FoodMatchCache {
    private val store = context.getSharedPreferences("food_matches", Context.MODE_PRIVATE)

    override fun code(key: String): FoodMatchCache.Known? {
        if (!store.contains(key)) return null
        return FoodMatchCache.Known(store.getInt(key, NONE).takeUnless { it == NONE })
    }

    override fun store(code: Int?, key: String) {
        store.edit().putInt(key, code ?: NONE).apply()
    }

    private companion object { const val NONE = -1 }
}
